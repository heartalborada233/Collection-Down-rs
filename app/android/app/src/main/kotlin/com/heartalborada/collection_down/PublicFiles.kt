package com.heartalborada.collection_down

import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.net.Uri
import android.provider.DocumentsContract as Docs
import android.provider.MediaStore
import android.webkit.MimeTypeMap
import org.json.JSONObject
import java.io.File

// Only publish completed files. A failed copy leaves the private original for retry.
internal class PublicFiles(context: Context) {
    private val resolver = context.contentResolver
    private val downloads = MediaStore.Downloads.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)

    private fun parts(relative: String) = relative.split('/').also { path ->
        require(path.none { it == "." || it == ".." || it.isBlank() })
    }

    private fun folder(path: List<String>): String {
        val prefix = path.dropLast(1).joinToString("/")
        return "Download/Collection Down/" + if (prefix.isEmpty()) "" else "$prefix/"
    }

    private fun existing(folder: String, name: String): Uri? =
        resolver.query(downloads, arrayOf("_id"), "relative_path=? AND _display_name=? AND is_pending=0",
            arrayOf(folder, name), null)?.use {
            if (it.moveToFirst()) ContentUris.withAppendedId(downloads, it.getLong(0)) else null
        }

    fun find(relative: String, tree: String): Uri? {
        val path = parts(relative)
        if (tree.isEmpty()) return existing(folder(path), path.last())
        val root = Uri.parse(tree)
        var current = Docs.buildDocumentUriUsingTree(root, Docs.getTreeDocumentId(root))
        for (part in path) current = child(current, part) ?: return null
        return current
    }

    fun inspect(spec: JSONObject): JSONObject {
        val result = JSONObject().put("id", spec.getLong("id"))
        return try {
            val uri = find(spec.getString("relative"), spec.getString("tree"))
            if (uri != null) {
                resolver.openFileDescriptor(uri, "r")?.use {
                    result.put("uri", uri.toString()).put("size", it.statSize.coerceAtLeast(0))
                }
            }
            result
        } catch (e: Exception) {
            result.put("error", "无法检查已下载文件，请检查保存目录 · ${e.message}")
        }
    }

    fun publish(spec: JSONObject): JSONObject {
        val reply = JSONObject().put("op", "export").put("id", spec.getLong("id"))
        return try {
            val source = File(spec.getString("path"))
            val relative = spec.getString("relative")
            val tree = spec.getString("tree")
            if (spec.getBoolean("lottie")) {
                val note = File(source.parentFile, "readme.txt")
                if (note.exists()) save(note, relative.substringBeforeLast('/') + "/readme.txt", tree, false)
            }
            val (uri, skipped) = save(source, relative, tree, spec.getBoolean("overwrite"))
            reply.put("uri", uri.toString()).put("skipped", skipped)
        } catch (e: Exception) {
            reply.put("error", "导出失败，请检查目录权限和剩余空间 · ${e.message}")
        }
    }

    private fun save(file: File, relative: String, tree: String, overwrite: Boolean): Pair<Uri, Boolean> {
        val parts = parts(relative)
        val name = parts.last()
        val mime = MimeTypeMap.getSingleton().getMimeTypeFromExtension(file.extension.lowercase())
            ?: "application/octet-stream"
        if (tree.isNotEmpty()) {
            val root = Uri.parse(tree)
            var parent = Docs.buildDocumentUriUsingTree(root, Docs.getTreeDocumentId(root))
            for (part in parts.dropLast(1)) {
                parent = child(parent, part) ?: Docs.createDocument(resolver, parent, Docs.Document.MIME_TYPE_DIR, part)
                    ?: error("无法创建文件夹")
            }
            val old = child(parent, name)
            if (old != null && !overwrite) return old to true
            // A SAF provider may stream over the network. Never truncate the
            // existing document on a failed export or lost connection.
            val stamp = java.util.UUID.randomUUID().toString()
            val dest = Docs.createDocument(resolver, parent, mime,
                if (old == null) name else "new-$stamp.${file.extension}") ?: error("无法创建文件")
            var backup: Uri? = null
            try {
                copy(file, dest)
                if (old == null) return dest to false
                backup = Docs.renameDocument(resolver, old, "old-$stamp.${file.extension}")
                    ?: error("目录不支持安全覆盖")
                val saved = Docs.renameDocument(resolver, dest, name) ?: error("无法保存新文件")
                runCatching { Docs.deleteDocument(resolver, backup) }
                return saved to false
            } catch (e: Exception) {
                if (backup != null) runCatching { Docs.renameDocument(resolver, backup, name) }
                runCatching { Docs.deleteDocument(resolver, dest) }
                throw e
            }
        }
        val folder = folder(parts)
        val old = existing(folder, name)
        if (old != null && !overwrite) return old to true
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, name)
            put(MediaStore.MediaColumns.MIME_TYPE, mime)
            put(MediaStore.MediaColumns.RELATIVE_PATH, folder)
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }
        val dest = resolver.insert(downloads, values) ?: error("无法创建下载文件")
        var moved = false
        try {
            copy(file, dest)
            if (old != null) {
                check(resolver.update(old, ContentValues().apply {
                    put(MediaStore.MediaColumns.DISPLAY_NAME, "old-${java.util.UUID.randomUUID()}.${file.extension}")
                }, null, null) > 0)
                moved = true
            }
            check(resolver.update(dest, ContentValues().apply {
                put(MediaStore.MediaColumns.IS_PENDING, 0)
                put(MediaStore.MediaColumns.DISPLAY_NAME, name)
            }, null, null) > 0)
        } catch (e: Exception) {
            runCatching { resolver.delete(dest, null, null) }
            if (moved && old != null) runCatching {
                resolver.update(old, ContentValues().apply {
                    put(MediaStore.MediaColumns.DISPLAY_NAME, name)
                }, null, null)
            }
            throw e
        }
        if (moved && old != null) runCatching { resolver.delete(old, null, null) }
        return dest to false
    }

    private fun child(parent: Uri, name: String): Uri? {
        val children = Docs.buildChildDocumentsUriUsingTree(parent, Docs.getDocumentId(parent))
        resolver.query(children, arrayOf(Docs.Document.COLUMN_DOCUMENT_ID, Docs.Document.COLUMN_DISPLAY_NAME),
            null, null, null)?.use { cursor ->
            while (cursor.moveToNext()) if (cursor.getString(1) == name) {
                return Docs.buildDocumentUriUsingTree(parent, cursor.getString(0))
            }
        }
        return null
    }

    private fun copy(file: File, uri: Uri) {
        file.inputStream().use { input ->
            val stream = resolver.openOutputStream(uri, "wt") ?: error("无法写入文件")
            stream.use { output -> check(input.copyTo(output) == file.length()) }
        }
    }
}
