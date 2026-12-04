package com.timberpile.boorusama

import android.content.ClipData
import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.os.PersistableBundle
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity: FlutterFragmentActivity() {
    private var gifSaveChannel: GifSaveChannel? = null
    private var gifBackgroundChannel: GifBackgroundChannel? = null
    private var localMediaChannel: LocalMediaChannel? = null
    private var autoBackupChannel: AutoBackupChannel? = null
    private var runtimeActivityId: Int? = null
    private var exportSaveChannel: ExportSaveChannel? = null
    private var searchRefreshEnvironmentChannel: SearchRefreshEnvironmentChannel? = null
    private var performanceDiagnosticsChannel: PerformanceDiagnosticsChannel? = null
    private var githubApkInstallChannel: GitHubApkInstallChannel? = null
    private var cacheDocumentsChannel: CacheDocumentsChannel? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        // FragmentManager can restore the cached-engine fragment during super.onCreate.
        val runtime = AndroidAppRuntime.get(applicationContext, initialFlutterRoute(), fromActivity = true)
        runtime.navigationNotificationTaps.receive(intent, restored = savedInstanceState != null)
        super.onCreate(savedInstanceState)
    }

    override fun getCachedEngineId(): String = AndroidAppRuntime.ENGINE_ID

    override fun shouldDestroyEngineWithHost(): Boolean = false

    private fun initialFlutterRoute(): String? =
        getInitialRoute() ?: if (shouldHandleDeeplinking()) intent?.dataString else null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        searchRefreshEnvironmentChannel = SearchRefreshEnvironmentChannel(applicationContext, messenger)
        performanceDiagnosticsChannel = PerformanceDiagnosticsChannel(applicationContext, messenger)
        githubApkInstallChannel = GitHubApkInstallChannel(this, messenger)
        MediaScannerChannel(applicationContext, messenger).register()
        registerExportClipboardChannel(messenger)
        ImageClipboardChannel(applicationContext, messenger)
        cacheDocumentsChannel = CacheDocumentsChannel(this, messenger).also { it.register() }
        WebViewCookieChannel(messenger).register()
        GifMetadataChannel(applicationContext, messenger)
        gifSaveChannel = GifSaveChannel(this, messenger)
        gifBackgroundChannel = GifBackgroundChannel(applicationContext, messenger)
        localMediaChannel = LocalMediaChannel(this, messenger)
        autoBackupChannel = AutoBackupChannel(this, messenger)
        exportSaveChannel = ExportSaveChannel(applicationContext, messenger)
        val runtime = AndroidAppRuntime.get(applicationContext)
        runtime.receivedExports.receive(intent)
        runtimeActivityId = runtime.attachActivity(initialFlutterRoute())
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (localMediaChannel?.onActivityResult(requestCode, resultCode, data) == true) return
        if (autoBackupChannel?.onActivityResult(requestCode, resultCode, data) == true) return
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onNewIntent(intent: Intent) {
        val runtime = AndroidAppRuntime.get(applicationContext)
        if (runtime.navigationNotificationTaps.receive(intent)) return
        setIntent(intent)
        // share_handler retains the launch share, but drops onNewIntent text
        // while its EventSink is absent. Replay those through the same plugin
        // once the existing Dart receiver is ready; other Intents stay immediate.
        val textShare = intent.action == Intent.ACTION_SEND &&
            intent.type?.startsWith("text/") == true &&
            intent.hasExtra(Intent.EXTRA_TEXT)
        if (!textShare || !runtime.pendingSharedTextIntents.enqueueIfWaiting(intent)) {
            super.onNewIntent(intent)
        }
        runtime.receivedExports.receive(intent)
    }

    override fun onDestroy() {
        cacheDocumentsChannel?.close()
        localMediaChannel?.close()
        autoBackupChannel?.close()
        runtimeActivityId?.let { AndroidAppRuntime.get(applicationContext).detachActivity(it) }
        exportSaveChannel?.close()
        gifSaveChannel?.close()
        gifBackgroundChannel?.close()
        searchRefreshEnvironmentChannel?.close()
        performanceDiagnosticsChannel?.close()
        githubApkInstallChannel?.close()
        super.onDestroy()
    }

    private fun registerExportClipboardChannel(messenger: io.flutter.plugin.common.BinaryMessenger) {
        val context = applicationContext
        val clipboard = context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
        MethodChannel(messenger, EXPORT_CLIPBOARD_CHANNEL).setMethodCallHandler { call, result ->
            val mimeType = call.argument<String>("mimeType")
            when (call.method) {
                "writeExport" -> {
                    try {
                        val text = call.argument<String>("text")
                        val sensitive = call.argument<Boolean>("sensitive")
                        if (mimeType != ReceivedExportChannel.EXPORT_MIME_TYPE || text == null || sensitive == null) {
                            result.error("invalid_export", null, null)
                        } else {
                            clipboard.setPrimaryClip(exportClipboardClip(text, sensitive))
                            result.success(null)
                        }
                    } catch (_: RuntimeException) {
                        result.error("clipboard_write_failed", null, null)
                    }
                }
                "containsExport" -> result.success(
                    mimeType == ReceivedExportChannel.EXPORT_MIME_TYPE &&
                        clipboard.primaryClipDescription?.hasMimeType(
                            ReceivedExportChannel.EXPORT_MIME_TYPE,
                        ) == true,
                )
                "readExport" -> {
                    val hasExport = mimeType == ReceivedExportChannel.EXPORT_MIME_TYPE &&
                        clipboard.primaryClipDescription?.hasMimeType(
                            ReceivedExportChannel.EXPORT_MIME_TYPE,
                        ) == true
                    val value = if (hasExport && clipboard.primaryClip?.itemCount != 0) {
                        clipboard.primaryClip?.getItemAt(0)?.coerceToText(context)?.toString()
                    } else {
                        null
                    }
                    result.success(value)
                }
                else -> result.notImplemented()
            }
        }
    }

    companion object {
        private const val EXPORT_CLIPBOARD_CHANNEL =
            "com.timberpile.boorusama/export_clipboard"
    }
}

internal fun exportClipboardClip(text: String, sensitive: Boolean): ClipData = ClipData(
    "Boorusama export",
    arrayOf(ReceivedExportChannel.EXPORT_MIME_TYPE, ClipDescription.MIMETYPE_TEXT_PLAIN),
    ClipData.Item(text),
).apply {
    if (sensitive) {
        description.extras = PersistableBundle().apply {
            putBoolean(ClipDescription.EXTRA_IS_SENSITIVE, true)
        }
    }
}
