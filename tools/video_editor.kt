package com.islamws.all_in_one

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.media3.common.C
import androidx.media3.common.Effect
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.audio.AudioProcessor
import androidx.media3.common.audio.ChannelMixingAudioProcessor
import androidx.media3.common.audio.ChannelMixingMatrix
import androidx.media3.common.audio.SpeedProvider
import androidx.media3.effect.BitmapOverlay
import androidx.media3.effect.OverlayEffect
import androidx.media3.effect.Presentation
import androidx.media3.effect.RgbMatrix
import androidx.media3.effect.ScaleAndRotateTransformation
import androidx.media3.effect.TextureOverlay
import androidx.media3.transformer.Composition
import androidx.media3.transformer.DefaultEncoderFactory
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.EditedMediaItemSequence
import androidx.media3.transformer.Effects
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.ProgressHolder
import androidx.media3.transformer.Transformer
import androidx.media3.transformer.VideoEncoderSettings
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.Executors

/// The video editor's engine: reads clip info and thumbnails, and exports the
/// edited project with Media3 Transformer.
class VideoEditor(private val context: Context) {
    private val main = Handler(Looper.getMainLooper())
    private val worker = Executors.newFixedThreadPool(2)
    private var transformer: Transformer? = null
    private var pending: MethodChannel.Result? = null
    private var outPath: String? = null

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "info" -> bg(result) { info(call.argument<String>("path")!!) }
            "frames" -> bg(result) {
                frames(call.argument<String>("path")!!, call.argument<List<Number>>("times")!!,
                    call.argument<String>("outDir")!!, call.argument<Int>("size") ?: 160)
            }
            "export" -> export(call.argument<String>("spec")!!, result)
            "progress" -> result.success(progress())
            "cancel" -> {
                try { transformer?.cancel() } catch (e: Exception) { }
                finish("cancelled")
                result.success(true)
            }
            else -> result.notImplemented()
        }
    }

    private fun bg(result: MethodChannel.Result, job: () -> Any?) {
        worker.execute {
            try {
                val v = job()
                main.post { result.success(v) }
            } catch (e: Throwable) {
                main.post { result.error("failed", e.message ?: e.toString(), null) }
            }
        }
    }

    private fun info(path: String): Map<String, Any?> {
        val r = MediaMetadataRetriever()
        try {
            r.setDataSource(path)
            fun k(key: Int) = r.extractMetadata(key)
            var w = k(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)?.toIntOrNull() ?: 0
            var h = k(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)?.toIntOrNull() ?: 0
            val rot = k(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)?.toIntOrNull() ?: 0
            if (rot == 90 || rot == 270) { val t = w; w = h; h = t }
            return mapOf(
                "durationMs" to (k(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 0L),
                "width" to w,
                "height" to h,
                "hasAudio" to (k(MediaMetadataRetriever.METADATA_KEY_HAS_AUDIO) == "yes"),
                "hasVideo" to (k(MediaMetadataRetriever.METADATA_KEY_HAS_VIDEO) == "yes"),
                "title" to k(MediaMetadataRetriever.METADATA_KEY_TITLE),
            )
        } finally {
            try { r.release() } catch (e: Exception) { }
        }
    }

    /// Saves one small JPEG per time (ms) and returns their paths ("" if a frame failed).
    private fun frames(path: String, times: List<Number>, outDir: String, size: Int): List<String> {
        val r = MediaMetadataRetriever()
        val out = ArrayList<String>()
        File(outDir).mkdirs()
        try {
            r.setDataSource(path)
            for ((i, t) in times.withIndex()) {
                val f = File(outDir, "f$i.jpg")
                if (f.exists() && f.length() > 0) { out.add(f.path); continue }
                val us = t.toLong() * 1000
                val bmp: Bitmap? = try {
                    if (Build.VERSION.SDK_INT >= 27)
                        r.getScaledFrameAtTime(us, MediaMetadataRetriever.OPTION_CLOSEST_SYNC, size, size)
                    else r.getFrameAtTime(us, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)?.let { b ->
                        val s = size.toFloat() / Math.max(b.width, b.height)
                        Bitmap.createScaledBitmap(b, Math.max(1, (b.width * s).toInt()), Math.max(1, (b.height * s).toInt()), true)
                    }
                } catch (e: Exception) { null }
                if (bmp == null) { out.add(""); continue }
                FileOutputStream(f).use { bmp.compress(Bitmap.CompressFormat.JPEG, 80, it) }
                bmp.recycle()
                out.add(f.path)
            }
        } finally {
            try { r.release() } catch (e: Exception) { }
        }
        return out
    }

    private fun progress(): Int {
        val t = transformer ?: return -1
        val h = ProgressHolder()
        return if (t.getProgress(h) == Transformer.PROGRESS_STATE_AVAILABLE) h.progress else 0
    }

    private fun finish(error: String?) {
        val r = pending ?: return
        pending = null
        transformer = null
        if (error != null) outPath?.let { try { File(it).delete() } catch (e: Exception) { } }
        r.success(if (error == null) "ok" else error)
    }

    private fun volume(v: Float): AudioProcessor {
        val p = ChannelMixingAudioProcessor()
        for (n in 1..2) p.putChannelMixingMatrix(ChannelMixingMatrix.createForConstantGain(n, n).scaleBy(v))
        return p
    }

    private fun export(specJson: String, result: MethodChannel.Result) {
        if (pending != null) { result.success("An export is already running"); return }
        outPath = null
        try {
            val spec = JSONObject(specJson)
            val w = spec.getInt("width")
            val h = spec.getInt("height")
            val layout = if (spec.optBoolean("fill")) Presentation.LAYOUT_SCALE_TO_FIT_WITH_CROP
                         else Presentation.LAYOUT_SCALE_TO_FIT
            val clips = spec.getJSONArray("clips")
            val items = ArrayList<EditedMediaItem>()
            for (i in 0 until clips.length()) {
                val c = clips.getJSONObject(i)
                val image = c.optBoolean("image")
                val mb = MediaItem.Builder().setUri(Uri.fromFile(File(c.getString("path"))))
                if (image) {
                    mb.setImageDurationMs(c.getLong("durationMs"))
                } else {
                    mb.setClippingConfiguration(MediaItem.ClippingConfiguration.Builder()
                        .setStartPositionMs(c.getLong("startMs"))
                        .setEndPositionMs(c.getLong("endMs"))
                        .build())
                }
                val audio = ArrayList<AudioProcessor>()
                val video = ArrayList<Effect>()
                val speed = c.optDouble("speed", 1.0).toFloat()
                if (!image && speed != 1f) {
                    val pair = Effects.createExperimentalSpeedChangingEffect(ConstantSpeed(speed))
                    audio.add(pair.first)
                    video.add(pair.second)
                }
                val vol = c.optDouble("volume", 1.0).toFloat()
                if (vol != 1f) audio.add(volume(vol))
                val rot = c.optInt("rotate", 0)
                val fx = c.optBoolean("flipH")
                val fy = c.optBoolean("flipV")
                if (rot != 0 || fx || fy) {
                    video.add(ScaleAndRotateTransformation.Builder()
                        .setRotationDegrees(((360 - rot) % 360).toFloat())
                        .setScale(if (fx) -1f else 1f, if (fy) -1f else 1f)
                        .build())
                }
                val m = c.optJSONArray("matrix")
                val fadeIn = c.optLong("fadeInMs", 0) * 1000
                val fadeOut = c.optLong("fadeOutMs", 0) * 1000
                if (m != null || fadeIn > 0 || fadeOut > 0) {
                    val arr = if (m == null) null else FloatArray(16) { m.getDouble(it).toFloat() }
                    video.add(ClipMatrix(arr, fadeIn, fadeOut, c.getLong("outMs") * 1000))
                }
                video.add(Presentation.createForWidthAndHeight(w, h, layout))
                val eb = EditedMediaItem.Builder(mb.build()).setEffects(Effects(audio, video))
                if (image) eb.setFrameRate(30)
                if (c.optBoolean("mute")) eb.setRemoveAudio(true)
                items.add(eb.build())
            }
            val seqs = ArrayList<EditedMediaItemSequence>()
            seqs.add(EditedMediaItemSequence.Builder(items).experimentalSetForceAudioTrack(true).build())
            spec.optJSONObject("music")?.let { mu ->
                val mb = MediaItem.Builder().setUri(Uri.fromFile(File(mu.getString("path"))))
                val start = mu.optLong("startMs", 0)
                if (start > 0) mb.setClippingConfiguration(
                    MediaItem.ClippingConfiguration.Builder().setStartPositionMs(start).build())
                val ap = ArrayList<AudioProcessor>()
                val mv = mu.optDouble("volume", 1.0).toFloat()
                if (mv != 1f) ap.add(volume(mv))
                val e = EditedMediaItem.Builder(mb.build()).setRemoveVideo(true)
                    .setEffects(Effects(ap, emptyList())).build()
                seqs.add(EditedMediaItemSequence.Builder(e).setIsLooping(true).build())
            }
            val cb = Composition.Builder(seqs).experimentalSetForceAudioTrack(true)
            val ov = spec.optJSONArray("overlays")
            if (ov != null && ov.length() > 0) {
                val blank = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
                val clock = longArrayOf(Long.MIN_VALUE)
                val list = ArrayList<TextureOverlay>()
                for (i in 0 until ov.length()) {
                    val o = ov.getJSONObject(i)
                    val bmp = BitmapFactory.decodeFile(o.getString("png")) ?: continue
                    list.add(TimedOverlay(bmp, blank, o.getLong("startMs") * 1000, o.getLong("endMs") * 1000, clock))
                }
                if (list.isNotEmpty()) cb.setEffects(Effects(emptyList(), listOf<Effect>(OverlayEffect(list))))
            }
            val out = spec.getString("out")
            File(out).parentFile?.mkdirs()
            val enc = DefaultEncoderFactory.Builder(context)
                .setRequestedVideoEncoderSettings(
                    VideoEncoderSettings.Builder().setBitrate(spec.optInt("bitrate", 10_000_000)).build())
                .setEnableFallback(true)
                .build()
            val t = Transformer.Builder(context)
                .setVideoMimeType(MimeTypes.VIDEO_H264)
                .setAudioMimeType(MimeTypes.AUDIO_AAC)
                .setEncoderFactory(enc)
                .addListener(object : Transformer.Listener {
                    override fun onCompleted(composition: Composition, exportResult: ExportResult) {
                        finish(null)
                    }
                    override fun onError(composition: Composition, exportResult: ExportResult,
                                         exportException: ExportException) {
                        finish(exportException.errorCodeName + ": " +
                            (exportException.cause?.message ?: exportException.message ?: ""))
                    }
                })
                .build()
            transformer = t
            pending = result
            outPath = out
            t.start(cb.build(), out)
        } catch (e: Throwable) {
            transformer = null
            if (pending != null) finish(e.message ?: e.toString()) else result.success(e.message ?: e.toString())
        }
    }
}

