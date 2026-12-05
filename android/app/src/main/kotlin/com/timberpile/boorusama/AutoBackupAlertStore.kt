package com.timberpile.boorusama

import android.content.Context
import android.util.AtomicFile
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileNotFoundException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** Device-local backup diagnostics, independent of the Activity and SAF tree. */
internal class AutoBackupAlertStore(context: Context) {
    private val file = AtomicFile(File(context.noBackupFilesDir, "auto_backup_alert_v1.json"))

    @Synchronized
    fun read(): String? = try {
        file.readFully().toString(Charsets.UTF_8)
    } catch (_: FileNotFoundException) {
        null
    }

    @Synchronized
    fun write(snapshot: String) {
        val stream = file.startWrite()
        try {
            stream.write(snapshot.toByteArray(Charsets.UTF_8))
            file.finishWrite(stream)
        } catch (error: Exception) {
            file.failWrite(stream)
            throw error
        }
    }

    fun register(messenger: BinaryMessenger, scope: CoroutineScope) {
        MethodChannel(messenger, "boorusama/auto_backup_alert").setMethodCallHandler { call, result ->
            scope.launch {
                try {
                    when (call.method) {
                        "read" -> result.success(withContext(Dispatchers.IO) { read() })
                        "write" -> {
                            val snapshot = call.arguments as String
                            withContext(Dispatchers.IO) { write(snapshot) }
                            result.success(null)
                        }
                        else -> result.notImplemented()
                    }
                } catch (_: Exception) {
                    result.error("backup_alert_storage_failed", "Could not access backup alert state", null)
                }
            }
        }
    }
}
