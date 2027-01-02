package com.islamws.all_in_one

import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.os.Build
import java.nio.ByteOrder
import kotlin.math.log10
import kotlin.math.sqrt

/// How loud a song is, moment by moment: the file is decoded once with the
/// phone's own decoder and every 50 ms becomes four bytes, the whole loudness
/// and the bass, middle and treble, each 0..255 (-60 dB .. 0 dB). The music
/// player draws its waveform seek bar and its visualiser from this, so no
/// microphone or recording permission is needed.
object AudioWave {
    const val STEP_MS = 50
    private const val MAX_MS = 90L * 60 * 1000 // longer files are skipped
    private const val MAX_WORK_MS = 60_000L

    fun envelope(path: String): ByteArray? {
        val ex = MediaExtractor()
        var codec: MediaCodec? = null
        try {
            ex.setDataSource(path)
            var track = -1
            var format: MediaFormat? = null
            for (i in 0 until ex.trackCount) {
                val f = ex.getTrackFormat(i)
                if (f.getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true) { track = i; format = f; break }
            }
            if (track < 0 || format == null) return null
            if (format.containsKey(MediaFormat.KEY_DURATION) &&
                format.getLong(MediaFormat.KEY_DURATION) / 1000 > MAX_MS) return null
            ex.selectTrack(track)
            codec = MediaCodec.createDecoderByType(format.getString(MediaFormat.KEY_MIME)!!)
            codec.configure(format, null, null, 0)
            codec.start()

            var rate = format.getInteger(MediaFormat.KEY_SAMPLE_RATE)
            var channels = format.getInteger(MediaFormat.KEY_CHANNEL_COUNT).coerceAtLeast(1)
            var float = false
            val out = java.io.ByteArrayOutputStream()
            val info = MediaCodec.BufferInfo()
            val started = System.currentTimeMillis()

            // One window: sums of squares for the whole and the three bands.
            var perWindow = rate * STEP_MS / 1000
            var n = 0
            var all = 0.0; var low = 0.0; var mid = 0.0; var high = 0.0
            // One-pole filters: under ~250 Hz is bass, over ~4 kHz treble.
            var lp = 0.0; var lp2 = 0.0
            fun coef(hz: Double) = 1.0 - Math.exp(-2.0 * Math.PI * hz / rate)
            var aLow = coef(250.0); var aHigh = coef(4000.0)

            fun level(sum: Double): Int {
                if (n == 0) return 0
                val rms = sqrt(sum / n)
                if (rms <= 0.0) return 0
                val db = 20 * log10(rms)
                return (((db + 60) / 60) * 255).toInt().coerceIn(0, 255)
            }
            fun sample(x: Double) {
                lp += aLow * (x - lp)
                lp2 += aHigh * (x - lp2)
                val hi = x - lp2
                val md = lp2 - lp
                all += x * x; low += lp * lp; mid += md * md; high += hi * hi
                n++
                if (n >= perWindow) {
                    out.write(level(all)); out.write(level(low)); out.write(level(mid)); out.write(level(high))
                    n = 0; all = 0.0; low = 0.0; mid = 0.0; high = 0.0
                }
            }

            var inputDone = false
            var outputDone = false
            while (!outputDone) {
                if (System.currentTimeMillis() - started > MAX_WORK_MS) return null
                if (!inputDone) {
                    val i = codec.dequeueInputBuffer(10_000)
                    if (i >= 0) {
                        val buf = codec.getInputBuffer(i)!!
                        val size = ex.readSampleData(buf, 0)
                        if (size < 0) {
                            codec.queueInputBuffer(i, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                            inputDone = true
                        } else {
                            codec.queueInputBuffer(i, 0, size, ex.sampleTime, 0)
                            ex.advance()
                        }
                    }
                }
                val o = codec.dequeueOutputBuffer(info, 10_000)
                if (o == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                    val f = codec.outputFormat
                    rate = f.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                    channels = f.getInteger(MediaFormat.KEY_CHANNEL_COUNT).coerceAtLeast(1)
                    float = Build.VERSION.SDK_INT >= 24 && f.containsKey(MediaFormat.KEY_PCM_ENCODING) &&
                        f.getInteger(MediaFormat.KEY_PCM_ENCODING) == AudioFormat.ENCODING_PCM_FLOAT
                    perWindow = rate * STEP_MS / 1000
                    aLow = coef(250.0); aHigh = coef(4000.0)
                } else if (o >= 0) {
                    val buf = codec.getOutputBuffer(o)
                    if (buf != null && info.size > 0) {
                        buf.position(info.offset); buf.limit(info.offset + info.size)
                        buf.order(ByteOrder.nativeOrder())
                        if (float) {
                            val fb = buf.asFloatBuffer()
                            while (fb.remaining() >= channels) {
                                var s = 0.0
                                for (c in 0 until channels) s += fb.get()
                                sample(s / channels)
                            }
                        } else {
                            val sb = buf.asShortBuffer()
                            while (sb.remaining() >= channels) {
                                var s = 0.0
                                for (c in 0 until channels) s += sb.get()
                                sample(s / channels / 32768.0)
                            }
                        }
                    }
                    codec.releaseOutputBuffer(o, false)
                    if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) outputDone = true
                }
            }
            return out.toByteArray()
        } catch (e: Throwable) {
            return null
        } finally {
            try { codec?.stop() } catch (e: Throwable) {}
            try { codec?.release() } catch (e: Throwable) {}
            ex.release()
        }
    }
}
