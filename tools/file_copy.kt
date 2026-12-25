package com.islamws.all_in_one

import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.ArrayBlockingQueue
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicReference

/**
 * Copies one file with plain Java streams, the way a file manager does.
 *
 * Reading a USB drive from Dart stalled after the first megabyte, and Dart's
 * File.copy failed outright ("Cannot copy file to ..."): both go round the
 * plain read and write that the drive's own file system answers. Here it is
 * plain 4 MB reads and writes, a reading thread and a writing thread for a
 * big file, with the count kept for the transfer window and a stop that is
 * looked at between every read.
 */
class FileCopier {
    private val main = Handler(Looper.getMainLooper())
    private val pool = Executors.newCachedThreadPool()
    private val copied = ConcurrentHashMap<String, Long>()
    private val stopped = ConcurrentHashMap.newKeySet<String>()

    /** Opens a new file straight on a drive (see DriveAccess); null for the usual way. */
    var outputFor: (File) -> FileOutputStream? = { null }

    /** Opens a file on a drive straight for reading; null for the usual way. */
    var inputFor: (File) -> FileInputStream? = { null }

    private companion object {
        /** Times a failed read is tried again before the copy gives up. */
        const val READ_RETRIES = 4

        /**
         * Never fdatasync in the middle of a file. A sync every 64 MB held
         * the copy up for half a minute each time on a flash drive (it
         * rewrites the drive's file table and empties the drive's own
         * cache), so a move crawled at about 1.5 MB/s.
         *
         * But writing unpaced is the opposite failure: the writer races
         * into page cache at RAM speed (764 MB "moved" in under a second),
         * dirty pages balloon past the kernel's background-writeback
         * threshold, and then the kernel throttles the writer while the
         * slow drive drains them — the bar freezes at 52% and 0 B/s for
         * minutes. So every [PACE_EVERY] bytes the writer checks pending
         * write-out: while the kernel is draining it on its own, nothing
         * happens; if pending stays above [PACE_PENDING_MAX], one sync
         * flushes what is held (at most one per ~[PACE_PENDING_MAX] of
         * undrained data, not one per interval). Dirty cache stays
         * bounded, the count follows the drive, and the drive stays busy
         * the whole time, so total time is the drive's own speed rather
         * than burst-then-freeze.
         */
        const val PACE_EVERY = 32L * 1024 * 1024

        /** Pending write-out above baseline that triggers pacing. */
        const val PACE_PENDING_MAX = 96L * 1024 * 1024

        /** How long to let the kernel drain on its own before syncing. */
        const val PACE_WAIT_MAX_MS = 3000L

        /** Bytes read or written at a time. */
        const val BUFFER = 4 * 1024 * 1024

        /** Buffers in flight between the reader and the writer of a big file. */
        const val PIPE_BUFFERS = 4

        /**
         * Most of Android's pending write-out subtracted from the count.
         * Dirty + Writeback is for the whole phone and can grow to gigabytes
         * of page cache while a copy races ahead into memory; subtracting
         * all of it pinned the count near zero and showed speeds like
         * 171 KB/s with hours left for a copy that was moving fine.
         */
        const val MAX_PENDING_SHOWN = 128L * 1024 * 1024
    }

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        val id = call.argument<String>("id") ?: ""
        when (call.method) {
            "copy" -> {
                val src = call.argument<String>("src")
                val dst = call.argument<String>("dst")
                if (id.isEmpty() || src.isNullOrEmpty() || dst.isNullOrEmpty()) {
                    result.error("args", "Missing copy arguments", null)
                    return
                }
                copied[id] = 0L
                stopped.remove(id)
                val durable = call.argument<Boolean>("durable") ?: false
                pool.execute { copy(id, File(src), File(dst), durable, result) }
            }
            "progress" -> result.success(honest(id))
            "speedTest" -> {
                val root = call.argument<String>("root") ?: ""
                pool.execute {
                    val out = speedTest(File(root))
                    main.post { result.success(out) }
                }
            }
            "flush" -> pool.execute {
                syncDrives()
                main.post { result.success(true) }
            }
            "cancel" -> {
                stopped.add(id)
                result.success(true)
            }
            else -> result.notImplemented()
        }
    }

    /** One full buffer from the reader, or the end (n < 0). */
    private class Chunk(val buf: ByteArray, val n: Int)

    /** Small files are copied in one go with this thread's own buffer. */
    private val smallBuffer = object : ThreadLocal<ByteArray>() {
        override fun initialValue() = ByteArray(BUFFER)
    }

    private fun copy(id: String, src: File, dst: File, durable: Boolean, result: MethodChannel.Result) {
        var problem: String? = null
        var cancelled = false
        val removable = !dst.absolutePath.startsWith("/storage/emulated/")
        if (removable) {
            toDrive.add(id)
            // What was already waiting to be written before this copy (other
            // apps, the last file) is not this copy's.
            pendingAt = 0L
            baseline[id] = pendingBytes() ?: 0L
        }
        try {
            val direct = outputFor(dst)
            (direct ?: FileOutputStream(dst)).use { output ->
                val size = src.length()
                cancelled = if (size <= BUFFER) {
                    copySmall(id, src, output)
                } else {
                    copyPiped(id, src, output, removable)
                }
                // A small file on a drive is left to the one sync at the end of
                // the job (see scheduleDriveSync): a sync after every photo made
                // the drive rewrite its file table for each one. A move syncs
                // every file, because the original is deleted right after.
                if (!cancelled && (durable || !removable || size > BUFFER)) {
                    output.flush()
                    try { output.fd.sync() } catch (_: Throwable) {}
                }
            }
            if (!cancelled) {
                try { dst.setLastModified(src.lastModified()) } catch (_: Throwable) {}
                // Counted as written: a file made the direct way may not show
                // its size through the usual path for a moment.
                val arrived = if (direct != null) (copied[id] ?: 0L) else dst.length()
                if (src.length() > 0 && arrived != src.length()) {
                    problem = "only $arrived of ${src.length()} bytes arrived"
                }
            }
        } catch (e: Throwable) {
            problem = e.message ?: e.javaClass.simpleName
            if (removable && src.length() >= 4L * 1024 * 1024 * 1024 &&
                (problem!!.contains("No space", true) || problem!!.contains("File too large", true))) {
                problem = "This drive cannot hold a file over 4 GB (FAT32 limit). " +
                    "Reformat it as exFAT, or split the file."
            }
        }
        if (cancelled || problem != null) {
            try { dst.delete() } catch (_: Throwable) {}
        }
        if (removable && !cancelled && problem == null) scheduleDriveSync()
        copied.remove(id)
        shown.remove(id)
        baseline.remove(id)
        toDrive.remove(id)
        stopped.remove(id)
        main.post {
            when {
                cancelled -> result.error("cancelled", "Stopped", null)
                problem != null -> result.error("copy", problem, null)
                else -> result.success(true)
            }
        }
    }

    /** Returns true when it was stopped. */
    private fun copySmall(id: String, src: File, output: FileOutputStream): Boolean {
        val buffer = smallBuffer.get()!!
        var total = 0L
        readWithRetries(id, src, { total }) { input ->
            while (true) {
                if (stopped.contains(id)) return@readWithRetries true
                val n = input.read(buffer)
                if (n < 0) return@readWithRetries false
                if (n == 0) continue
                output.write(buffer, 0, n)
                total += n
                copied[id] = total
            }
            @Suppress("UNREACHABLE_CODE") false
        }.let { return it }
    }

    /**
     * A big file: one thread reads from the source while this one writes, so
     * the drive is never left waiting for a read, nor a read for a write.
     */
    private fun copyPiped(id: String, src: File, output: FileOutputStream, removable: Boolean): Boolean {
        val free = ArrayBlockingQueue<ByteArray>(PIPE_BUFFERS)
        repeat(PIPE_BUFFERS) { free.add(ByteArray(BUFFER)) }
        val full = ArrayBlockingQueue<Chunk>(PIPE_BUFFERS + 1)
        val failed = AtomicReference<Throwable?>(null)
        val abort = AtomicBoolean(false)
        var readTotal = 0L
        val reader = pool.submit(Runnable {
            try {
                readWithRetries(id, src, { readTotal }) { input ->
                    while (true) {
                        if (stopped.contains(id) || abort.get()) return@readWithRetries true
                        val buf = free.poll(200, TimeUnit.MILLISECONDS) ?: continue
                        // Fill the buffer: fewer, larger writes suit a drive.
                        var filled = 0
                        while (filled < buf.size) {
                            val n = input.read(buf, filled, buf.size - filled)
                            if (n < 0) break
                            filled += n
                        }
                        if (filled > 0) {
                            full.put(Chunk(buf, filled))
                            readTotal += filled
                        }
                        if (filled < buf.size) return@readWithRetries false
                    }
                    @Suppress("UNREACHABLE_CODE") false
                }
            } catch (e: Throwable) {
                failed.set(e)
            } finally {
                full.put(Chunk(ByteArray(0), -1))
            }
        })
        var total = 0L
        var pacedUpTo = 0L
        try {
            while (true) {
                val chunk = full.take()
                if (chunk.n < 0) break
                output.write(chunk.buf, 0, chunk.n)
                free.offer(chunk.buf)
                total += chunk.n
                copied[id] = total
                if (removable && total - pacedUpTo >= PACE_EVERY) {
                    paceWrites(id, output, pacedUpTo, total)
                    pacedUpTo = total
                }
            }
        } catch (e: Throwable) {
            abort.set(true)
            reader.cancel(true)
            throw e
        }
        failed.get()?.let { throw it }
        return stopped.contains(id)
    }

    /**
     * Holds the writer to the drive's pace. While pending write-out is
     * under [PACE_PENDING_MAX], or draining toward it, this does nothing
     * but wait briefly; only if the kernel is holding more than that and
     * not draining does one sync flush it — that sync takes as long as
     * the drive needs for the held bytes, which is the pacing. Never
     * throws: pacing must not fail a copy that would otherwise work, and
     * the final sync in [copy] still puts every byte on the drive before
     * a move deletes the original.
     */
    private fun paceWrites(id: String, output: FileOutputStream, from: Long, to: Long) {
        val base = baseline[id] ?: 0L
        fun held(): Long? = pendingBytes()?.let { it - base }
        if ((held() ?: return) <= PACE_PENDING_MAX) return
        // Give background writeback a chance to drain it unaided.
        val deadline = System.currentTimeMillis() + PACE_WAIT_MAX_MS
        while (!stopped.contains(id) && System.currentTimeMillis() < deadline) {
            if ((held() ?: return) <= PACE_PENDING_MAX * 2 / 3) return
            try { Thread.sleep(50) } catch (_: InterruptedException) { return }
        }
        if (stopped.contains(id)) return
        if ((held() ?: return) > PACE_PENDING_MAX) {
            try { output.fd.sync() } catch (_: Throwable) {}
        }
    }

    /**
     * Opens [src] and hands it to [body]. A USB drive that drops for a moment
     * answers a read with EIO: the file is opened again at the byte it stopped
     * at ([done]), a few times with a pause, before the copy is given up.
     * [body] returns true when it was stopped.
     */
    private fun readWithRetries(id: String, src: File, done: () -> Long, body: (FileInputStream) -> Boolean): Boolean {
        var failures = 0
        while (true) {
            try {
                return (inputFor(src) ?: FileInputStream(src)).use { input ->
                    var skip = done()
                    while (skip > 0) {
                        val s = input.skip(skip)
                        if (s <= 0) throw java.io.IOException("could not get back to byte ${done()}")
                        skip -= s
                    }
                    body(input)
                }
            } catch (e: java.io.IOException) {
                if (stopped.contains(id)) return true
                failures++
                if (failures > READ_RETRIES || !src.exists()) {
                    throw java.io.IOException(
                        (e.message ?: "read failed") +
                            " - the drive stopped answering after " + (done() / (1024 * 1024)) + " MB"
                    )
                }
                Thread.sleep(1000L * failures)
            }
        }
    }

    /** Copies going to a USB drive or card. */
    private val toDrive = ConcurrentHashMap.newKeySet<String>()

    /** Bytes waiting to be written when each copy to a drive began. */
    private val baseline = ConcurrentHashMap<String, Long>()

    /** The count last shown for each copy, so it never goes back. */
    private val shown = ConcurrentHashMap<String, Long>()

    /**
     * Bytes really on the drive, as near as can be told: what was written,
     * less what Android still holds in memory to write out. The bar and the
     * speed then follow the drive, even during the last sync, instead of
     * running to 100% and waiting there.
     */
    private fun honest(id: String): Long {
        val written = copied[id] ?: return shown[id] ?: 0L
        if (!toDrive.contains(id)) return written
        val pending = minOf(MAX_PENDING_SHOWN, maxOf(0L, (pendingBytes() ?: return written) - (baseline[id] ?: 0L)))
        val value = maxOf(shown[id] ?: 0L, minOf(written, written - pending))
        shown[id] = value
        return value
    }

    @Volatile private var pendingAt = 0L
    @Volatile private var pendingLast: Long? = null

    /** Dirty + Writeback from /proc/meminfo, in bytes; read at most every 200 ms. */
    private fun pendingBytes(): Long? {
        val now = System.currentTimeMillis()
        if (now - pendingAt < 200) return pendingLast
        pendingAt = now
        pendingLast = try {
            parsePending(File("/proc/meminfo").readText())
        } catch (_: Throwable) {
            null
        }
        return pendingLast
    }

    /**
     * Writes a 64 MB file on the drive the usual way and the direct way
     * (DriveAccess, when he allowed it), each ending in one sync so the
     * figure is what the drive really took, and removes both. MB/s for
     * each, -1 for a way not allowed, -2 for one that failed.
     */
    fun speedTest(root: File, megabytes: Int = 64): Map<String, Double> {
        val block = ByteArray(BUFFER).also { java.util.Random(7).nextBytes(it) }
        fun run(name: String, open: (File) -> FileOutputStream?): Double {
            val file = File(root, name)
            return try {
                val out = open(file) ?: return -1.0
                val start = System.nanoTime()
                out.use {
                    var left = megabytes.toLong() * 1024 * 1024
                    while (left > 0) {
                        val n = minOf(left, block.size.toLong()).toInt()
                        it.write(block, 0, n)
                        left -= n
                    }
                    it.flush()
                    it.fd.sync()
                }
                val seconds = (System.nanoTime() - start) / 1e9
                megabytes / seconds
            } catch (_: Throwable) {
                -2.0
            } finally {
                try { file.delete() } catch (_: Throwable) {}
            }
        }
        return mapOf(
            "standard" to run(".mediora-speed-test-1.tmp") { FileOutputStream(it) },
            "direct" to run(".mediora-speed-test-2.tmp") { outputFor(it) }
        )
    }

    private val syncLock = Object()
    @Volatile private var syncDue = 0L

    /**
     * Small files written to a drive reach it with one sync a moment after the
     * last copy, instead of one sync each.
     */
    private fun scheduleDriveSync() {
        syncDue = System.currentTimeMillis() + 1500
        pool.execute {
            Thread.sleep(1600)
            if (System.currentTimeMillis() >= syncDue) syncDrives()
        }
    }

    /** Writes out everything the phone still holds for any drive. */
    private fun syncDrives() {
        synchronized(syncLock) {
            try { Runtime.getRuntime().exec(arrayOf("sync")).waitFor() } catch (_: Throwable) {}
        }
    }

}

/** Dirty + Writeback from the text of /proc/meminfo, in bytes, or null. */
fun parsePending(meminfo: String): Long? {
    var total = 0L
    var found = false
    for (line in meminfo.lineSequence()) {
        val key = line.substringBefore(':').trim()
        if (key != "Dirty" && key != "Writeback") continue
        val kb = line.substringAfter(':').trim().substringBefore(' ').toLongOrNull() ?: continue
        total += kb * 1024
        found = true
    }
    return if (found) total else null
}
