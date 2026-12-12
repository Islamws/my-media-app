package com.islamws.all_in_one

import android.app.Activity
import android.content.ClipData
import android.content.Intent
import android.content.pm.PackageManager
import android.webkit.MimeTypeMap
import androidx.core.content.FileProvider
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/// Shares files through the phone's own share sheet. Honor and Huawei replace
/// the standard chooser with their own panel (Honor Share, Quick Share), which
/// is only reachable through their own chooser action, so that panel is asked
/// for first and the normal chooser is used everywhere else.
class ShareTools(private val activity: Activity) {

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "share" -> {
                val paths = call.argument<List<String>>("paths") ?: emptyList()
                val mime = call.argument<String>("mime")
                val text = call.argument<String>("text")
                activity.runOnUiThread {
                    val ok = try {
                        share(paths, mime, text)
                        true
                    } catch (e: Exception) {
                        false
                    }
                    result.success(ok)
                }
            }
            else -> result.notImplemented()
        }
    }

    private fun share(paths: List<String>, mime: String?, text: String?) {
        val authority = activity.packageName + ".files"
        val uris = paths.mapNotNull { p ->
            try {
                FileProvider.getUriForFile(activity, authority, File(p))
            } catch (e: Exception) {
                null
            }
        }
        val send = when {
            uris.size > 1 -> Intent(Intent.ACTION_SEND_MULTIPLE).apply {
                putParcelableArrayListExtra(Intent.EXTRA_STREAM, ArrayList(uris))
            }
            uris.size == 1 -> Intent(Intent.ACTION_SEND).apply {
                putExtra(Intent.EXTRA_STREAM, uris[0])
            }
            else -> Intent(Intent.ACTION_SEND).apply { type = "text/plain" }
        }
        send.type = mime ?: mimeOf(paths.firstOrNull() ?: "")
        if (text != null) send.putExtra(Intent.EXTRA_TEXT, text)
        send.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        if (uris.isNotEmpty()) {
            val clip = ClipData.newUri(activity.contentResolver, "files", uris[0])
            uris.drop(1).forEach { clip.addItem(ClipData.Item(it)) }
            send.clipData = clip
        }
        val chooser = Intent.createChooser(send, null)
        oemChooserAction()?.let { chooser.action = it }
        activity.startActivity(chooser)
    }

    private fun mimeOf(path: String): String {
        val ext = path.substringAfterLast('.', "").lowercase()
        return MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext)
            ?: "application/octet-stream"
    }

    /// The Honor / Huawei share panel replaces the plain chooser for their action.
    private fun oemChooserAction(): String? {
        val known = listOf(
            "com.hihonor.intent.action.hwCHOOSER" to "com.hihonor.android.internal.app",
            "com.huawei.intent.action.hwCHOOSER" to "com.huawei.android.internal.app",
        )
        for ((action, pkg) in known) {
            try {
                val info = activity.packageManager
                    .resolveActivity(Intent(action), PackageManager.MATCH_DEFAULT_ONLY)
                if (info?.activityInfo?.packageName == pkg) return action
            } catch (e: Exception) {
            }
        }
        return null
    }
}
