import glob
import json
import re
from pathlib import Path

# 1) Manifest: permissions + audio service
p = 'android/app/src/main/AndroidManifest.xml'
s = open(p, encoding='utf-8').read()

perms = '''
    <uses-permission android:name="android.permission.INTERNET"/>
    <uses-permission android:name="android.permission.MODIFY_AUDIO_SETTINGS"/>
    <uses-permission android:name="android.permission.READ_EXTERNAL_STORAGE"/>
    <uses-permission android:name="android.permission.MANAGE_EXTERNAL_STORAGE"/>
    <uses-permission android:name="android.permission.WAKE_LOCK"/>
    <uses-permission android:name="android.permission.CHANGE_WIFI_MULTICAST_STATE"/>
    <uses-permission android:name="android.permission.ACCESS_WIFI_STATE"/>
    <uses-permission android:name="android.permission.FOREGROUND_SERVICE"/>
    <uses-permission android:name="android.permission.FOREGROUND_SERVICE_MEDIA_PLAYBACK"/>
    <uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>
    <uses-permission android:name="android.permission.QUERY_ALL_PACKAGES"/>
    <uses-permission android:name="android.permission.REQUEST_IGNORE_BATTERY_OPTIMIZATIONS"/>
    <uses-permission android:name="android.permission.REQUEST_DELETE_PACKAGES"/>
    <uses-permission android:name="android.permission.REQUEST_INSTALL_PACKAGES"/>
    <uses-permission android:name="android.permission.WRITE_SETTINGS"/>
    <uses-permission android:name="android.permission.USE_BIOMETRIC"/>
    <uses-permission android:name="android.permission.SET_WALLPAPER"/>
'''

services = '''
        <service android:name="com.ryanheise.audioservice.AudioService"
            android:foregroundServiceType="mediaPlayback"
            android:exported="true">
            <intent-filter>
                <action android:name="android.media.browse.MediaBrowserService"/>
            </intent-filter>
        </service>
        <service android:name=".KeepAliveService"
            android:foregroundServiceType="mediaPlayback"
            android:exported="false"/>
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

# Route only handled MIME types to the existing MainActivity.
open_types = json.loads(Path(__file__).with_name('open_with_types.json').read_text())
if '<!-- Open with files -->' not in s:
    activity = re.search(r'<activity\b[^>]*android:name="\.MainActivity"[^>]*>', s)
    if activity is None:
        raise SystemExit('MainActivity manifest declaration not found')
    data = '\n'.join(f'                <data android:mimeType="{mime}"/>'
                     for family in open_types.values() for mime in family)
    filters = f'''
            <!-- Receive shared photos, videos and files -->
            <intent-filter>
                <action android:name="android.intent.action.SEND"/>
                <action android:name="android.intent.action.SEND_MULTIPLE"/>
                <category android:name="android.intent.category.DEFAULT"/>
                <data android:mimeType="image/*"/>
                <data android:mimeType="video/*"/>
                <data android:mimeType="audio/*"/>
                <data android:mimeType="application/*"/>
            </intent-filter>
            <!-- Open with files -->
            <intent-filter>
                <action android:name="android.intent.action.VIEW"/>
                <category android:name="android.intent.category.DEFAULT"/>
                <data android:scheme="content"/>
{data}
            </intent-filter>
'''
    existing = re.search(r'<meta-data\b[^>]*android:name="flutter_deeplinking_enabled"[^>]*/>', s)
    if existing:
        s = s[:existing.start()] + re.sub(r'android:value="[^"]*"', 'android:value="false"', existing.group()) + s[existing.end():]
        activity = re.search(r'<activity\b[^>]*android:name="\.MainActivity"[^>]*>', s)
    else:
        filters += '            <meta-data android:name="flutter_deeplinking_enabled" android:value="false"/>\n'
    # Flutter's template is normally singleTop. Keep the same launch mode so
    # subsequent Open with intents go to onNewIntent on the existing activity.
    s = s[:activity.end()] + filters + s[activity.end():]

s = re.sub(r'android:label="[^"]*"', 'android:label="Mediora"', s, count=1)

# Many internet radio stations stream over plain http, which Android blocks for
# apps unless the app says otherwise. Android has no per-request opt-in, so the
# allowance is app-wide; the app itself only ever plays audio (radio streams
# and podcast episodes) over plain http, and the YouTube page and every other
# request are https only.
if 'android:usesCleartextTraffic' not in s:
    s = re.sub(r'<application\b', '<application\n        android:usesCleartextTraffic="true"', s, count=1)

# A provider so shared files can be handed to other apps as content URIs.
if 'androidx.core.content.FileProvider' not in s:
    s = s.replace('</application>', '''
        <provider android:name="androidx.core.content.FileProvider"
            android:authorities="${applicationId}.files"
            android:exported="false"
            android:grantUriPermissions="true">
            <meta-data android:name="android.support.FILE_PROVIDER_PATHS"
                android:resource="@xml/file_paths"/>
        </provider>
''' + '</application>', 1)
# Videos can keep playing in a small window over other apps.
if 'supportsPictureInPicture' not in s:
    s, n = re.subn(r'(<activity\b[^>]*android:name="\.MainActivity")',
                   r'\1\n            android:supportsPictureInPicture="true"', s, count=1)
    if n != 1:
        raise SystemExit('MainActivity manifest declaration not found (picture-in-picture)')
open(p, 'w', encoding='utf-8').write(s)

# Paths the provider may hand out.
import os as _os
_os.makedirs('android/app/src/main/res/xml', exist_ok=True)
open('android/app/src/main/res/xml/file_paths.xml', 'w', encoding='utf-8').write('''<?xml version="1.0" encoding="utf-8"?>
<paths>
    <root-path name="root" path="."/>
    <external-path name="external" path="."/>
    <files-path name="files" path="."/>
    <cache-path name="cache" path="."/>
</paths>
''')

# 1b) Small white icon for the music notification
import os
os.makedirs('android/app/src/main/res/drawable', exist_ok=True)
open('android/app/src/main/res/drawable/ic_stat_music.xml', 'w', encoding='utf-8').write('''<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="24dp" android:height="24dp"
    android:viewportWidth="24" android:viewportHeight="24">
    <path android:fillColor="#FFFFFFFF"
        android:pathData="M12,3v10.55c-0.59,-0.34 -1.27,-0.55 -2,-0.55 -2.21,0 -4,1.79 -4,4s1.79,4 4,4 4,-1.79 4,-4V7h4V3h-6z"/>
</vector>
''')

# 1c) Keep the notification icons: the release build strips resources that
#     the code only finds by name (audio_service does), which made Android
#     reject the music notification ("no valid small icon").
# App icon (Mediora logo): legacy PNGs plus an adaptive icon for Android 8+
import shutil as _shutil
_icon = Path(__file__).with_name('icon')
for _d in _icon.iterdir():
    _shutil.copytree(_d, f'android/app/src/main/res/{_d.name}', dirs_exist_ok=True)
print('icon copied')

os.makedirs('android/app/src/main/res/raw', exist_ok=True)
open('android/app/src/main/res/raw/keep.xml', 'w', encoding='utf-8').write('''<?xml version="1.0" encoding="utf-8"?>
<resources xmlns:tools="http://schemas.android.com/tools"
    tools:keep="@drawable/ic_stat_music,@mipmap/ic_launcher,@drawable/launch_background" />
''')

# 1d) Home-screen widget: its layout, its info file and its receiver.
os.makedirs('android/app/src/main/res/layout', exist_ok=True)
open('android/app/src/main/res/layout/recent_widget.xml', 'w', encoding='utf-8').write('''<?xml version="1.0" encoding="utf-8"?>
<LinearLayout xmlns:android="http://schemas.android.com/apk/res/android"
    android:id="@+id/widget_root"
    android:layout_width="match_parent"
    android:layout_height="match_parent"
    android:orientation="vertical"
    android:padding="12dp"
    android:background="@drawable/widget_background">

    <TextView
        android:layout_width="wrap_content"
        android:layout_height="wrap_content"
        android:text="@string/widget_title"
        android:textColor="#FFFFFFFF"
        android:textSize="13sp"
        android:textStyle="bold"
        android:paddingBottom="6dp"/>

    <TextView
        android:id="@+id/widget_empty"
        android:layout_width="match_parent"
        android:layout_height="wrap_content"
        android:text="@string/widget_empty"
        android:textColor="#CCFFFFFF"
        android:textSize="13sp"
        android:paddingTop="4dp"
        android:paddingBottom="4dp"/>

    <LinearLayout android:id="@+id/row1" style="@style/WidgetRow">
        <TextView android:id="@+id/row1_title" style="@style/WidgetRowTitle"/>
        <TextView android:id="@+id/row1_sub" style="@style/WidgetRowSub"/>
    </LinearLayout>

    <LinearLayout android:id="@+id/row2" style="@style/WidgetRow">
        <TextView android:id="@+id/row2_title" style="@style/WidgetRowTitle"/>
        <TextView android:id="@+id/row2_sub" style="@style/WidgetRowSub"/>
    </LinearLayout>

    <LinearLayout android:id="@+id/row3" style="@style/WidgetRow">
        <TextView android:id="@+id/row3_title" style="@style/WidgetRowTitle"/>
        <TextView android:id="@+id/row3_sub" style="@style/WidgetRowSub"/>
    </LinearLayout>

    <LinearLayout android:id="@+id/row4" style="@style/WidgetRow">
        <TextView android:id="@+id/row4_title" style="@style/WidgetRowTitle"/>
        <TextView android:id="@+id/row4_sub" style="@style/WidgetRowSub"/>
    </LinearLayout>
