package com.islamws.all_in_one

import android.app.Activity
import android.app.WallpaperManager
import android.content.ClipData
import android.content.Intent
import android.database.ContentObserver
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.ImageDecoder
import android.graphics.Matrix
import android.graphics.drawable.Drawable
import android.media.ExifInterface
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

/// Photo viewer tools: set as wallpaper, rotate the file, and open it in
/// another app's editor (Snapseed, Lightroom...). Channel "allinone/photo".
class PhotoTools(private val activity: Activity, private val channel: MethodChannel) {
    private var mediaObserver: ContentObserver? = null
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    // Well-known photo editors, listed when installed even if they don't
    // announce the "edit" action.
    private val knownEditors = listOf(
        "com.niksoftware.snapseed", "com.adobe.lrmobile", "com.adobe.psmobile",
        "com.picsart.studio", "com.canva.editor", "com.vsco.cam",
        "com.cyberlink.photodirector", "com.lemon.lvoverseas", "com.lightricks.facetune.free",
        "com.lightricks.facetune", "com.pixlr.express", "com.mt.mtxx.mtxx",
        "com.commsource.beautyplus", "com.bigwinepot.nwdn.international",
        "photo.editor.polish", "com.google.android.apps.photos", "com.hihonor.photos",
        "com.huawei.photos", "com.android.gallery3d", "com.miui.gallery",
        "com.sec.android.gallery3d", "com.coloros.gallery3d", "com.vivo.gallery",
        "com.xiaomi.photoeditor", "com.instagram.android", "com.snapchat.android",
        "com.photoroom.app", "com.lyrebirdstudio.collage", "com.btckorea.bubble.chat")

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "wallpaper" -> background(result) {
                setWallpaper(call.argument<String>("path")!!, call.argument<String>("which") ?: "both")
            }
            "systemWallpaper" -> background(result) {
                val uri = contentUri(call.argument<String>("path")!!)
                    ?: return@background "Couldn't open this photo"
                main.post {
                    try {
                        val i = try {
                            WallpaperManager.getInstance(activity).getCropAndSetWallpaperIntent(uri)
                        } catch (e: Exception) {
                            Intent.createChooser(
                                Intent(Intent.ACTION_ATTACH_DATA)
                                    .setDataAndType(uri, "image/*")
                                    .putExtra("mimeType", "image/*")
                                    .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION),
                                "Set as")
                        }
                        i.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        activity.startActivity(i)
                    } catch (e: Exception) { }
                }
                "ok"
            }
            "jpeg" -> background(result) {
                jpeg(call.argument<String>("in")!!, call.argument<String>("out")!!,
                    call.argument<Int>("quality") ?: 92)
            }
            "compressPhoto" -> background(result) {
                compressPhoto(
                    call.argument<String>("in")!!,
                    call.argument<String>("out")!!,
                    call.argument<Int>("quality") ?: 80,
                    call.argument<Int>("maxSide") ?: 0)
            }
            "display" -> background(result) {
                display(call.argument<String>("in")!!, call.argument<String>("out")!!,
                    call.argument<Int>("max") ?: 0)
            }
            "rotate" -> background(result) {
                rotate(call.argument<String>("path")!!, call.argument<Int>("degrees") ?: 90)
            }
            "mediaPhotos" -> background(result) { mediaPhotos() }
            "watchMedia" -> {
                watchMedia()
                result.success(true)
            }
            "editors" -> background(result) { editors() }
            "ownApk" -> result.success(activity.applicationInfo.sourceDir)
            "volumes" -> result.success(volumes())
            "edit" -> background(result) {
                edit(call.argument<String>("path")!!, call.argument<String>("package"))
            }
            else -> result.notImplemented()
        }
    }

    private fun background(result: MethodChannel.Result, job: () -> Any?) {
        worker.execute {
            try {
                val v = job()
                main.post { result.success(v) }
            } catch (e: Throwable) {
                main.post { result.success(e.message ?: e.toString()) }
            }
        }
    }

    /// A content:// address other apps can open (asks the media scanner).
    /// Writes a JPEG copy of a PNG (the photo editor renders PNG) and removes
    /// the temporary PNG.
    /// Turns any photo the phone itself can read (HEIF/HEIC included, from
    /// Android 9) into a JPEG the app can draw. Says "no-decoder" when this
    /// phone has no HEIF support at all.
    private fun display(input: String, output: String, max: Int): String {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        try {
            BitmapFactory.decodeFile(input, bounds)
        } catch (e: Exception) {
        }
        val opts = BitmapFactory.Options()
        if (max > 0 && bounds.outWidth > 0 && bounds.outHeight > 0) {
            var sample = 1
            while (bounds.outWidth / (sample * 2) >= max &&
                bounds.outHeight / (sample * 2) >= max) sample *= 2
            opts.inSampleSize = sample
        }
        val bmp = try {
            BitmapFactory.decodeFile(input, opts)
        } catch (e: Exception) {
            null
        } ?: return "no-decoder"
        return try {
            File(output).parentFile?.mkdirs()
            FileOutputStream(output).use { bmp.compress(Bitmap.CompressFormat.JPEG, 92, it) }
            "ok"
        } catch (e: Exception) {
            e.message ?: "Couldn't read the picture"
        } finally {
            bmp.recycle()
        }
    }

    private fun jpeg(input: String, output: String, quality: Int): String {
        val bmp = try {
            BitmapFactory.decodeFile(input)
        } catch (e: Exception) {
            null
        } ?: return "Couldn't read the edited picture"
        try {
            FileOutputStream(output).use { bmp.compress(Bitmap.CompressFormat.JPEG, quality, it) }
        } catch (e: Exception) {
            return e.message ?: "Couldn't save the edited picture"
        } finally {
            bmp.recycle()
            try { File(input).delete() } catch (e: Exception) { }
        }
        return "ok"
    }

    /// Writes a smaller copy of a photo: its long side down to at most
    /// [maxSide] pixels (0 keeps the size), turned the right way up from the
    /// camera's EXIF rotation, encoded as JPEG at [quality]. The original file
    /// is never touched. Returns "ok" or why it failed.
    private fun compressPhoto(input: String, output: String, quality: Int, maxSide: Int): String {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(input, bounds)
        val w = bounds.outWidth
        val h = bounds.outHeight
        if (w <= 0 || h <= 0) return "Couldn't read the picture"
        val long = if (w > h) w else h
        val opts = BitmapFactory.Options()
        if (maxSide > 0 && long > maxSide) {
            // Decode a step smaller first, so a 50 megapixel photo never lands
            // in memory whole.
            var sample = 1
            while (long / (sample * 2) >= maxSide) sample *= 2
            opts.inSampleSize = sample
        }
        var bmp = try {
            BitmapFactory.decodeFile(input, opts)
        } catch (e: Exception) {
            null
        } ?: return "Couldn't read the picture"
        try {
            val rotation = try {
                val exif = ExifInterface(input)
                when (exif.getAttributeInt(ExifInterface.TAG_ORIENTATION,
                        ExifInterface.ORIENTATION_NORMAL)) {
                    ExifInterface.ORIENTATION_ROTATE_90 -> 90
                    ExifInterface.ORIENTATION_ROTATE_180 -> 180
                    ExifInterface.ORIENTATION_ROTATE_270 -> 270
                    else -> 0
                }
            } catch (e: Exception) {
                0
            }
            if (rotation != 0) {
                val m = Matrix()
                m.postRotate(rotation.toFloat())
                val turned = Bitmap.createBitmap(bmp, 0, 0, bmp.width, bmp.height, m, true)
                if (turned != bmp) {
                    bmp.recycle()
                    bmp = turned
                }
            }
            val longNow = if (bmp.width > bmp.height) bmp.width else bmp.height
            if (maxSide > 0 && longNow > maxSide) {
                val scale = maxSide.toFloat() / longNow
                val scaled = Bitmap.createScaledBitmap(bmp,
                    Math.round(bmp.width * scale).coerceAtLeast(1),
                    Math.round(bmp.height * scale).coerceAtLeast(1), true)
                if (scaled != bmp) {
                    bmp.recycle()
                    bmp = scaled
                }
            }
            File(output).parentFile?.mkdirs()
            FileOutputStream(output).use { bmp.compress(Bitmap.CompressFormat.JPEG, quality, it) }
            return "ok"
        } catch (e: Throwable) {
            return e.message ?: "Couldn't compress the picture"
        } finally {
            bmp.recycle()
        }
    }

    private fun contentUri(path: String): Uri? {
        var found: Uri? = null
        val done = CountDownLatch(1)
        MediaScannerConnection.scanFile(activity, arrayOf(path), null) { _, uri ->
            found = uri
            done.countDown()
        }
        done.await(8, TimeUnit.SECONDS)
        if (found != null) return found
        try {
            activity.contentResolver.query(
                MediaStore.Images.Media.EXTERNAL_CONTENT_URI,
                arrayOf(MediaStore.Images.Media._ID),
                MediaStore.Images.Media.DATA + "=?", arrayOf(path), null
            )?.use { c ->
                if (c.moveToFirst()) {
                    return Uri.withAppendedPath(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, c.getLong(0).toString())
                }
            }
        } catch (e: Exception) { }
        return null
    }

    /// Folders of memory cards / USB drives (not the phone's own storage).
    private fun volumes(): List<String> {
        val out = ArrayList<String>()
        if (Build.VERSION.SDK_INT >= 24) try {
            val sm = activity.getSystemService(android.content.Context.STORAGE_SERVICE) as android.os.storage.StorageManager
            for (v in sm.storageVolumes) {
                if (v.isPrimary) continue
                val dir: String? = if (Build.VERSION.SDK_INT >= 30) {
                    v.directory?.absolutePath
                } else {
                    try { v.javaClass.getMethod("getPath").invoke(v) as String? } catch (e: Exception) { null }
                }
                if (dir != null && v.state == android.os.Environment.MEDIA_MOUNTED) out.add(dir)
            }
        } catch (e: Exception) { }
        try {
            for (f in activity.getExternalFilesDirs(null)) {
                val p = f?.absolutePath ?: continue
                val i = p.indexOf("/Android/data/")
                if (i > 0 && !p.startsWith("/storage/emulated/")) out.add(p.substring(0, i))
            }
        } catch (e: Exception) { }
        return out.distinct()
    }

    // ---------------------------------------------------------------- wallpaper

    /// Reads the photo upright and small enough for the wallpaper.
    private fun decode(path: String, maxPixels: Long): Bitmap {
        if (Build.VERSION.SDK_INT >= 28) {
            val src = ImageDecoder.createSource(File(path))
            return ImageDecoder.decodeBitmap(src) { d, info, _ ->
                d.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
                val w = info.size.width.toLong()
                val h = info.size.height.toLong()
                if (w * h > maxPixels) {
                    val s = Math.sqrt(maxPixels.toDouble() / (w * h))
                    d.setTargetSize(Math.max(1, (w * s).toInt()), Math.max(1, (h * s).toInt()))
                }
            }
        }
        val o = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, o)
        var sample = 1
        while (o.outWidth.toLong() * o.outHeight / (sample.toLong() * sample) > maxPixels) sample *= 2
        val bmp = BitmapFactory.decodeFile(path, BitmapFactory.Options().apply { inSampleSize = sample })
            ?: throw IllegalStateException("Couldn't read this photo")
        val deg = try {
            when (ExifInterface(path).getAttributeInt(ExifInterface.TAG_ORIENTATION, 1)) {
                6 -> 90; 3 -> 180; 8 -> 270; else -> 0
            }
        } catch (e: Exception) { 0 }
        if (deg == 0) return bmp
        val m = Matrix().apply { postRotate(deg.toFloat()) }
        return Bitmap.createBitmap(bmp, 0, 0, bmp.width, bmp.height, m, true)
    }

    private fun setWallpaper(path: String, which: String): String {
        val wm = WallpaperManager.getInstance(activity)
        val bmp = decode(path, 12_000_000L)
        try {
            if (Build.VERSION.SDK_INT >= 24) {
                val flags = when (which) {
                    "home" -> WallpaperManager.FLAG_SYSTEM
                    "lock" -> WallpaperManager.FLAG_LOCK
                    else -> WallpaperManager.FLAG_SYSTEM or WallpaperManager.FLAG_LOCK
                }
                wm.setBitmap(bmp, null, true, flags)
            } else {
                wm.setBitmap(bmp)
            }
        } finally {
            bmp.recycle()
        }
        return "ok"
    }

    // ---------------------------------------------------------------- rotate

    /// Turns the photo by [degrees] (90 = right, -90 = left). JPEGs only get
    /// their "orientation" tag changed, so the picture itself isn't re-saved.
    private fun rotate(path: String, degrees: Int): String {
        val lower = path.lowercase()
        val steps = (((degrees / 90) % 4) + 4) % 4
        if (steps == 0) return "ok"
        if (lower.endsWith(".jpg") || lower.endsWith(".jpeg")) {
            val exif = ExifInterface(path)
            val now = exif.getAttributeInt(ExifInterface.TAG_ORIENTATION, 1)
            val plain = listOf(1, 6, 3, 8)
            val flipped = listOf(2, 7, 4, 5)
            val next = when {
                plain.contains(now) -> plain[(plain.indexOf(now) + steps) % 4]
                flipped.contains(now) -> flipped[(flipped.indexOf(now) + steps) % 4]
                else -> plain[steps]
            }
            exif.setAttribute(ExifInterface.TAG_ORIENTATION, next.toString())
            exif.saveAttributes()
        } else {
            val format = when {
                lower.endsWith(".png") -> Bitmap.CompressFormat.PNG
                lower.endsWith(".webp") -> if (Build.VERSION.SDK_INT >= 30)
                    Bitmap.CompressFormat.WEBP_LOSSLESS else @Suppress("DEPRECATION") Bitmap.CompressFormat.WEBP
                else -> return "This kind of photo can't be rotated"
            }
            val bmp = BitmapFactory.decodeFile(path) ?: return "Couldn't read this photo"
            val m = Matrix().apply { postRotate(steps * 90f) }
            val out = Bitmap.createBitmap(bmp, 0, 0, bmp.width, bmp.height, m, true)
            val tmp = File("$path.rotating")
            FileOutputStream(tmp).use { out.compress(format, 100, it) }
            bmp.recycle()
            out.recycle()
            if (!tmp.renameTo(File(path))) {
                tmp.copyTo(File(path), overwrite = true)
                tmp.delete()
            }
        }
        MediaScannerConnection.scanFile(activity, arrayOf(path), null, null)
        return "ok"
    }

    // ---------------------------------------------------------------- editors

    private fun iconPng(d: Drawable): ByteArray {
        val size = 96
        val bmp = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        val c = Canvas(bmp)
        d.setBounds(0, 0, size, size)
        d.draw(c)
        val out = ByteArrayOutputStream()
        bmp.compress(Bitmap.CompressFormat.PNG, 100, out)
        bmp.recycle()
        return out.toByteArray()
    }

    /// Apps on the phone that can edit photos: name, package and icon.
    /// Tells Dart when Android's media store changes, so a photo taken or
    /// deleted on the phone refreshes the library without a walk.
    private fun watchMedia() {
        if (mediaObserver != null) return
        val o = object : ContentObserver(main) {
            override fun onChange(selfChange: Boolean, uri: Uri?) {
                try { channel.invokeMethod("mediaChanged", null) } catch (e: Exception) { }
            }
        }
        try {
            activity.contentResolver.registerContentObserver(
                MediaStore.Images.Media.EXTERNAL_CONTENT_URI, true, o)
            mediaObserver = o
        } catch (e: Exception) { }
    }

    /// Every photo Android's media store already knows about. Reading it costs
    /// a query instead of a walk over the whole card. An empty list means the
    /// store has nothing to say, so the caller keeps its own walk.
    private fun mediaPhotos(): List<Map<String, Any>> {
        val out = ArrayList<Map<String, Any>>()
        val cols = arrayOf(
            MediaStore.Images.Media.DATA,
            MediaStore.Images.Media.SIZE,
            MediaStore.Images.Media.DATE_MODIFIED)
        try {
            activity.contentResolver.query(
                MediaStore.Images.Media.EXTERNAL_CONTENT_URI, cols, null, null, null)?.use { c ->
                while (c.moveToNext()) {
                    val path = c.getString(0) ?: continue
                    if (path.isEmpty()) continue
                    out.add(mapOf(
                        "path" to path,
                        "size" to c.getLong(1),
                        "modified" to c.getLong(2) * 1000L))
                }
            }
        } catch (e: Exception) { }
        return out
    }

    private fun editors(): List<Map<String, Any>> {
        val pm = activity.packageManager
        val own = activity.packageName
        val pkgs = LinkedHashSet<String>()
        val edit = Intent(Intent.ACTION_EDIT).setDataAndType(Uri.parse("content://media/external/images/media/1"), "image/*")
        for (r in pm.queryIntentActivities(edit, 0)) pkgs.add(r.activityInfo.packageName)
        for (p in knownEditors) {
            if (pm.getLaunchIntentForPackage(p) != null) pkgs.add(p)
        }
        pkgs.remove(own)
        val out = ArrayList<Map<String, Any>>()
        for (p in pkgs) {
            try {
                val info = pm.getApplicationInfo(p, 0)
                out.add(mapOf(
                    "package" to p,
                    "name" to pm.getApplicationLabel(info).toString(),
                    "icon" to iconPng(pm.getApplicationIcon(info))))
            } catch (e: Exception) { }
        }
        return out.sortedBy { (it["name"] as String).lowercase() }
    }

    /// Opens the photo in [pkg] (or lets Android ask which app, when null).
    private fun edit(path: String, pkg: String?): String {
        val uri = contentUri(path) ?: return "Couldn't open this photo"
        val pm = activity.packageManager
        val grant = Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
        val editI = Intent(Intent.ACTION_EDIT).setDataAndType(uri, "image/*").addFlags(grant)
        if (pkg == null) {
            main.post {
                try { activity.startActivity(Intent.createChooser(editI, "Edit with")) } catch (e: Exception) { }
            }
            return "ok"
        }
        val tries = listOf(
            Intent(editI).setPackage(pkg),
            Intent(Intent.ACTION_SEND).setType("image/*").putExtra(Intent.EXTRA_STREAM, uri)
                .addFlags(grant).setPackage(pkg).apply { clipData = ClipData.newRawUri("", uri) },
            Intent(Intent.ACTION_VIEW).setDataAndType(uri, "image/*").addFlags(grant).setPackage(pkg))
        val i = tries.firstOrNull { it.resolveActivity(pm) != null }
            ?: return "This app can't open photos"
        main.post {
            try { activity.startActivity(i) } catch (e: Exception) { }
        }
        return "ok"
    }
}