private class ConstantSpeed(private val speed: Float) : SpeedProvider {
    override fun getSpeed(timeUs: Long): Float = speed
    override fun getNextSpeedChangeTimeUs(timeUs: Long): Long = C.TIME_UNSET
}

/// The clip's colour filter, plus fade in / fade out (to black).
/// [matrix] is a 4x4 column-major matrix applied to (r, g, b, 1).
private class ClipMatrix(
    private val matrix: FloatArray?,
    private val fadeInUs: Long,
    private val fadeOutUs: Long,
    private val durUs: Long,
) : RgbMatrix {
    private var first = Long.MIN_VALUE
    private val identity = floatArrayOf(1f, 0f, 0f, 0f, 0f, 1f, 0f, 0f, 0f, 0f, 1f, 0f, 0f, 0f, 0f, 1f)

    override fun getMatrix(presentationTimeUs: Long, useHdr: Boolean): FloatArray {
        val base = matrix ?: identity
        if (fadeInUs <= 0 && fadeOutUs <= 0) return base
        if (first == Long.MIN_VALUE) first = presentationTimeUs
        val t = presentationTimeUs - first
        var k = 1f
        if (fadeInUs > 0 && t < fadeInUs) k = Math.min(k, Math.max(0f, t.toFloat() / fadeInUs))
        if (fadeOutUs > 0 && durUs - t < fadeOutUs) k = Math.min(k, Math.max(0f, (durUs - t).toFloat() / fadeOutUs))
        if (k >= 1f) return base
        val out = base.copyOf()
        for (col in 0..3) for (row in 0..2) out[col * 4 + row] *= k
        return out
    }
}

/// A full-frame text picture shown between [startUs] and [endUs] of the video.
private class TimedOverlay(
    private val bmp: Bitmap,
    private val blank: Bitmap,
    private val startUs: Long,
    private val endUs: Long,
    private val clock: LongArray,
) : BitmapOverlay() {
    override fun getBitmap(presentationTimeUs: Long): Bitmap {
        if (clock[0] == Long.MIN_VALUE) clock[0] = presentationTimeUs
        val t = presentationTimeUs - clock[0]
        return if (t >= startUs && t < endUs) bmp else blank
    }
}
