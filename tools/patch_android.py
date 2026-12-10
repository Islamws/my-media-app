import glob
import re

# 1) Manifest: permissions + audio service
p = 'android/app/src/main/AndroidManifest.xml'
s = open(p, encoding='utf-8').read()

perms = '''
    <uses-permission android:name="android.permission.INTERNET"/>
    <uses-permission android:name="android.permission.READ_EXTERNAL_STORAGE"/>
    <uses-permission android:name="android.permission.MANAGE_EXTERNAL_STORAGE"/>
    <uses-permission android:name="android.permission.WAKE_LOCK"/>
    <uses-permission android:name="android.permission.FOREGROUND_SERVICE"/>
    <uses-permission android:name="android.permission.FOREGROUND_SERVICE_MEDIA_PLAYBACK"/>
    <uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>
    <uses-permission android:name="android.permission.QUERY_ALL_PACKAGES"/>
    <uses-permission android:name="android.permission.REQUEST_DELETE_PACKAGES"/>
'''

services = '''
        <service android:name="com.ryanheise.audioservice.AudioService"
            android:foregroundServiceType="mediaPlayback"
            android:exported="true">
            <intent-filter>
                <action android:name="android.media.browse.MediaBrowserService"/>
            </intent-filter>
        </service>
        <receiver android:name="com.ryanheise.audioservice.MediaButtonReceiver"
            android:exported="true">
            <intent-filter>
                <action android:name="android.intent.action.MEDIA_BUTTON"/>
            </intent-filter>
        </receiver>
'''

if 'MANAGE_EXTERNAL_STORAGE' not in s:
    s = s.replace('<application', perms + '<application', 1)
    s = s.replace('</application>', services + '</application>', 1)

s = re.sub(r'android:label="[^"]*"', 'android:label="All in One"', s, count=1)
open(p, 'w', encoding='utf-8').write(s)

# 2) MainActivity: extends AudioServiceActivity (background music) and
#    answers the "allinone/apps" channel used by the Apps screen.
kt = r'''package com.islamws.all_in_one

import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File

class MainActivity : AudioServiceActivity() {
    private val main = Handler(Looper.getMainLooper())

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "allinone/apps")
            .setMethodCallHandler { call, result ->
                val pkg: String = call.argument<String>("package") ?: ""
                when (call.method) {
                    "list" -> Thread {
                        try {
                            val apps = listApps()
                            main.post { result.success(apps) }
                        } catch (e: Exception) {
                            main.post { result.error("list", e.toString(), null) }
                        }
                    }.start()
                    "icon" -> Thread {
                        var bytes: ByteArray? = null
                        try { bytes = iconPng(pkg) } catch (e: Exception) { }
                        main.post { result.success(bytes) }
                    }.start()
                    "launch" -> {
                        val i = packageManager.getLaunchIntentForPackage(pkg)
                        if (i != null) startActivity(i)
                        result.success(i != null)
                    }
                    "settings" -> {
                        startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:" + pkg)))
                        result.success(true)
                    }
                    "uninstall" -> {
                        startActivity(Intent(Intent.ACTION_DELETE, Uri.parse("package:" + pkg)))
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    @Suppress("DEPRECATION")
    private fun installed(): List<PackageInfo> =
        if (Build.VERSION.SDK_INT >= 33)
            packageManager.getInstalledPackages(PackageManager.PackageInfoFlags.of(0L))
        else packageManager.getInstalledPackages(0)

    private fun listApps(): List<Map<String, Any>> {
        val pm = packageManager
        val out = ArrayList<Map<String, Any>>()
        for (p in installed()) {
            val a: ApplicationInfo = p.applicationInfo ?: continue
            if (pm.getLaunchIntentForPackage(p.packageName) == null) continue
            val splits = ArrayList<String>()
            a.splitSourceDirs?.let { splits.addAll(it) }
            var size = File(a.sourceDir).length()
            for (s in splits) size += File(s).length()
            val m = HashMap<String, Any>()
            m["name"] = a.loadLabel(pm).toString()
            m["package"] = p.packageName
            m["version"] = p.versionName ?: ""
            m["apk"] = a.sourceDir
            m["splits"] = splits
            m["size"] = size
            m["installed"] = p.firstInstallTime
            m["updated"] = p.lastUpdateTime
            m["system"] = (a.flags and ApplicationInfo.FLAG_SYSTEM) != 0
            out.add(m)
        }
        return out
    }

    private fun iconPng(pkg: String): ByteArray {
        val d = packageManager.getApplicationIcon(pkg)
        val size = 144
        val bmp = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        d.setBounds(0, 0, size, size)
        d.draw(Canvas(bmp))
        val bos = ByteArrayOutputStream()
        bmp.compress(Bitmap.CompressFormat.PNG, 100, bos)
        return bos.toByteArray()
    }
}
'''
for f in glob.glob('android/app/src/main/**/MainActivity.kt', recursive=True):
    open(f, 'w', encoding='utf-8').write(kt)
    print('patched', f)

# 3) Skip the release "lint vital" check: Android lint crashes on
#    webview_flutter_android's generated code (a lint bug, not ours).
for f, block in [
    ('android/build.gradle.kts', '''
subprojects {
    tasks.configureEach {
        if (name.startsWith("lintVital")) enabled = false
    }
}
'''),
    ('android/build.gradle', '''
subprojects {
    tasks.configureEach { t ->
        if (t.name.startsWith("lintVital")) t.enabled = false
    }
}
'''),
]:
    try:
        s = open(f, encoding='utf-8').read()
    except FileNotFoundError:
        continue
    if 'lintVital' not in s:
        open(f, 'a', encoding='utf-8').write(block)
        print('patched', f)
