package com.islamws.all_in_one

import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors

/**
 * Copies one file with plain Java streams, the way a file manager does.
 *
 * Reading a USB drive from Dart stalled after the first megabyte, and Dart's
 * File.copy failed outright ("Cannot copy file to ..."): both go round the
 * plain read and write that the drive's own file system answers. Here it is a
 * 1 MB read and a write, over and over, with the count kept for the transfer
 * window and a stop that is looked at between every read.
 */
class FileCopier {
    private val main = Handler(Looper.getMainLooper())
    private val pool = Executors.newCachedThreadPool()
    private val copied = ConcurrentHashMap<String, Long>()
    private val stopped = ConcurrentHashMap.newKeySet<String>()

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
                pool.execute { copy(id, File(src), File(dst), result) }
            }
            "progress" -> result.success(copied[id] ?: 0L)
            "cancel" -> {
                stopped.add(id)
                result.success(true)
            }
            else -> result.notImplemented()
        }
    }

    private fun copy(id: String, src: File, dst: File, result: MethodChannel.Result) {
        var problem: String? = null
        var cancelled = false
        try {
            FileInputStream(src).use { input ->
                FileOutputStream(dst).use { output ->
                    val buffer = ByteArray(1024 * 1024)
                    var total = 0L
                    while (true) {
                        if (stopped.contains(id)) {
                            cancelled = true
                            break
                        }
                        val n = input.read(buffer)
                        if (n < 0) break
                        if (n == 0) continue
                        output.write(buffer, 0, n)
                        total += n
                        copied[id] = total
                    }
                    if (!cancelled) {
                        output.flush()
                        try { output.fd.sync() } catch (_: Throwable) {}
                    }
                }
            }
            if (!cancelled) {
                try { dst.setLastModified(src.lastModified()) } catch (_: Throwable) {}
                if (src.length() > 0 && dst.length() != src.length()) {
                    problem = "only ${dst.length()} of ${src.length()} bytes arrived"
                }
            }
        } catch (e: Throwable) {
            problem = e.message ?: e.javaClass.simpleName
        }
        if (cancelled || problem != null) {
            try { dst.delete() } catch (_: Throwable) {}
        }
        copied.remove(id)
        stopped.remove(id)
        main.post {
            when {
                cancelled -> result.error("cancelled", "Stopped", null)
                problem != null -> result.error("copy", problem, null)
                else -> result.success(true)
            }
        }
    }
}
