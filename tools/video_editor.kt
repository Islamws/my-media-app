package com.islamws.all_in_one

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.MediaMetadataRetriever
import android.media.MediaScannerConnection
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
import androidx.media3.effect.BaseGlShaderProgram
import androidx.media3.effect.BitmapOverlay
import androidx.media3.effect.Crop
import androidx.media3.effect.GlEffect
import androidx.media3.effect.GlShaderProgram
import androidx.media3.common.util.GlProgram
import androidx.media3.common.util.GlUtil
import androidx.media3.common.util.Size
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.opengl.GLES20
import de.sciss.jump3r.mp3.*
import de.sciss.jump3r.mpg.Common
import de.sciss.jump3r.mpg.Interface
import de.sciss.jump3r.mpg.MPGLib
import java.nio.ByteOrder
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
    @Volatile private var mp3Running = false
    @Volatile private var mp3Cancel = false
    @Volatile private var mp3Progress = 0

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "info" -> bg(result) { info(call.argument<String>("path")!!) }
            "frames" -> bg(result) {
                frames(call.argument<String>("path")!!, call.argument<List<Number>>("times")!!,
                    call.argument<String>("outDir")!!, call.argument<Int>("size") ?: 160)
            }
            "export" -> export(call.argument<String>("spec")!!, result)
            "progress" -> result.success(if (mp3Running) mp3Progress else progress())
            "mp3" -> {
                if (mp3Running || pending != null) { result.success("Something else is being saved"); return }
                mp3Running = true
                mp3Cancel = false
                mp3Progress = 0
                worker.execute {
                    val out = call.argument<String>("out")!!
                    val r = try {
                        extractMp3(call.argument<String>("path")!!, out,
                            (call.argument<Number>("startMs") ?: 0).toLong(),
                            (call.argument<Number>("endMs") ?: 0).toLong(),
                            call.argument<Int>("kbps") ?: 192)
                    } catch (e: Throwable) { e.message ?: e.toString() }
                    if (r != "ok") try { File(out).delete() } catch (e: Exception) { }
                    mp3Running = false
                    main.post { result.success(r) }
                }
            }
            "cancel" -> {
                mp3Cancel = true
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

    /// Saves the sound of [path] (from [startMs] to [endMs], 0 = the end) as an MP3.
    private fun extractMp3(path: String, out: String, startMs: Long, endMs: Long, kbps: Int): String {
        val ex = MediaExtractor()
        ex.setDataSource(path)
        var track = -1
        for (i in 0 until ex.trackCount) {
            if (ex.getTrackFormat(i).getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true) { track = i; break }
        }
        if (track < 0) { ex.release(); return "This video has no sound" }
        val fmt = ex.getTrackFormat(track)
        ex.selectTrack(track)
        val durUs = if (fmt.containsKey(MediaFormat.KEY_DURATION)) fmt.getLong(MediaFormat.KEY_DURATION) else 0L
        val startUs = startMs * 1000
        val endUs = if (endMs > 0) endMs * 1000 else if (durUs > 0) durUs else Long.MAX_VALUE
        if (startUs > 0) ex.seekTo(startUs, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
        val codec = MediaCodec.createDecoderByType(fmt.getString(MediaFormat.KEY_MIME)!!)
        codec.configure(fmt, null, null, 0)
        codec.start()
        File(out).parentFile?.mkdirs()
        val file = FileOutputStream(out)
        var enc: Mp3Writer? = null
        var rate = if (fmt.containsKey(MediaFormat.KEY_SAMPLE_RATE)) fmt.getInteger(MediaFormat.KEY_SAMPLE_RATE) else 44100
        var channels = if (fmt.containsKey(MediaFormat.KEY_CHANNEL_COUNT)) fmt.getInteger(MediaFormat.KEY_CHANNEL_COUNT) else 2
        val info = MediaCodec.BufferInfo()
        var inputDone = false
        var outputDone = false
        try {
            while (!outputDone) {
                if (mp3Cancel) return "cancelled"
                if (!inputDone) {
                    val ii = codec.dequeueInputBuffer(10_000)
                    if (ii >= 0) {
                        val buf = codec.getInputBuffer(ii)!!
                        val n = ex.readSampleData(buf, 0)
                        val t = ex.sampleTime
                        if (n < 0 || t > endUs) {
                            codec.queueInputBuffer(ii, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                            inputDone = true
                        } else {
                            codec.queueInputBuffer(ii, 0, n, t, 0)
                            ex.advance()
                        }
                    }
                }
                val oi = codec.dequeueOutputBuffer(info, 10_000)
                if (oi == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                    val f = codec.outputFormat
                    rate = f.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                    channels = f.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                } else if (oi >= 0) {
                    if (info.size > 0 && info.presentationTimeUs >= startUs - 30_000 && info.presentationTimeUs <= endUs) {
                        val buf = codec.getOutputBuffer(oi)!!
                        buf.position(info.offset)
                        buf.limit(info.offset + info.size)
                        val sb = buf.order(ByteOrder.nativeOrder()).asShortBuffer()
                        val frames = sb.remaining() / Math.max(1, channels)
                        // The encoder takes 32-bit samples.
                        val l = IntArray(frames)
                        val r = IntArray(frames)
                        for (k in 0 until frames) {
                            l[k] = sb.get(k * channels).toInt() shl 16
                            r[k] = if (channels > 1) sb.get(k * channels + 1).toInt() shl 16 else l[k]
                        }
                        val e = enc ?: Mp3Writer(rate, if (channels > 1) 2 else 1, kbps).also { enc = it }
                        file.write(e.encode(l, r, frames))
                        val span = (if (endUs == Long.MAX_VALUE) durUs else endUs) - startUs
                        if (span > 0) mp3Progress = Math.min(99, ((info.presentationTimeUs - startUs) * 100 / span).toInt())
                    }
                    codec.releaseOutputBuffer(oi, false)
                    if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) outputDone = true
                }
            }
            enc?.let { file.write(it.finish()) } ?: return "No sound found"
            mp3Progress = 100
        } finally {
            try { file.close() } catch (e: Exception) { }
            try { codec.stop(); codec.release() } catch (e: Exception) { }
            ex.release()
        }
        MediaScannerConnection.scanFile(context, arrayOf(out), null, null)
        return "ok"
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
                // Remove watermark: boxes are (left, top, right, bottom), 0..1 of the picture.
                c.optJSONArray("delogo")?.let { boxes ->
                    for (b in 0 until boxes.length()) {
                        val r = boxes.getJSONArray(b)
                        video.add(DelogoEffect(floatArrayOf(
                            r.getDouble(0).toFloat(), 1f - r.getDouble(3).toFloat(),
                            r.getDouble(2).toFloat(), 1f - r.getDouble(1).toFloat())))
                    }
                }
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
                // Crop: keep (left, top, right, bottom), 0..1 of the (turned) picture.
                c.optJSONArray("crop")?.let { r ->
                    val l = r.getDouble(0).toFloat(); val t = r.getDouble(1).toFloat()
                    val rr = r.getDouble(2).toFloat(); val b = r.getDouble(3).toFloat()
                    video.add(Crop(2 * l - 1, 2 * rr - 1, 1 - 2 * b, 1 - 2 * t))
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
                val end = mu.optLong("endMs", C.TIME_END_OF_SOURCE)
                mb.setClippingConfiguration(MediaItem.ClippingConfiguration.Builder()
                    .setStartPositionMs(start).setEndPositionMs(end).build())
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

/// MP3 encoder (LAME, pure Java port "jump3r").
private class Mp3Writer(rate: Int, channels: Int, kbps: Int) {
    private val lame = Lame()
    private val gfp: LameGlobalFlags

    init {
        val gaud = GetAudio(); val ga = GainAnalysis(); val bs = BitStream(); val p = Presets()
        val qupvt = QuantizePVT(); val qu = Quantize(); val vbr = VBRTag(); val ver = Version()
        val id3 = ID3Tag(); val rv = Reservoir(); val tak = Takehiro(); val parse = Parse()
        val mpg = MPGLib(); val intf = Interface(); val common = Common()
        lame.setModules(ga, bs, p, qupvt, qu, vbr, ver, id3, mpg)
        bs.setModules(ga, mpg, ver, vbr)
        id3.setModules(bs, ver)
        p.setModules(lame)
        qu.setModules(bs, rv, qupvt, tak)
        qupvt.setModules(tak, rv, lame.enc.psy)
        rv.setModules(bs)
        tak.setModules(qupvt)
        vbr.setModules(lame, bs, ver)
        gaud.setModules(parse, mpg)
        parse.setModules(ver, id3, p)
        mpg.setModules(intf, common)
        intf.setModules(vbr, common)
        gfp = lame.lame_init()
        gfp.num_channels = channels
        gfp.in_samplerate = rate
        gfp.brate = kbps
        gfp.quality = 5
        gfp.mode = if (channels == 1) MPEGMode.MONO else MPEGMode.JOINT_STEREO
        id3.id3tag_init(gfp)
        gfp.write_id3tag_automatic = false
        val rc = lame.lame_init_params(gfp)
        if (rc < 0) throw IllegalStateException("MP3 encoder can't use this sound ($rate Hz)")
    }

    fun encode(l: IntArray, r: IntArray, n: Int): ByteArray {
        val out = ByteArray((n * 5 / 4) + 7200)
        val w = lame.lame_encode_buffer_int(gfp, l, r, n, out, 0, out.size)
        return if (w > 0) out.copyOf(w) else ByteArray(0)
    }

    fun finish(): ByteArray {
        val out = ByteArray(7200)
        val w = lame.lame_encode_flush(gfp, out, 0, out.size)
        lame.lame_close(gfp)
        return if (w > 0) out.copyOf(w) else ByteArray(0)
    }
}

/// "Remove watermark": fills a box with colours blended from its edges.
/// [rect] = (left, bottom, right, top) in texture coordinates (0..1, y up).
private class DelogoEffect(private val rect: FloatArray) : GlEffect {
    override fun toGlShaderProgram(context: Context, useHdr: Boolean): GlShaderProgram = DelogoProgram(rect, useHdr)
}

private class DelogoProgram(private val rect: FloatArray, useHdr: Boolean) : BaseGlShaderProgram(useHdr, 1) {
    private val program = GlProgram(VS, FS)
    private var w = 1
    private var h = 1

    init {
        program.setBufferAttribute("aFramePosition", GlUtil.getNormalizedCoordinateBounds(),
            GlUtil.HOMOGENEOUS_COORDINATE_VECTOR_SIZE)
    }

    override fun configure(inputWidth: Int, inputHeight: Int): Size {
        w = inputWidth
        h = inputHeight
        return Size(inputWidth, inputHeight)
    }

    override fun drawFrame(inputTexId: Int, presentationTimeUs: Long) {
        program.use()
        program.setSamplerTexIdUniform("uTexSampler", inputTexId, 0)
        program.setFloatsUniform("uRect", rect)
        program.setFloatsUniform("uPx", floatArrayOf(1f / w, 1f / h))
        program.bindAttributesAndUniforms()
        GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)
    }

    override fun release() {
        super.release()
        try { program.delete() } catch (e: Exception) { }
    }

    companion object {
        const val VS = """
attribute vec4 aFramePosition;
varying vec2 vTex;
void main() {
  gl_Position = aFramePosition;
  vTex = vec2(aFramePosition.x * 0.5 + 0.5, aFramePosition.y * 0.5 + 0.5);
}
"""
        const val FS = """
precision highp float;
uniform sampler2D uTexSampler;
uniform vec4 uRect;
uniform vec2 uPx;
varying vec2 vTex;
vec4 edge(vec2 a, vec2 step) {
  return (texture2D(uTexSampler, a - step * 3.0) + texture2D(uTexSampler, a) * 2.0 +
          texture2D(uTexSampler, a + step * 3.0)) * 0.25;
}
void main() {
  vec2 p = vTex;
  if (p.x < uRect.x || p.x > uRect.z || p.y < uRect.y || p.y > uRect.w) {
    gl_FragColor = texture2D(uTexSampler, p);
    return;
  }
  float tx = (p.x - uRect.x) / max(uRect.z - uRect.x, 0.0001);
  float ty = (p.y - uRect.y) / max(uRect.w - uRect.y, 0.0001);
  vec2 ex = vec2(uPx.x * 2.0, 0.0);
  vec2 ey = vec2(0.0, uPx.y * 2.0);
  vec4 l = edge(vec2(uRect.x - ex.x, p.y), vec2(0.0, uPx.y));
  vec4 r = edge(vec2(uRect.z + ex.x, p.y), vec2(0.0, uPx.y));
  vec4 b = edge(vec2(p.x, uRect.y - ey.y), vec2(uPx.x, 0.0));
  vec4 t = edge(vec2(p.x, uRect.w + ey.y), vec2(uPx.x, 0.0));
  float wl = 1.0 / (tx + 0.02);
  float wr = 1.0 / (1.0 - tx + 0.02);
  float wb = 1.0 / (ty + 0.02);
  float wt = 1.0 / (1.0 - ty + 0.02);
  gl_FragColor = (l * wl + r * wr + b * wb + t * wt) / (wl + wr + wb + wt);
}
"""
    }
}
