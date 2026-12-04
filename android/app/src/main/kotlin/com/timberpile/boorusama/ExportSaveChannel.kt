package com.timberpile.boorusama

import android.content.Context
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.DocumentsContract
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.io.OutputStream
import java.io.BufferedOutputStream
import java.util.UUID
import java.util.concurrent.Executors

class ExportSaveChannel(context: Context, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "boorusama/export_save")
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private val transfer = ExportDocumentTransfer(context.cacheDir, context.codeCacheDir)
    private val resolver = context.contentResolver

    // Worker-owned, and scoped to one explicitly selected document tree.
    private data class StreamingExport(
        val tree: Uri, val document: Uri, val output: OutputStream, val name: String,
    )
    private var streaming: StreamingExport? = null

    init {
        channel.setMethodCallHandler { call, result ->
            worker.execute {
                try {
                    val value = when (call.method) {
                        "saveToDirectory" -> {
                            val source = requireNotNull(call.argument<String>("source"))
                            val tree = treeUri(call.argument<String>("directory"))
                            transfer.copy(File(source), destination(tree), call.argument<String>("fileName"))
                        }
                        "beginStreamingExport" -> {
                            begin(treeUri(call.argument<String>("directory")), requireNotNull(call.argument<String>("fileName")))
                            null
                        }
                        "writeStreamingExport" -> {
                            val chunk = requireNotNull(call.arguments as? ByteArray)
                            require(chunk.size <= 1024 * 1024)
                            requireNotNull(streaming).output.write(chunk)
                            null
                        }
                        "finishStreamingExport" -> finish()
                        "abortStreamingExport" -> {
                            abort()
                            null
                        }
                        else -> {
                            main.post { result.notImplemented() }
                            return@execute
                        }
                    }
                    main.post { result.success(value) }
                } catch (_: CleanupUnavailable) {
                    main.post { result.error("export_cleanup_failed", "Could not remove incomplete export", null) }
                } catch (_: RenameUnavailable) {
                    main.post { result.error("export_rename_unavailable", "Choose another export folder", null) }
                } catch (_: Exception) {
                    // Provider failures can carry private paths or URI components.
                    main.post { result.error("export_save_failed", "Could not write export to the selected folder", null) }
                }
            }
        }
    }

    private fun treeUri(value: String?): Uri {
        val tree = requireNotNull(value).let(Uri::parse)
        require(tree.scheme == "content" && DocumentsContract.isTreeUri(tree))
        return tree
    }

    private fun begin(tree: Uri, name: String) {
        check(streaming == null)
        require(ExportDocumentTransfer.isValidExportName(name))
        val parent = DocumentsContract.buildDocumentUriUsingTree(tree, DocumentsContract.getTreeDocumentId(tree))
        val document = DocumentsContract.createDocument(
            resolver, parent, "application/octet-stream", "boorusama-${UUID.randomUUID()}.partial",
        ) ?: throw IOException("Could not stage export")
        try {
            val flags = resolver.query(
                document, arrayOf(DocumentsContract.Document.COLUMN_FLAGS), null, null, null,
            )?.use { cursor -> if (cursor.moveToFirst()) cursor.getInt(0) else 0 } ?: 0
            if (flags and DocumentsContract.Document.FLAG_SUPPORTS_RENAME == 0) throw RenameUnavailable()
            val output = resolver.openOutputStream(document, "w") ?: throw IOException("Could not open export")
            streaming = StreamingExport(tree, document, BufferedOutputStream(output, 256 * 1024), name)
        } catch (error: Exception) {
            try {
                destination(tree).delete(document.toString())
            } catch (_: Exception) {
                throw CleanupUnavailable()
            }
            throw error
        }
    }

    private fun finish(): Map<String, String> {
        val pending = requireNotNull(streaming)
        pending.output.close()
        val names = destination(pending.tree).names()
        val stem = pending.name.removeSuffix(".bsexport")
        var name = pending.name
        var suffix = 2
        while (name in names) name = "$stem-${suffix++}.bsexport"
        val completed = DocumentsContract.renameDocument(resolver, pending.document, name) ?: throw RenameUnavailable()
        streaming = null
        val folder = DocumentsContract.buildDocumentUriUsingTree(
            pending.tree, DocumentsContract.getTreeDocumentId(pending.tree),
        )
        return buildMap {
            put("fileName", displayName(completed) ?: name)
            displayName(folder)?.let { put("folderName", it) }
        }
    }

    private fun displayName(document: Uri): String? = runCatching {
        resolver.query(
            document, arrayOf(DocumentsContract.Document.COLUMN_DISPLAY_NAME), null, null, null,
        )?.use { cursor -> if (cursor.moveToFirst()) cursor.getString(0) else null }
    }.getOrNull()?.takeIf { it.isNotBlank() }

    private fun abort() {
        val pending = streaming ?: return
        streaming = null
        runCatching { pending.output.close() }
        destination(pending.tree).delete(pending.document.toString())
    }

    private class RenameUnavailable : IOException()
    private class CleanupUnavailable : IOException()

    private fun destination(tree: Uri) = object : ExportDocumentTransfer.Destination {
        private val parent = DocumentsContract.buildDocumentUriUsingTree(tree, DocumentsContract.getTreeDocumentId(tree))

        override fun names(): Set<String> {
            val children = DocumentsContract.buildChildDocumentsUriUsingTree(tree, DocumentsContract.getTreeDocumentId(tree))
            val names = mutableSetOf<String>()
            val cursor = resolver.query(children, arrayOf(DocumentsContract.Document.COLUMN_DISPLAY_NAME), null, null, null)
                ?: throw IOException("Could not read export folder")
            cursor.use {
                while (it.moveToNext()) it.getString(0)?.let(names::add)
            }
            return names
        }

        override fun create(name: String): String? = DocumentsContract.createDocument(
            resolver, parent, ReceivedExportChannel.EXPORT_MIME_TYPE, name,
        )?.toString()

        override fun open(document: String): OutputStream? = resolver.openOutputStream(Uri.parse(document), "w")

        override fun delete(document: String) {
            if (!DocumentsContract.deleteDocument(resolver, Uri.parse(document))) {
                throw IOException("Could not remove incomplete export")
            }
        }
    }

    fun close() {
        channel.setMethodCallHandler(null)
        worker.execute { runCatching { abort() } }
        worker.shutdown()
    }
}