</LinearLayout>
''')

open('android/app/src/main/res/values/widget.xml', 'w', encoding='utf-8').write('''<?xml version="1.0" encoding="utf-8"?>
<resources>
    <string name="widget_title">Mediora</string>
    <string name="widget_empty">Nothing played yet. Open the app and play something.</string>
    <string name="widget_label">Recent media</string>

    <style name="WidgetRow">
        <item name="android:layout_width">match_parent</item>
        <item name="android:layout_height">wrap_content</item>
        <item name="android:orientation">vertical</item>
        <item name="android:paddingTop">6dp</item>
        <item name="android:paddingBottom">6dp</item>
    </style>

    <style name="WidgetRowTitle">
        <item name="android:layout_width">match_parent</item>
        <item name="android:layout_height">wrap_content</item>
        <item name="android:textColor">#FFFFFFFF</item>
        <item name="android:textSize">14sp</item>
        <item name="android:maxLines">1</item>
        <item name="android:ellipsize">end</item>
    </style>

    <style name="WidgetRowSub">
        <item name="android:layout_width">match_parent</item>
        <item name="android:layout_height">wrap_content</item>
        <item name="android:textColor">#B3FFFFFF</item>
        <item name="android:textSize">12sp</item>
        <item name="android:maxLines">1</item>
        <item name="android:ellipsize">end</item>
    </style>
</resources>
''')

os.makedirs('android/app/src/main/res/drawable', exist_ok=True)
open('android/app/src/main/res/drawable/widget_background.xml', 'w', encoding='utf-8').write('''<?xml version="1.0" encoding="utf-8"?>
<shape xmlns:android="http://schemas.android.com/apk/res/android"
    android:shape="rectangle">
    <corners android:radius="24dp"/>
    <solid android:color="#F21B1B1F"/>
</shape>
''')

open('android/app/src/main/res/xml/recent_widget_info.xml', 'w', encoding='utf-8').write('''<?xml version="1.0" encoding="utf-8"?>
<appwidget-provider xmlns:android="http://schemas.android.com/apk/res/android"
    android:initialLayout="@layout/recent_widget"
    android:minWidth="180dp"
    android:minHeight="140dp"
    android:targetCellWidth="3"
    android:targetCellHeight="3"
    android:resizeMode="horizontal|vertical"
    android:widgetCategory="home_screen"
    android:description="@string/widget_label"
    android:updatePeriodMillis="0"/>
''')

mp = 'android/app/src/main/AndroidManifest.xml'
ms = open(mp, encoding='utf-8').read()
if 'RecentWidgetProvider' not in ms:
    ms = ms.replace('</application>', '''
        <receiver android:name=".RecentWidgetProvider"
            android:label="@string/widget_label"
            android:exported="true">
            <intent-filter>
                <action android:name="android.appwidget.action.APPWIDGET_UPDATE"/>
            </intent-filter>
            <meta-data android:name="android.appwidget.provider"
                android:resource="@xml/recent_widget_info"/>
        </receiver>
''' + '</application>', 1)
    open(mp, 'w', encoding='utf-8').write(ms)
    print('patched', mp, '(widget)')

gp = 'android/app/build.gradle.kts'
g = open(gp, encoding='utf-8').read()
DEBUG_SIGN = '            signingConfig = signingConfigs.getByName("debug")'
RELEASE_SIGN = '''            // A real release key when CI wrote one (android/key.properties), so
            // every build keeps the same signature and installs over the last one.
            val keyProps = Properties()
            val keyFile = rootProject.file("key.properties")
            if (keyFile.exists()) keyFile.inputStream().use { keyProps.load(it) }
            signingConfig = if (keyProps.getProperty("storeFile") != null) {
                signingConfigs.create("allinoneRelease") {
                    storeFile = file(keyProps.getProperty("storeFile")!!)
                    storePassword = keyProps.getProperty("storePassword")
                    keyAlias = keyProps.getProperty("keyAlias")
                    keyPassword = keyProps.getProperty("keyPassword")
                }
            } else {
                // No key on this machine: fall back to the debug key.
                signingConfigs.getByName("debug")
            }'''
if 'import java.util.Properties' not in g:
    g = 'import java.util.Properties\n\n' + g
if 'allinoneRelease' not in g:
    if DEBUG_SIGN not in g:
        raise SystemExit('release signing line not found in build.gradle.kts')
    g = g.replace(DEBUG_SIGN, RELEASE_SIGN, 1)
# One architecture only: the phone is arm64, and the other copies of every
# native library were 31 MB he would never run. The filter is applied at
# packaging time because the Flutter plugin adds its own ABI list after
# defaultConfig is read.
if 'lib/armeabi-v7a/**' not in g:
    import re as _re
    m = _re.search(r'android\s*\{', g)
    if not m:
        raise SystemExit('android block not found in build.gradle.kts')
    block = '''
    packaging {
        jniLibs {
            // Only the phone's own architecture.
            excludes += listOf("lib/x86/**", "lib/x86_64/**", "lib/armeabi-v7a/**")
        }
    }
'''
    g = g[:m.end()] + block + g[m.end():]

if 'isShrinkResources' not in g:
    g = g.replace(RELEASE_SIGN,
                  RELEASE_SIGN + '\n'
                  '            // Keep every resource (icons are looked up by name).\n'
                  '            isShrinkResources = false', 1)
open(gp, 'w', encoding='utf-8').write(g)

# 2) MainActivity: extends AudioServiceActivity (background music) and
#    answers the "allinone/apps" channel used by the Apps screen.
kt = r'''package com.islamws.all_in_one

import android.content.ActivityNotFoundException
import android.content.Intent
import android.database.ContentObserver
import android.content.pm.ApplicationInfo
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.graphics.drawable.BitmapDrawable
import android.graphics.Bitmap
import android.graphics.drawable.Drawable
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.pdf.PdfRenderer
import android.content.ContentValues
import android.media.AudioManager
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricPrompt
import android.os.CancellationSignal
import android.content.Context
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMuxer
import android.media.MediaScannerConnection
import android.media.RingtoneManager
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.webkit.MimeTypeMap
import java.util.concurrent.CountDownLatch
import net.sf.sevenzipjbinding.ExtractAskMode
import net.sf.sevenzipjbinding.ExtractOperationResult
import net.sf.sevenzipjbinding.IArchiveExtractCallback
import net.sf.sevenzipjbinding.ICryptoGetTextPassword
import net.sf.sevenzipjbinding.IInArchive
import net.sf.sevenzipjbinding.ISequentialOutStream
import net.sf.sevenzipjbinding.PropID
import net.sf.sevenzipjbinding.SevenZip
import net.sf.sevenzipjbinding.impl.RandomAccessFileInStream
import java.io.BufferedOutputStream
import java.io.OutputStream
import java.io.RandomAccessFile
import java.util.concurrent.TimeUnit
import android.os.ParcelFileDescriptor
import android.net.Uri
import android.app.ActivityManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.ComponentName
import android.os.PowerManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileOutputStream
import java.nio.ByteBuffer
import java.util.concurrent.Executors
import java.util.Locale
import java.util.UUID

class MainActivity : AudioServiceActivity() {
    private val main = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor()
    private var musicEq: android.media.audiofx.Equalizer? = null
    private var eqSession = 0
    private var musicLevel: android.media.audiofx.AudioEffect? = null
    private var levelSession = 0
    private var pdf: PdfRenderer? = null
    private var wakeLock: PowerManager.WakeLock? = null

    private var mediaChanges: MethodChannel? = null
    private var mediaObserver: ContentObserver? = null
    private val mediaWorker = Executors.newSingleThreadExecutor()

    private var volumeReceiver: android.content.BroadcastReceiver? = null
    private var driveAccess: DriveAccess? = null

    // Picture-in-picture for the video player. The player tells us when a
    // video is on screen (and its shape); leaving the app with Home then
    // shrinks it into a small window, if he turned that on.
    private var pipChannel: MethodChannel? = null
    private var pipAuto = false
    private var pipAspect = android.util.Rational(16, 9)

