package com.islamws.all_in_one

import android.app.Activity
import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * Verifies a downloaded Mediora APK before handing it to Android's installer.
 *
 * Mirrors Bab's Updater checks: same package name, strictly newer versionCode,
 * matching offered build number, and identical signing certificate. Any file
 * that fails verification is deleted immediately.
 */
class AppUpdater(private val activity: Activity) {

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "canInstall" -> {
                val allowed = Build.VERSION.SDK_INT < 26 ||
                    activity.packageManager.canRequestPackageInstalls()
                result.success(allowed)
            }
            "openInstallPermission" -> {
                try {
                    val intent = Intent(
                        Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                        Uri.parse("package:" + activity.packageName)
                    )
                    intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    activity.startActivity(intent)
                    result.success(true)
                } catch (e: Throwable) {
                    result.error("permission", e.message ?: "Couldn't open install settings", null)
                }
            }
            "installApk" -> {
                val path = call.argument<String>("path")
                val expectedBuild = call.argument<Number>("expectedBuild")?.toInt()
                if (path.isNullOrBlank() || expectedBuild == null) {
                    result.error("args", "Missing update path or build number", null)
                    return
                }
                val file = File(path)
                val problem = verify(file, expectedBuild)
                if (problem != null) {
                    try { file.delete() } catch (_: Throwable) {}
                    result.success(mapOf("ok" to false, "error" to problem))
                    return
                }
                try {
                    val uri = FileProvider.getUriForFile(
                        activity,
                        activity.packageName + ".files",
                        file
                    )
                    val intent = Intent(Intent.ACTION_VIEW).apply {
                        setDataAndType(uri, "application/vnd.android.package-archive")
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                    activity.startActivity(intent)
                    result.success(mapOf("ok" to true))
                } catch (e: Throwable) {
                    result.success(mapOf("ok" to false, "error" to "Android's installer would not open"))
                }
            }
            else -> result.notImplemented()
        }
    }

    @Suppress("DEPRECATION")
    private fun verify(file: File, expectedBuild: Int): String? {
        if (!file.exists() || file.length() <= 0L) return "the update file is missing"
        val pm = activity.packageManager
        val flags = if (Build.VERSION.SDK_INT >= 28) {
            PackageManager.GET_SIGNING_CERTIFICATES
        } else {
            PackageManager.GET_SIGNATURES
        }
        val theirs = pm.getPackageArchiveInfo(file.path, flags)
            ?: return "the file is not a valid app"
        if (theirs.packageName != activity.packageName) {
            return "the file is not Mediora"
        }
        val mine = pm.getPackageInfo(activity.packageName, flags)
        val currentCode = versionCodeOf(mine)
        val newCode = versionCodeOf(theirs)
        if (newCode <= currentCode) return "it is not newer than this version"
        if (newCode != expectedBuild) return "the file does not match the offered build"
        val theirSigners = signers(theirs)
        val mySigners = signers(mine)
        if (theirSigners.isEmpty() || theirSigners != mySigners) {
            return "it is not signed with Mediora's key"
        }
        return null
    }

    @Suppress("DEPRECATION")
    private fun versionCodeOf(info: PackageInfo): Int =
        if (Build.VERSION.SDK_INT >= 28) info.longVersionCode.toInt() else info.versionCode

    @Suppress("DEPRECATION")
    private fun signers(info: PackageInfo): Set<String> {
        val raw = if (Build.VERSION.SDK_INT >= 28) {
            info.signingInfo?.apkContentsSigners?.toList() ?: emptyList()
        } else {
            info.signatures?.toList() ?: emptyList()
        }
        return raw.map { it.toCharsString() }.toSet()
    }
}
