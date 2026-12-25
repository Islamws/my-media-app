package com.islamws.all_in_one

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.ParcelFileDescriptor
import android.os.storage.StorageManager
import android.provider.DocumentsContract
import android.webkit.MimeTypeMap
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream

/**
 * The direct way onto a USB drive or memory card.
 *
 * Since Android 11 an app that opens /storage/1A2B-3C4D/... goes through a
 * layer (FUSE) that hands every write on to the drive's file system, and on a
 * flash drive that layer can be the slowest part of a copy. Once he allows
 * Mediora into the drive (Android's own folder picker, once per drive),
 * files are opened through Android's storage provider instead, which gives
 * back the drive's file itself, without that layer.
 *
 * Every open here returns null when it cannot be done this way, and the copy
 * then goes the old way: nothing depends on this working.
 */
class DriveAccess(private val activity: Activity) {

    companion object {
        const val REQUEST = 4711

        /** "/storage/1A2B-3C4D/Movies/a.mp4" -> ("1A2B-3C4D", "Movies/a.mp4"); null on the phone. */
        fun split(path: String): Pair<String, String>? {
            if (!path.startsWith("/storage/") || path.startsWith("/storage/emulated/")) return null
            val rest = path.removePrefix("/storage/").trimEnd('/')
            val uuid = rest.substringBefore('/')
            if (uuid.isEmpty() || uuid == "self") return null
            val rel = if (rest.contains('/')) rest.substringAfter('/') else ""
            return uuid to rel
        }
    }

    private var pending: MethodChannel.Result? = null
    private var pendingUuid: String? = null

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        val path = call.argument<String>("path") ?: ""
        when (call.method) {
            "has" -> result.success(split(path)?.let { treeFor(it.first, it.second) } != null)
            "ask" -> ask(path, result)
            else -> result.notImplemented()
        }
    }

    /** The granted folder of the drive that holds [rel], if any. */
    private fun treeFor(uuid: String, rel: String): Uri? {
        return try {
            activity.contentResolver.persistedUriPermissions.firstOrNull { p ->
                if (!p.isWritePermission || !p.isReadPermission) return@firstOrNull false
                val id = try { DocumentsContract.getTreeDocumentId(p.uri) } catch (_: Exception) { return@firstOrNull false }
                if (!id.startsWith("$uuid:")) return@firstOrNull false
                val top = id.substringAfter(':').trim('/')
                top.isEmpty() || rel == top || rel.startsWith("$top/")
            }?.uri
        } catch (_: Exception) {
            null
        }
    }

    private fun ask(path: String, result: MethodChannel.Result) {
        val (uuid, _) = split(path) ?: return result.success(false)
        if (pending != null) return result.success(false)
        val intent: Intent = try {
            val sm = activity.getSystemService(StorageManager::class.java)
            val volume = sm.getStorageVolume(File("/storage/$uuid"))
            if (Build.VERSION.SDK_INT >= 29 && volume != null) {
                volume.createOpenDocumentTreeIntent()
            } else {
                Intent(Intent.ACTION_OPEN_DOCUMENT_TREE)
            }
        } catch (_: Exception) {
            Intent(Intent.ACTION_OPEN_DOCUMENT_TREE)
        }
        intent.addFlags(
            Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION
        )
        pending = result
        pendingUuid = uuid
        try {
            activity.startActivityForResult(intent, REQUEST)
        } catch (_: Exception) {
            pending = null
            result.success(false)
        }
    }

    /** From MainActivity.onActivityResult. Returns true when it was ours. */
    fun onResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST) return false
        val result = pending ?: return true
        pending = null
        val uri = data?.data
        var ok = false
        if (resultCode == Activity.RESULT_OK && uri != null) {
            try {
                activity.contentResolver.takePersistableUriPermission(
                    uri, Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
                )
                ok = DocumentsContract.getTreeDocumentId(uri).startsWith("${pendingUuid}:")
            } catch (_: Exception) {}
        }
        result.success(ok)
        return true
    }

    /** A new file at [file], opened straight on the drive; null to go the old way. */
    fun openOutput(file: File): FileOutputStream? {
        val (uuid, rel) = split(file.absolutePath) ?: return null
        if (rel.isEmpty()) return null
        val tree = treeFor(uuid, rel) ?: return null
        val cr = activity.contentResolver
        return try {
            val parentRel = rel.substringBeforeLast('/', "")
            val parent = DocumentsContract.buildDocumentUriUsingTree(tree, "$uuid:$parentRel")
            // The mime must match the name: with "application/octet-stream"
            // Android's provider appends ".bin" (94.mp4 becomes 94.mp4.bin),
            // the name check below then failed and every copy silently fell
            // back to the slow layer this path exists to skip.
            var uri = DocumentsContract.createDocument(cr, parent, mimeFor(file.name), file.name)
                ?: return null
            if (DocumentsContract.getDocumentId(uri) != "$uuid:$rel") {
                // Renamed by the provider: try to put the name back.
                try {
                    DocumentsContract.renameDocument(cr, uri, file.name)?.let { uri = it }
                } catch (_: Exception) {}
            }
            // The provider renames a name that is taken; the copy chose a free
            // one, so anything else means it is not the file meant.
            if (DocumentsContract.getDocumentId(uri) != "$uuid:$rel") {
                try { DocumentsContract.deleteDocument(cr, uri) } catch (_: Exception) {}
                return null
            }
            val pfd = cr.openFileDescriptor(uri, "w") ?: return null
            ParcelFileDescriptor.AutoCloseOutputStream(pfd)
        } catch (_: Exception) {
            null
        }
    }

    /** The mime for a file name, so the provider keeps the name as it is. */
    private fun mimeFor(name: String): String {
        val ext = name.substringAfterLast('.', "").lowercase()
        return MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext)
            ?: "application/octet-stream"
    }

    /** [file] opened straight on the drive for reading; null to go the old way. */
    fun openInput(file: File): FileInputStream? {
        val (uuid, rel) = split(file.absolutePath) ?: return null
        if (rel.isEmpty()) return null
        val tree = treeFor(uuid, rel) ?: return null
        return try {
            val uri = DocumentsContract.buildDocumentUriUsingTree(tree, "$uuid:$rel")
            val pfd = activity.contentResolver.openFileDescriptor(uri, "r") ?: return null
            ParcelFileDescriptor.AutoCloseInputStream(pfd)
        } catch (_: Exception) {
            null
        }
    }
}