    private fun enterPip(): Boolean {
        if (Build.VERSION.SDK_INT < 26 ||
            !packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)) return false
        return try {
            enterPictureInPictureMode(android.app.PictureInPictureParams.Builder()
                .setAspectRatio(pipAspect).build())
        } catch (e: Exception) { false }
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        if (pipAuto) enterPip()
    }

    override fun onPictureInPictureModeChanged(inPip: Boolean, newConfig: android.content.res.Configuration) {
        super.onPictureInPictureModeChanged(inPip, newConfig)
        pipChannel?.invokeMethod("changed", inPip)
    }

    @Deprecated("Android's own folder picker answers here")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (driveAccess?.onResult(requestCode, resultCode, data) == true) return
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
    }

    /// Tells the app the moment a flash drive or memory card is plugged in,
    /// ejected or pulled out, so it shows up without restarting the app.
    private fun watchVolumes(engine: FlutterEngine) {
        val channel = MethodChannel(engine.dartExecutor.binaryMessenger, "allinone/volumes")
        val receiver = object : android.content.BroadcastReceiver() {
            override fun onReceive(context: Context?, intent: Intent?) {
                // Android sends this as soon as the drive is mounted; the path
                // can take a moment to be readable, so the app looks again.
                channel.invokeMethod("changed", intent?.action)
            }
        }
        val filter = android.content.IntentFilter().apply {
            addAction(Intent.ACTION_MEDIA_MOUNTED)
            addAction(Intent.ACTION_MEDIA_UNMOUNTED)
            addAction(Intent.ACTION_MEDIA_EJECT)
            addAction(Intent.ACTION_MEDIA_REMOVED)
            addAction(Intent.ACTION_MEDIA_BAD_REMOVAL)
            addDataScheme("file")
        }
        try {
            volumeReceiver?.let { unregisterReceiver(it) }
        } catch (_: Exception) {}
        volumeReceiver = receiver
        try {
            if (Build.VERSION.SDK_INT >= 33) {
                registerReceiver(receiver, filter, Context.RECEIVER_EXPORTED)
            } else {
                registerReceiver(receiver, filter)
            }
        } catch (_: Exception) {}
    }

    private fun watchMedia(engine: FlutterEngine) {
        val channel = MethodChannel(engine.dartExecutor.binaryMessenger, "allinone/media-changes")
        mediaChanges = channel
        val observer = object : ContentObserver(main) {
            override fun onChange(selfChange: Boolean, uri: Uri?) {
                mediaChanges?.invokeMethod("changed", null)
            }
        }
        mediaObserver?.let { contentResolver.unregisterContentObserver(it) }
        mediaObserver = observer
        for (uri in listOf(MediaStore.Images.Media.EXTERNAL_CONTENT_URI,
            MediaStore.Video.Media.EXTERNAL_CONTENT_URI,
            MediaStore.Audio.Media.EXTERNAL_CONTENT_URI)) {
            contentResolver.registerContentObserver(uri, true, observer)
        }
        channel.setMethodCallHandler { call, result ->
            if (call.method != "recent") {
                result.notImplemented()
            } else {
                val since = call.argument<Number>("since")?.toLong() ?: 0L
                mediaWorker.execute {
                    try {
                        val paths = recentMedia(since)
                        main.post { result.success(paths) }
                    } catch (_: Exception) {
                        main.post { result.error("media_query_failed", "Media index unavailable", null) }
                    }
                }
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun recentMedia(since: Long): List<String> {
        val paths = linkedSetOf<String>()
        val volumes = if (Build.VERSION.SDK_INT >= 29) MediaStore.getExternalVolumeNames(this)
            else setOf("external")
        for (volume in volumes) {
            val filter = "(${MediaStore.MediaColumns.DATE_ADDED} >= ? OR ${MediaStore.MediaColumns.DATE_MODIFIED} >= ?)" +
                if (Build.VERSION.SDK_INT >= 30) " AND is_pending = 0 AND is_trashed = 0"
                else if (Build.VERSION.SDK_INT >= 29) " AND is_pending = 0" else ""
            val kinds = listOf(MediaStore.Images.Media.getContentUri(volume),
                MediaStore.Video.Media.getContentUri(volume), MediaStore.Audio.Media.getContentUri(volume))
            for (uri in kinds) {
                val cursor = contentResolver.query(uri, arrayOf(MediaStore.MediaColumns.DATA),
                    filter, arrayOf(since.toString(), since.toString()), null)
                    ?: throw java.io.IOException("No media index")
                cursor.use { rows ->
                    while (rows.moveToNext()) {
                        if (!rows.isNull(0)) paths.add(rows.getString(0))
                    }
                }
            }
        }
        return paths.toList()
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        mediaObserver?.let { contentResolver.unregisterContentObserver(it) }
        mediaObserver = null
        mediaChanges?.setMethodCallHandler(null)
        mediaChanges = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onDestroy() {
        worker.execute {
            musicEq?.release(); musicEq = null; eqSession = 0
            musicLevel?.release(); musicLevel = null; levelSession = 0
        }
        mediaWorker.shutdown()
        try { volumeReceiver?.let { unregisterReceiver(it) } } catch (_: Exception) {}
        volumeReceiver = null
        super.onDestroy()
    }

    private val pendingOpen = ArrayDeque<Pair<Uri, String?>>()
    private var openChannel: MethodChannel? = null
    private val openMimes = mapOf(
__OPEN_WITH_MIMES__
    )

    private var pendingWidgetPath: String? = null

    private fun queueWidgetOpen(source: Intent?) {
        val path = source?.getStringExtra("widget_path") ?: return
        source.removeExtra("widget_path")
        if (path.isEmpty()) return
        pendingWidgetPath = path
    }

    private val pendingShares = ArrayDeque<Map<String, String>>()
    private var shareChannel: MethodChannel? = null

    /// Photos, videos and files shared into the app from another app.
    @Suppress("DEPRECATION")
    private fun queueShare(source: Intent?) {
        if (source == null) return
        val action = source.action
        if (action != Intent.ACTION_SEND && action != Intent.ACTION_SEND_MULTIPLE) return
        if ((source.flags and Intent.FLAG_GRANT_READ_URI_PERMISSION) == 0) return
        val uris = linkedSetOf<Uri>()
        source.getParcelableExtra<Uri>(Intent.EXTRA_STREAM)?.let { uris.add(it) }
        source.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM)?.let { uris.addAll(it) }
        source.clipData?.let { clip ->
            for (i in 0 until clip.itemCount) clip.getItemAt(i)?.uri?.let { uris.add(it) }
        }
        var added = false
        for (uri in uris) {
            // Only read what the sending app handed over, never our own files.
            if (uri.scheme != "content") continue
            if (uri.authority == packageName || uri.authority?.startsWith("$packageName.") == true) continue
            if (pendingShares.size >= 20) break
            try {
                pendingShares.addLast(copyShared(uri))
                added = true
            } catch (e: Exception) {
                // One unreadable item must not lose the rest.
            }
        }
        if (added) shareChannel?.invokeMethod("ready", null)
    }

    /// Copies one shared item into our own cache and says where it landed.
    private fun copyShared(uri: Uri): Map<String, String> {
        val mime = contentResolver.getType(uri)?.lowercase(Locale.ROOT) ?: ""
        val display = contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
            ?.use { if (it.moveToFirst() && !it.isNull(0)) it.getString(0) else null }
        var name = (display ?: "Shared file").replace(Regex("[^\\p{L}\\p{N} ._()-]"), "_")
            .trim(' ', '.').takeLast(120).ifEmpty { "Shared file" }
        if (!name.contains('.')) {
            val ext = MimeTypeMap.getSingleton().getExtensionFromMimeType(mime)
            if (ext != null) name = "$name.$ext"
        }
        val folder = File(File(cacheDir, "share-in"), UUID.randomUUID().toString())
        if (!folder.mkdirs()) throw java.io.IOException("No room for the shared file")
        val file = File(folder, name)
        val input = contentResolver.openInputStream(uri)
            ?: throw java.io.IOException("Couldn't read the shared file")
        input.use { src ->
            file.outputStream().use { out ->
                val buf = ByteArray(128 * 1024)
                var total = 0L
                val limit = minOf(8L * 1024 * 1024 * 1024, cacheDir.usableSpace - 128L * 1024 * 1024)
                while (true) {
                    val n = src.read(buf)
                    if (n < 0) break
                    total += n
                    if (total > limit) throw java.io.IOException("Not enough space for the shared file")
                    out.write(buf, 0, n)
                }
            }
        }
        return mapOf("path" to file.absolutePath, "name" to name, "mime" to mime)
    }

    private fun queueOpen(source: Intent?) {
        if (source == null || source.action != Intent.ACTION_VIEW) return
        val uri = source.data ?: return
        // Never treat an external URI as a raw filesystem path, and don't
        // read any provider without an incoming read grant.
        if (uri.scheme != "content" || uri.authority == packageName ||
            uri.authority?.startsWith("$packageName.") == true ||
            (source.flags and Intent.FLAG_GRANT_READ_URI_PERMISSION) == 0) return
        if (pendingOpen.size >= 4) pendingOpen.removeFirst()
        pendingOpen.addLast(uri to source.type)
        openChannel?.invokeMethod("ready", null)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        queueWidgetOpen(intent)
        queueOpen(intent)
        queueShare(intent)
    }

    private fun importOpen(uri: Uri, declaredMime: String?): Map<String, String> {
        val providedMime = contentResolver.getType(uri)?.lowercase(Locale.ROOT)
        val declared = declaredMime?.lowercase(Locale.ROOT)
        val match = openMimes[providedMime] ?: openMimes[declared]
            ?: throw IllegalArgumentException("This file type is not supported")
        val display = contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
            ?.use { if (it.moveToFirst() && !it.isNull(0)) it.getString(0) else null }
        val supported = openMimes.values.filter { it.first == match.first }.map { it.second }.toSet()
        val name = (display ?: "Opened file").replace(Regex("[^\\p{L}\\p{N} ._()-]"), "_")
            .trim(' ', '.').takeLast(120).ifEmpty { "Opened file" }
        val finalName = if (supported.any { name.lowercase(Locale.ROOT).endsWith(".$it") })
            name else "$name.${match.second}"
        val root = File(cacheDir, "open-with")
        val folder = File(root, UUID.randomUUID().toString())
        if (!folder.mkdirs()) throw java.io.IOException("Couldn't make a temporary folder")
        val file = File(folder, finalName)
        try {
            val input = contentResolver.openInputStream(uri) ?: throw java.io.IOException("Couldn't read the file")
            input.use { src ->
                file.outputStream().use { out ->
                    val buf = ByteArray(128 * 1024)
                    var total = 0L
                    val limit = minOf(8L * 1024 * 1024 * 1024, cacheDir.usableSpace - 128L * 1024 * 1024)
                    while (true) {
                        val n = src.read(buf)
                        if (n < 0) break
                        total += n
                        if (total > limit) throw java.io.IOException("Not enough space to open this file, or it is too large")
                        out.write(buf, 0, n)
                    }
                    if (total == 0L) throw java.io.IOException("The file is empty")
                }
            }
            return mapOf("path" to file.absolutePath, "type" to match.first)
        } catch (e: Exception) {
            folder.deleteRecursively()
            throw e
        }
    }

    /// The music notification's channel. Normal importance (shows in the
    /// status bar and on the lock screen, which phones like Honor hide for
    /// "low" notifications) but silent and without vibration.
    private fun createMusicChannel() {
        if (Build.VERSION.SDK_INT < 26) return
        try {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            nm.deleteNotificationChannel("com.islamws.all_in_one.audio") // old, low importance
            if (nm.getNotificationChannel("com.islamws.all_in_one.music") == null) {
                val ch = NotificationChannel("com.islamws.all_in_one.music", "Music playback",
                    NotificationManager.IMPORTANCE_DEFAULT)
                ch.setSound(null, null)
                ch.enableVibration(false)
                ch.enableLights(false)
                ch.setShowBadge(false)
                ch.lockscreenVisibility = android.app.Notification.VISIBILITY_PUBLIC
                ch.description = "Shows the song that is playing with play/pause controls"
                nm.createNotificationChannel(ch)
            }
        } catch (e: Exception) { }
    }

    private fun notificationsOn(): Boolean {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (!nm.areNotificationsEnabled()) return false
        if (Build.VERSION.SDK_INT >= 26) {
            val ch = nm.getNotificationChannel("com.islamws.all_in_one.music")
            if (ch != null && ch.importance == NotificationManager.IMPORTANCE_NONE) return false
        }
        return true
    }

    /// What the phone says about notifications and the music service, shown
    /// on the "Keep music playing" page to find why the notification is missing.
    private fun musicDiag(): Map<String, Any?> {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val out = HashMap<String, Any?>()
        out["sdk"] = Build.VERSION.SDK_INT
        out["model"] = Build.MANUFACTURER + " " + Build.MODEL
        out["appNotifications"] = nm.areNotificationsEnabled()
        out["icon"] = resources.getIdentifier("ic_stat_music", "drawable", packageName) != 0 &&
            R.drawable.ic_stat_music != 0
        if (Build.VERSION.SDK_INT >= 33) {
            out["postPermission"] = checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) ==
                PackageManager.PERMISSION_GRANTED
        }
        if (Build.VERSION.SDK_INT >= 26) {
            val ch = nm.getNotificationChannel("com.islamws.all_in_one.music")
            out["channel"] = ch?.importance ?: -1
            out["channels"] = nm.notificationChannels.joinToString { it.id + "=" + it.importance }
        }
        var running = false
        var foreground = false
        try {
            val am = getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
            @Suppress("DEPRECATION")
            for (s in am.getRunningServices(100)) {
                if (s.service.className == "com.ryanheise.audioservice.AudioService") {
                    running = true
                    foreground = foreground || s.foreground
                }
            }
        } catch (e: Exception) { }
        out["serviceRunning"] = running
        out["serviceForeground"] = foreground
        out["activeNotifications"] = try {
            nm.activeNotifications.joinToString { it.id.toString() + "@" + (it.notification.channelId ?: "") }
        } catch (e: Exception) { "?" }
        return out
    }

    /// Posts a plain test notification on the music channel.
    private fun testNotification(): String {
        return try {
            @Suppress("DEPRECATION")
            val b = if (Build.VERSION.SDK_INT >= 26)
                android.app.Notification.Builder(this, "com.islamws.all_in_one.music")
            else android.app.Notification.Builder(this)
            val n = b.setSmallIcon(R.drawable.ic_stat_music)
                .setContentTitle("Mediora")
                .setContentText("Test: if you can see this, notifications work")
                .setAutoCancel(true)
                .build()
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            nm.notify(7777, n)
            "ok"
        } catch (e: SecurityException) { "permission" } catch (e: Exception) { e.toString() }
    }

    private fun openNotificationSettings() {
        val i = if (Build.VERSION.SDK_INT >= 26)
            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
        else
            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName"))
        startActivity(i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
    }

    /// Keeps the CPU running while music plays, so the phone doesn't put the
    /// app to sleep with the screen off.
    private fun keepAwake(on: Boolean) {
        try {
            if (on) {
                val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
                val wl = wakeLock ?: pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "AllInOne:music").also {
                    it.setReferenceCounted(false)
                    wakeLock = it
                }
                wl.acquire(6 * 60 * 60 * 1000L)
            } else {
                wakeLock?.let { if (it.isHeld) it.release() }
            }
        } catch (e: Exception) { }
    }

    /// Opens the phone maker's "auto-launch / run in background" screen
    /// (Honor, Huawei, Xiaomi, Oppo, Vivo, Samsung...). Falls back to the
    /// app's own settings page.
    private fun openAppLaunch(): String {
        val screens = listOf(
            ComponentName("com.hihonor.systemmanager", "com.hihonor.systemmanager.startupmgr.ui.StartupNormalAppListActivity"),
            ComponentName("com.huawei.systemmanager", "com.huawei.systemmanager.startupmgr.ui.StartupNormalAppListActivity"),
            ComponentName("com.huawei.systemmanager", "com.huawei.systemmanager.appcontrol.activity.StartupAppControlActivity"),
            ComponentName("com.huawei.systemmanager", "com.huawei.systemmanager.optimize.process.ProtectActivity"),
            ComponentName("com.miui.securitycenter", "com.miui.permcenter.autostart.AutoStartManagementActivity"),
            ComponentName("com.coloros.safecenter", "com.coloros.safecenter.permission.startup.StartupAppListActivity"),
            ComponentName("com.oplus.safecenter", "com.oplus.safecenter.permission.startup.StartupAppListActivity"),
            ComponentName("com.vivo.permissionmanager", "com.vivo.permissionmanager.activity.BgStartUpManagerActivity"),
            ComponentName("com.samsung.android.lool", "com.samsung.android.sm.ui.battery.BatteryActivity"),
        )
        for (c in screens) {
            try {
                startActivity(Intent().setComponent(c).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                return "ok"
            } catch (e: Exception) { }
        }
        return try {
            startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName"))
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            "details"
        } catch (e: Exception) { "none" }
    }
    private var pdfFd: ParcelFileDescriptor? = null

    /// Runs [job] off the UI thread and answers Flutter with its result.
    private fun background(result: MethodChannel.Result, job: () -> Any?) {
        worker.execute {
            try {
                val value = job()
                main.post { result.success(value) }
            } catch (e: SecurityException) {
                main.post { result.error("protected", "This PDF is password-protected.", null) }
            } catch (e: Throwable) {
                main.post { result.error("failed", e.message ?: e.toString(), null) }
            }
        }
    }

    private fun closePdf() {
        try { pdf?.close() } catch (e: Exception) { }
        try { pdfFd?.close() } catch (e: Exception) { }
        pdf = null
        pdfFd = null
    }

    private fun save(bmp: Bitmap, out: String, jpg: Boolean) {
        File(out).parentFile?.mkdirs()
        FileOutputStream(out).use {
            bmp.compress(if (jpg) Bitmap.CompressFormat.JPEG else Bitmap.CompressFormat.PNG, 95, it)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        createMusicChannel()
        watchMedia(flutterEngine)
        watchVolumes(flutterEngine)
        openChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "allinone/open-with")
        openChannel?.setMethodCallHandler { call, result ->
            if (call.method == "openChooser") {
                // Android's own chooser, for when the app list comes back empty
                // or the caller just wants the system's dialog. The open_filex
                // plugin never registers in this build, so its channel throws
                // and every "open with another app" died silently.
                val path = call.argument<String>("path")
                val mime = call.argument<String>("mime") ?: "*/*"
                if (path == null) {
                    result.error("bad_args", "No file given", null)
                    return@setMethodCallHandler
                }
                try {
                    val uri = androidx.core.content.FileProvider.getUriForFile(
                        this, "$packageName.files", File(path))
                    val send = Intent(Intent.ACTION_VIEW)
                        .setDataAndType(uri, mime)
                        .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    val chooser = Intent.createChooser(send, "Open with")
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    startActivity(chooser)
                    result.success(null)
                } catch (e: ActivityNotFoundException) {
                    result.error("missing", "No app on this phone can open it", null)
                } catch (e: Exception) {
                    result.error("open_failed", e.message ?: "Couldn't open it", null)
                }
            } else if (call.method == "openWith") {
                // Hand one file to one named app: Google Sheets is what he
                // wants for a workbook, and the system chooser buries it.
                val path = call.argument<String>("path")
                val pkg = call.argument<String>("package")
                val mime = call.argument<String>("mime") ?: "application/octet-stream"
                if (path == null) {
                    result.error("bad_args", "No file given", null)
                    return@setMethodCallHandler
                }
                try {
                    val uri = androidx.core.content.FileProvider.getUriForFile(
                        this, "$packageName.files", File(path))
                    val send = Intent(Intent.ACTION_VIEW)
                        .setDataAndType(uri, mime)
                        .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    if (pkg != null) {
                        send.setPackage(pkg)
                        if (send.resolveActivity(packageManager) == null) {
                            result.error("missing", "That app is not installed", null)
                            return@setMethodCallHandler
                        }
                    }
                    startActivity(send)
                    result.success(null)
                } catch (e: ActivityNotFoundException) {
                    result.error("missing", "That app is not installed", null)
                } catch (e: Exception) {
                    result.error("open_failed", e.message ?: "Couldn't open it", null)
                }
            } else if (call.method != "next") {
                result.notImplemented()
            } else if (pendingOpen.isEmpty()) {
                result.success(null)
            } else {
                val (uri, mime) = pendingOpen.removeFirst()
                worker.execute {
                    try {
                        val imported = importOpen(uri, mime)
                        main.post { result.success(imported) }
                    } catch (e: Exception) {
                        main.post { result.error("open_failed", "Couldn't open the shared file. Check its type, access, and available space.", null) }
                    }
                }
            }
        }
        queueOpen(intent)
        queueWidgetOpen(intent)
        val shareIn = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "allinone/share-in")
        shareChannel = shareIn
        shareIn.setMethodCallHandler { call, result ->
            if (call.method != "next") {
                result.notImplemented()
            } else if (pendingShares.isEmpty()) {
                result.success(null)
            } else {
                result.success(pendingShares.removeFirst())
            }
        }
        queueShare(intent)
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
                    "folderIcon" -> background(result) {
                        folderIcon(call.argument<String>("role") ?: "")
                    }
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

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "allinone/music-equalizer")
            .setMethodCallHandler { call, result ->
                background(result) {
                    when (call.method) {
                        "attach" -> {
                            val session = call.argument<Int>("session") ?: 0
                            if (session != eqSession || musicEq == null) {
                                musicEq?.release()
                                musicEq = null
                                eqSession = 0
                                if (session > 0) {
                                    musicEq = android.media.audiofx.Equalizer(0, session)
                                    eqSession = session
                                }
                            }
                            val eq = musicEq
                            if (eq == null) null else {
                                val range = eq.bandLevelRange
                                mapOf("min" to range[0].toInt(), "max" to range[1].toInt(),
                                    "bands" to (0 until eq.numberOfBands.toInt()).map { eq.getCenterFreq(it.toShort()) })
                            }
                        }
                        "enabled" -> {
                            val eq = musicEq ?: throw IllegalStateException("No audio session")
                            check(eq.setEnabled(call.argument<Boolean>("enabled") == true) == 0)
                            true
                        }
                        // Even volume: one compressor band over the whole range,
                        // lifted afterwards, with a limiter on top so nothing clips.
                        "level" -> {
                            val session = call.argument<Int>("session") ?: 0
                            val on = call.argument<Boolean>("on") == true
                            if (!on || session != levelSession) {
                                musicLevel?.release()
                                musicLevel = null
                                levelSession = 0
                            }
                            if (on && session > 0 && musicLevel == null &&
                                android.os.Build.VERSION.SDK_INT >= 28) {
                                val config = android.media.audiofx.DynamicsProcessing.Config.Builder(
                                    android.media.audiofx.DynamicsProcessing.VARIANT_FAVOR_FREQUENCY_RESOLUTION,
                                    2, false, 0, true, 1, false, 0, true).build()
                                val dp = android.media.audiofx.DynamicsProcessing(0, session, config)
                                dp.setMbcBandAllChannelsTo(0, android.media.audiofx.DynamicsProcessing.MbcBand(
                                    true, 20000f, 15f, 400f, 3.5f, -30f, 8f, -90f, 1f, 0f, 9f))
                                dp.setLimiterAllChannelsTo(android.media.audiofx.DynamicsProcessing.Limiter(
                                    true, true, 0, 1f, 80f, 10f, -1.5f, 0f))
                                dp.setEnabled(true)
                                musicLevel = dp
                                levelSession = session
                            }
                            on && musicLevel != null
                        }
                        "gain" -> {
                            val eq = musicEq ?: throw IllegalStateException("No audio session")
                            eq.setBandLevel(call.argument<Int>("band")!!.toShort(), call.argument<Int>("gain")!!.toShort())
                            true
                        }
                        else -> null
                    }
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "allinone/storage-info")
            .setMethodCallHandler { call, result ->
                if (call.method != "space") result.notImplemented()
                else background(result) {
                    val stat = android.os.StatFs(call.argument<String>("root")!!)
                    listOf(stat.totalBytes, stat.availableBytes)
                }
            }

        // Converter: PDF pages → images, JPEG encoding, media scan.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "allinone/convert")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "pdfOpen" -> background(result) {
                        closePdf()
                        val fd = ParcelFileDescriptor.open(
                            File(call.argument<String>("path")!!), ParcelFileDescriptor.MODE_READ_ONLY)
                        pdfFd = fd
                        val r = PdfRenderer(fd)
                        pdf = r
                        r.pageCount
                    }
                    "pdfRender" -> background(result) {
                        val r = pdf ?: throw IllegalStateException("No PDF open")
                        val page = r.openPage(call.argument<Int>("index")!!)
                        try {
                            var scale = call.argument<Int>("dpi")!! / 72f
                            // Keep one page under ~40 million pixels (memory).
                            val area = page.width.toFloat() * page.height * scale * scale
                            if (area > 40_000_000f) scale *= Math.sqrt(40_000_000.0 / area).toFloat()
                            val w = Math.max(1, (page.width * scale).toInt())
                            val h = Math.max(1, (page.height * scale).toInt())
                            val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
                            bmp.eraseColor(Color.WHITE)
                            page.render(bmp, null, null, PdfRenderer.Page.RENDER_MODE_FOR_PRINT)
                            save(bmp, call.argument<String>("out")!!, call.argument<Boolean>("jpg") ?: true)
                            bmp.recycle()
                        } finally {
                            page.close()
                        }
                        true
                    }
                    "pdfClose" -> background(result) { closePdf(); true }
                    "encodeJpg" -> background(result) {
                        val rgba = call.argument<ByteArray>("rgba")!!
                        val bmp = Bitmap.createBitmap(
                            call.argument<Int>("width")!!, call.argument<Int>("height")!!,
                            Bitmap.Config.ARGB_8888)
                        bmp.copyPixelsFromBuffer(ByteBuffer.wrap(rgba))
                        save(bmp, call.argument<String>("out")!!, true)
                        bmp.recycle()
                        true
                    }
                    "mediaScan" -> {
                        val paths = call.argument<List<String>>("paths") ?: emptyList()
                        MediaScannerConnection.scanFile(this, paths.toTypedArray(), null, null)
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }

        // Home-screen widget: the app hands it the last few things played,
        // and the widget hands back the item the user tapped.
        val widgetChannel =
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "allinone/widget")
        widgetChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "setRecent" -> {
                    try {
                        RecentWidgetProvider.save(this, call.argument<String>("items") ?: "[]")
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("widget", e.toString(), null)
                    }
                }
                "takeOpen" -> {
                    val path = pendingWidgetPath
                    pendingWidgetPath = null
                    result.success(path)
                }
                else -> result.notImplemented()
            }
        }
        widgetChannel.invokeMethod("ready", null)

        // Photos: unlock locked albums with fingerprint / face / screen lock.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "allinone/auth")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "authenticate" -> authenticate(call.argument<String>("title") ?: "Unlock", result)
                    else -> result.notImplemented()
                }
            }

        // Video editor: clip info, thumbnails and export (Media3 Transformer).
        val editor = VideoEditor(this)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "allinone/editor")
            .setMethodCallHandler { call, result -> editor.handle(call, result) }

        // Photo viewer: wallpaper, rotate, edit in another app.
        val photoChannel =
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "allinone/photo")
        val photo = PhotoTools(this, photoChannel)
        photoChannel.setMethodCallHandler { call, result -> photo.handle(call, result) }

        // Share: the phone's own share sheet (Honor/Huawei panel included).
        val share = ShareTools(this)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "allinone/share")
            .setMethodCallHandler { call, result -> share.handle(call, result) }

        // Mediora Send: the Wi-Fi drops the packets devices find each other
        // with unless it is asked to keep them while the screen is open.
        var multicastLock: android.net.wifi.WifiManager.MulticastLock? = null
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "allinone/multicast")
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "hold" -> {
                            if (multicastLock == null) {
                                val wifi = applicationContext.getSystemService(android.content.Context.WIFI_SERVICE) as android.net.wifi.WifiManager
                                multicastLock = wifi.createMulticastLock("mediora-send").apply {
                                    setReferenceCounted(false)
                                    acquire()
                                }
                            }
                            result.success(true)
                        }
                        "release" -> {
                            multicastLock?.let { if (it.isHeld) it.release() }
                            multicastLock = null
                            result.success(true)
                        }
                        else -> result.notImplemented()
                    }
                } catch (e: Exception) {
                    result.success(false)
                }
            }

        // YouTube Music: keep the song going when the app is left or the screen locks.
        val ytChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "allinone/ytbg")
        KeepAliveService.onAction = { a -> main.post { ytChannel.invokeMethod(a, null) } }
        ytChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "update" -> {
                    try {
                        KeepAliveService.update(this, call.argument<String>("title") ?: "",
                            call.argument<String>("artist") ?: "", call.argument<Boolean>("playing") ?: true)
                        result.success(true)
                    } catch (e: Exception) { result.success(false) }
                }
                "stop" -> { KeepAliveService.stop(this); result.success(true) }
                else -> result.notImplemented()
            }
        }

        // Office to PDF: drawn by Android itself so Arabic joins correctly.
        val officePdf = OfficePdf(this)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "allinone/office-pdf")
            .setMethodCallHandler { call, result -> officePdf.handle(call, result) }

        // Self-updater: verifies package name, versionCode, and signing key before install.
        val appUpdater = AppUpdater(this)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "allinone/updater")
            .setMethodCallHandler { call, result -> appUpdater.handle(call, result) }

        // Files: copying a file with plain streams (a USB drive answers these).
        val fileCopier = FileCopier()
        val drive = DriveAccess(this)
        driveAccess = drive
        fileCopier.outputFor = { drive.openOutput(it) }
        fileCopier.inputFor = { drive.openInput(it) }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "allinone/drive-access")
            .setMethodCallHandler { call, result -> drive.handle(call, result) }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "allinone/file-copy")
            .setMethodCallHandler { call, result -> fileCopier.handle(call, result) }

        pipChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "allinone/pip").also {
            it.setMethodCallHandler { call, result ->
                fun aspect() {
                    val w = (call.argument<Int>("w") ?: 16).coerceAtLeast(1)
                    val h = (call.argument<Int>("h") ?: 9).coerceAtLeast(1)
                    // Android refuses shapes thinner than 1:2.39 either way.
                    val r = (w.toDouble() / h).coerceIn(1 / 2.39, 2.39)
                    pipAspect = android.util.Rational((r * 1000).toInt(), 1000)
                }
                when (call.method) {
                    "supported" -> result.success(Build.VERSION.SDK_INT >= 26 &&
                        packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE))
                    "enter" -> { aspect(); result.success(enterPip()) }
                    "auto" -> {
                        pipAuto = call.argument<Boolean>("on") == true
                        if (pipAuto) aspect()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        }

        // Files: rar / 7z extraction.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "allinone/archive")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "extract" -> background(result) {
                        extractArchive(call.argument<String>("path")!!, call.argument<String>("out")!!,
                            call.argument<String>("password"), call.argument<Number>("maxBytes")?.toLong())
                    }
                    "list" -> background(result) {
                        listArchive(call.argument<String>("path")!!, call.argument<String>("password"))
                    }
                    "extractOne" -> background(result) {
                        extractArchive(call.argument<String>("path")!!, call.argument<String>("out")!!,
                            call.argument<String>("password"), call.argument<Number>("maxBytes")?.toLong(),
                            call.argument<String>("entry"))
                    }
                    else -> result.notImplemented()
                }
            }

        // Music: trim AAC/M4A without re-encoding, and set ringtones.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "allinone/audio")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "trim" -> background(result) {
                        trimAudio(call.argument<String>("path")!!, call.argument<String>("out")!!,
                            call.argument<Number>("startMs")!!.toLong(), call.argument<Number>("endMs")!!.toLong())
                        true
                    }
                    // The song's loudness every 50 ms, for the waveform and visualiser.
                    "waveform" -> background(result) { AudioWave.envelope(call.argument<String>("path")!!) }
                    "canWriteSettings" -> result.success(
                        Build.VERSION.SDK_INT < 23 || Settings.System.canWrite(this))
                    "openWriteSettings" -> {
                        val i = Intent(Settings.ACTION_MANAGE_WRITE_SETTINGS, Uri.parse("package:" + packageName))
                        i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        startActivity(i)
                        result.success(true)
                    }
                    "getVolume" -> {
                        val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
                        val max = am.getStreamMaxVolume(AudioManager.STREAM_MUSIC).coerceAtLeast(1)
                        result.success(am.getStreamVolume(AudioManager.STREAM_MUSIC).toDouble() / max)
                    }
                    "setVolume" -> {
                        val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
                        val max = am.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
                        val v = (call.argument<Number>("value")?.toDouble() ?: 0.5).coerceIn(0.0, 1.0)
                        try {
                            am.setStreamVolume(AudioManager.STREAM_MUSIC, Math.round(v * max).toInt(), 0)
                        } catch (e: SecurityException) { }
                        result.success(true)
                    }
                    "keepAwake" -> {
                        keepAwake(call.argument<Boolean>("on") == true)
                        result.success(true)
                    }
                    // Video player: screen brightness for the left-side swipe.
                    // Window brightness only, so the phone's own setting is
                    // never changed; resetBrightness gives the screen back.
                    "getBrightness" -> {
                        val v = try {
                            Settings.System.getInt(contentResolver,
                                Settings.System.SCREEN_BRIGHTNESS) / 255.0
                        } catch (e: Exception) { 0.5 }
                        result.success(v)
                    }
                    "setBrightness" -> {
                        val v = (call.argument<Number>("value")?.toDouble() ?: 0.5)
                            .coerceIn(0.02, 1.0)
                        try {
                            val a = window.attributes
                            a.screenBrightness = v.toFloat()
                            window.attributes = a
                        } catch (e: Exception) { }
                        result.success(true)
                    }
                    "resetBrightness" -> {
                        try {
                            val a = window.attributes
                            a.screenBrightness =
                                android.view.WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
                            window.attributes = a
                        } catch (e: Exception) { }
                        result.success(true)
                    }
                    "brand" -> result.success(Build.MANUFACTURER.lowercase())
                    "ignoringBattery" -> {
                        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
                        result.success(pm.isIgnoringBatteryOptimizations(packageName))
                    }
                    "openAppLaunch" -> result.success(openAppLaunch())
                    "notificationsOn" -> result.success(notificationsOn())
                    "musicDiag" -> result.success(musicDiag())
                    "testNotification" -> result.success(testNotification())
                    "openNotificationSettings" -> {
                        try { openNotificationSettings() } catch (e: Exception) { }
                        result.success(true)
                    }
                    "setRingtone" -> background(result) {
                        setRingtone(call.argument<String>("path")!!, call.argument<String>("type") ?: "ringtone")
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /// Shows the system fingerprint / face / PIN prompt. Answers "ok",
    /// "cancel", "none" (no lock set up on the phone) or "error:<message>".
    private fun authenticate(title: String, result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < 28) {
            result.success("unsupported")
            return
        }
        var answered = false
        fun reply(v: String) {
            if (answered) return
            answered = true
            result.success(v)
        }
        try {
            val b = BiometricPrompt.Builder(this).setTitle(title)
            if (Build.VERSION.SDK_INT >= 30) {
                b.setAllowedAuthenticators(
                    BiometricManager.Authenticators.BIOMETRIC_WEAK or
                        BiometricManager.Authenticators.DEVICE_CREDENTIAL)
            } else if (Build.VERSION.SDK_INT >= 29) {
                @Suppress("DEPRECATION")
                b.setDeviceCredentialAllowed(true)
            } else {
                b.setNegativeButton("Cancel", mainExecutor) { _, _ -> reply("cancel") }
            }
            b.build().authenticate(CancellationSignal(), mainExecutor,
                object : BiometricPrompt.AuthenticationCallback() {
                    override fun onAuthenticationSucceeded(r: BiometricPrompt.AuthenticationResult?) {
                        reply("ok")
                    }
                    override fun onAuthenticationError(code: Int, msg: CharSequence?) {
                        when (code) {
                            BiometricPrompt.BIOMETRIC_ERROR_USER_CANCELED,
                            BiometricPrompt.BIOMETRIC_ERROR_CANCELED -> reply("cancel")
                            BiometricPrompt.BIOMETRIC_ERROR_NO_BIOMETRICS,
                            BiometricPrompt.BIOMETRIC_ERROR_HW_NOT_PRESENT,
                            BiometricPrompt.BIOMETRIC_ERROR_HW_UNAVAILABLE,
                            14 /* no device credential */ -> reply("none")
                            else -> reply("error:" + (msg ?: code.toString()))
                        }
                    }
                })
        } catch (e: Throwable) {
            reply("error:" + (e.message ?: e.toString()))
        }
    }

    /// Extracts a rar / 7z archive with 7-Zip. Returns "ok", "password",
    /// "wrongpassword" or an error message.
    /// The entries of a rar / 7z archive, so one can be picked without
    /// unpacking the whole thing.
    private fun listArchive(path: String, password: String?): List<Map<String, Any?>> {
        val raf = RandomAccessFile(path, "r")
        var archive: IInArchive? = null
        try {
            val input = RandomAccessFileInStream(raf)
            archive = try {
                if (password != null) SevenZip.openInArchive(null, input, password)
                else SevenZip.openInArchive(null, input)
            } catch (e: Throwable) {
                throw IllegalStateException(if (password == null) "password" else "wrongpassword")
            }
            val a = archive!!
            val out = ArrayList<Map<String, Any?>>()
            for (i in 0 until a.numberOfItems) {
                val name = (a.getProperty(i, PropID.PATH) as? String)?.replace('\\', '/') ?: continue
                val folder = a.getProperty(i, PropID.IS_FOLDER) == true
                val size = (a.getProperty(i, PropID.SIZE) as? Number)?.toLong() ?: 0L
                out.add(mapOf("name" to name, "size" to size, "folder" to folder))
            }
            return out
        } finally {
            try { archive?.close() } catch (e: Throwable) { }
            try { raf.close() } catch (e: Throwable) { }
        }
    }

    private fun extractArchive(path: String, outDir: String, password: String?, maxBytes: Long?, only: String? = null): String {
        val out = File(outDir)
        out.mkdirs()
        val root = out.canonicalPath + File.separator
        val raf = RandomAccessFile(path, "r")
        var archive: IInArchive? = null
        try {
            val input = RandomAccessFileInStream(raf)
            archive = try {
                if (password != null) SevenZip.openInArchive(null, input, password)
                else SevenZip.openInArchive(null, input)
            } catch (e: Throwable) {
                // RAR5 / 7z with hidden file names can't even be listed without it.
                return if (password == null) "password" else "wrongpassword"
            }
            val a = archive!!
            val count = a.numberOfItems
            if (password == null) {
                for (i in 0 until count) {
                    if (a.getProperty(i, PropID.ENCRYPTED) == true) return "password"
                }
            }
            if (maxBytes != null && count > 100_000) return "Archive has too many entries"
            val cb = Extract(a, out, root, password, maxBytes)
            val which = if (only == null) {
                IntArray(count) { it }
            } else {
                var found = -1
                for (i in 0 until count) {
                    val name = (a.getProperty(i, PropID.PATH) as? String)?.replace('\\', '/')
                    if (name == only) { found = i; break }
                }
                if (found < 0) return "No such file in the archive"
                intArrayOf(found)
            }
            try {
                a.extract(which, false, cb)
            } finally {
                cb.close()
            }
            if (cb.badPassword) return if (password == null) "password" else "wrongpassword"
            if (cb.errors > 0) return "Some files are damaged (" + cb.errors + ")"
            return "ok"
        } finally {
            try { archive?.close() } catch (e: Throwable) { }
            try { raf.close() } catch (e: Throwable) { }
        }
    }

    private class Extract(
        val a: IInArchive, val out: File, val root: String, val password: String?, val maxBytes: Long?
    ) : IArchiveExtractCallback, ICryptoGetTextPassword {
        var stream: OutputStream? = null
        var current = -1
        var errors = 0
        var badPassword = false
        var bytesWritten = 0L

        fun close() {
            try { stream?.close() } catch (e: Throwable) { }
            stream = null
        }

        override fun getStream(index: Int, mode: ExtractAskMode): ISequentialOutStream? {
            close()
            current = index
            if (mode != ExtractAskMode.EXTRACT) return null
            val name = (a.getProperty(index, PropID.PATH) as? String ?: return null).replace('\\', '/')
            val target = File(out, name)
            if (!(target.canonicalPath + File.separator).startsWith(root)) return null
            if (a.getProperty(index, PropID.IS_FOLDER) == true) {
                target.mkdirs()
                return null
            }
            target.parentFile?.mkdirs()
            val os = BufferedOutputStream(FileOutputStream(target), 256 * 1024)
            stream = os
            return ISequentialOutStream { data ->
                bytesWritten += data.size
                if (maxBytes != null && bytesWritten > maxBytes) {
                    throw java.io.IOException("Archive exceeds extraction size limit")
                }
                os.write(data)
                data.size
            }
        }

        override fun prepareOperation(mode: ExtractAskMode) {}

        override fun setOperationResult(result: ExtractOperationResult) {
            close()
            if (result != ExtractOperationResult.OK) {
                val enc = current >= 0 && a.getProperty(current, PropID.ENCRYPTED) == true
                if (result.toString().contains("PASSWORD") || enc) badPassword = true else errors++
            }
        }

        override fun setTotal(total: Long) {}
        override fun setCompleted(complete: Long) {}
        override fun cryptoGetTextPassword(): String = password ?: ""
    }

    /// Copies the samples between [startMs] and [endMs] into a new M4A file.
    private fun trimAudio(path: String, out: String, startMs: Long, endMs: Long) {
        val ex = MediaExtractor()
        var mux: MediaMuxer? = null
        try {
            ex.setDataSource(path)
            var track = -1
            for (i in 0 until ex.trackCount) {
                val mime = ex.getTrackFormat(i).getString(MediaFormat.KEY_MIME) ?: ""
                if (mime.startsWith("audio/")) { track = i; break }
            }
            if (track < 0) throw IllegalStateException("No audio in this file")
            val format = ex.getTrackFormat(track)
            ex.selectTrack(track)
            File(out).parentFile?.mkdirs()
            val m = MediaMuxer(out, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
            mux = m
            val dst = m.addTrack(format)
            m.start()
            val startUs = startMs * 1000
            val endUs = endMs * 1000
            ex.seekTo(startUs, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
            val max = if (format.containsKey(MediaFormat.KEY_MAX_INPUT_SIZE))
                format.getInteger(MediaFormat.KEY_MAX_INPUT_SIZE) else 256 * 1024
            val buf = ByteBuffer.allocate(Math.max(max, 64 * 1024))
            val info = MediaCodec.BufferInfo()
            var first = -1L
            while (true) {
                info.size = ex.readSampleData(buf, 0)
                if (info.size < 0) break
                val t = ex.sampleTime
                if (t > endUs) break
                if (t >= startUs || first < 0) {
                    if (first < 0) first = t
                    info.offset = 0
                    info.presentationTimeUs = t - first
                    info.flags = if ((ex.sampleFlags and MediaExtractor.SAMPLE_FLAG_SYNC) != 0)
                        MediaCodec.BUFFER_FLAG_KEY_FRAME else 0
                    m.writeSampleData(dst, buf, info)
                }
                ex.advance()
            }
            m.stop()
        } catch (e: Throwable) {
            try { mux?.release() } catch (x: Throwable) { }
            mux = null
            File(out).delete()
            throw e
        } finally {
            try { mux?.release() } catch (x: Throwable) { }
            ex.release()
        }
    }

    /// Makes [path] the phone's ringtone, notification sound or alarm.
    private fun setRingtone(path: String, type: String): String {
        if (Build.VERSION.SDK_INT >= 23 && !Settings.System.canWrite(this)) return "permission"
        val latch = CountDownLatch(1)
        var uri: Uri? = null
        MediaScannerConnection.scanFile(this, arrayOf(path), null) { _, u -> uri = u; latch.countDown() }
        latch.await(15, TimeUnit.SECONDS)
        if (uri == null) {
            // Not indexed yet: look it up by path.
            contentResolver.query(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI,
                arrayOf(MediaStore.Audio.Media._ID), MediaStore.Audio.Media.DATA + "=?",
                arrayOf(path), null)?.use {
                if (it.moveToFirst()) uri = Uri.withAppendedPath(
                    MediaStore.Audio.Media.EXTERNAL_CONTENT_URI, it.getLong(0).toString())
            }
        }
        val u = uri ?: return "notfound"
        val kind = when (type) {
            "notification" -> RingtoneManager.TYPE_NOTIFICATION
            "alarm" -> RingtoneManager.TYPE_ALARM
            else -> RingtoneManager.TYPE_RINGTONE
        }
        try {
            val v = ContentValues()
            when (kind) {
                RingtoneManager.TYPE_NOTIFICATION -> v.put(MediaStore.Audio.Media.IS_NOTIFICATION, true)
                RingtoneManager.TYPE_ALARM -> v.put(MediaStore.Audio.Media.IS_ALARM, true)
                else -> v.put(MediaStore.Audio.Media.IS_RINGTONE, true)
            }
            contentResolver.update(u, v, null, null)
        } catch (e: Throwable) { }
        try {
            RingtoneManager.setActualDefaultRingtoneUri(this, kind, u)
        } catch (e: SecurityException) {
            return "permission"
        }
        return "ok"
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

    private fun folderIcon(role: String): ByteArray? {
        val candidates = when (role) {
            "whatsapp" -> listOf("com.whatsapp")
            "whatsapp-business" -> listOf("com.whatsapp.w4b")
            "telegram" -> listOf("org.telegram.messenger", "org.telegram.messenger.web")
            "instagram" -> listOf("com.instagram.android")
            "tiktok" -> listOf("com.zhiliaoapp.musically", "com.ss.android.ugc.trill")
            "snapchat" -> listOf("com.snapchat.android")
            "snaptube" -> listOf("com.snaptube.premium")
            "camera" -> listOf("com.sec.android.app.camera", "com.google.android.GoogleCamera", "com.android.camera2", "com.android.camera")
            "downloads" -> listOf("com.android.providers.downloads.ui", "com.google.android.documentsui", "com.android.documentsui")
            "movies", "video" -> listOf("com.samsung.android.video", "com.miui.video", "org.videolan.vlc", "com.mxtech.videoplayer.ad", "com.mxtech.videoplayer.pro", "com.google.android.apps.photos")
            "music" -> listOf("com.sec.android.app.music", "com.miui.player", "com.google.android.apps.youtube.music")
            "photos" -> listOf("com.google.android.apps.photos", "com.sec.android.gallery3d", "com.miui.gallery")
            else -> emptyList()
        }
        val intent = when (role) {
            "camera" -> Intent(MediaStore.INTENT_ACTION_STILL_IMAGE_CAMERA)
            "downloads" -> Intent("android.intent.action.VIEW_DOWNLOADS")
            "music" -> Intent(Intent.ACTION_VIEW).setDataAndType(Uri.parse("content://video-folder/icon.mp3"), "audio/mpeg")
            "photos" -> Intent(Intent.ACTION_VIEW).setDataAndType(Uri.parse("content://video-folder/icon.jpg"), "image/jpeg")
            else -> null
        }
        val pm = packageManager
        val resolved = intent?.let { pm.resolveActivity(it, PackageManager.MATCH_DEFAULT_ONLY)?.activityInfo?.packageName }
        for (candidate in (listOfNotNull(resolved) + candidates).distinct()) {
            if (candidate == "android" || candidate == packageName) continue
            try {
                val info = pm.getApplicationInfo(candidate, 0)
                if (info.icon == 0 || info.icon == android.R.drawable.sym_def_app_icon) continue
                val icon = info.loadIcon(pm)
                if (icon.constantState != null && icon.constantState == pm.defaultActivityIcon.constantState) continue
                val bytes = drawablePng(icon)
                if (bytes.contentEquals(drawablePng(pm.defaultActivityIcon))) continue
                return bytes
            } catch (_: Exception) { }
        }
        return null
    }

    private fun iconPng(pkg: String): ByteArray = drawablePng(packageManager.getApplicationIcon(pkg))

    private fun drawablePng(d: android.graphics.drawable.Drawable): ByteArray {
        val size = 144
        val bmp = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        d.setBounds(0, 0, size, size)
        d.draw(Canvas(bmp))
        val bos = ByteArrayOutputStream()
        bmp.compress(Bitmap.CompressFormat.PNG, 100, bos)
        bmp.recycle()
        return bos.toByteArray()
    }
}
'''
kt = kt.replace('__OPEN_WITH_MIMES__', ',\n'.join(
    f'        "{mime}" to ("{family}" to "{extension}")'
    for family, values in open_types.items() for mime, extension in values.items()
))
for f in glob.glob('android/app/src/main/**/MainActivity.kt', recursive=True):
    open(f, 'w', encoding='utf-8').write(kt)
    print('patched', f)
    # The video editor's engine sits next to MainActivity.
    here = os.path.dirname(os.path.abspath(__file__))
    src = open(os.path.join(here, 'video_editor.kt'), encoding='utf-8').read()
    open(os.path.join(os.path.dirname(f), 'VideoEditor.kt'), 'w', encoding='utf-8').write(src)
    print('added VideoEditor.kt')
    src = open(os.path.join(here, 'photo_tools.kt'), encoding='utf-8').read()
    open(os.path.join(os.path.dirname(f), 'PhotoTools.kt'), 'w', encoding='utf-8').write(src)
    print('added PhotoTools.kt')
    src = open(os.path.join(here, 'share_tools.kt'), encoding='utf-8').read()
    open(os.path.join(os.path.dirname(f), 'ShareTools.kt'), 'w', encoding='utf-8').write(src)
    print('added ShareTools.kt')
    src = open(os.path.join(here, 'recent_widget.kt'), encoding='utf-8').read()
    open(os.path.join(os.path.dirname(f), 'RecentWidgetProvider.kt'), 'w', encoding='utf-8').write(src)
    print('added RecentWidgetProvider.kt')
    src = open(os.path.join(here, 'keep_alive.kt'), encoding='utf-8').read()
    open(os.path.join(os.path.dirname(f), 'KeepAliveService.kt'), 'w', encoding='utf-8').write(src)
    print('added KeepAliveService.kt')
    src = open(os.path.join(here, 'office_pdf.kt'), encoding='utf-8').read()
    open(os.path.join(os.path.dirname(f), 'OfficePdf.kt'), 'w', encoding='utf-8').write(src)
    print('added OfficePdf.kt')
    src = open(os.path.join(here, 'app_updater.kt'), encoding='utf-8').read()
    open(os.path.join(os.path.dirname(f), 'AppUpdater.kt'), 'w', encoding='utf-8').write(src)
    print('added AppUpdater.kt')
    src = open(os.path.join(here, 'file_copy.kt'), encoding='utf-8').read()
    open(os.path.join(os.path.dirname(f), 'FileCopier.kt'), 'w', encoding='utf-8').write(src)
    print('added FileCopier.kt')
    src = open(os.path.join(here, 'drive_access.kt'), encoding='utf-8').read()
    open(os.path.join(os.path.dirname(f), 'DriveAccess.kt'), 'w', encoding='utf-8').write(src)
    print('added DriveAccess.kt')
    src = open(os.path.join(here, 'audio_wave.kt'), encoding='utf-8').read()
    open(os.path.join(os.path.dirname(f), 'AudioWave.kt'), 'w', encoding='utf-8').write(src)
    print('added AudioWave.kt')

# 2a) Media3 Transformer for the video editor (from Google's Maven).
_app = 'android/app/build.gradle.kts'
if os.path.exists(_app):
    _g = open(_app, encoding='utf-8').read()
    if 'media3-transformer' not in _g:
        _g += ('\ndependencies {\n'
               '    implementation("androidx.core:core:1.13.1")\n'
               '    implementation("androidx.media3:media3-transformer:1.8.0")\n'
               '    implementation("androidx.media3:media3-effect:1.8.0")\n'
               '    implementation("androidx.media3:media3-common:1.8.0")\n'
               '    implementation("de.sciss:jump3r:1.0.5")\n'
               '}\n')
        open(_app, 'w', encoding='utf-8').write(_g)
        print('patched', _app, '(media3)')

# 2b) 7-Zip (rar / 7z extraction) from JitPack.
for f, repo, dep in [
    ('android/build.gradle.kts',
     '\nallprojects {\n    repositories {\n        maven { url = uri("https://jitpack.io") }\n    }\n}\n', None),
    ('android/app/build.gradle.kts', None,
     '\ndependencies {\n    implementation("com.github.omicronapps:7-Zip-JBinding-4Android:Release-16.02-2.02")\n}\n'),
]:
    try:
        s = open(f, encoding='utf-8').read()
    except FileNotFoundError:
        continue
    if 'jitpack' in s or '7-Zip-JBinding' in s:
        continue
    open(f, 'a', encoding='utf-8').write(repo or dep)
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
