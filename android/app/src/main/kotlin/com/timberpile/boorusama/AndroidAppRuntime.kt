package com.timberpile.boorusama

import android.content.Context
import android.content.Intent
import android.os.Looper
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel
import kotlin.coroutines.resume
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine

/** The Activity and WorkManager use the same Dart runtime and its Hive owner. */
internal class AndroidAppRuntime private constructor(
    context: Context,
    firstActivityRoute: String?,
    fromActivity: Boolean,
) {
    private val application = context.applicationContext
    private val jobs = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    val engine = FlutterEngine(application)
    private val messenger = engine.dartExecutor.binaryMessenger
    @Suppress("unused") // Retain the application-scoped SAF channel with the engine.
    private val storage = MiteMiteChannel(application, messenger)
    val navigationNotificationTaps = NavigationNotificationTaps(messenger)
    val receivedExports = ReceivedExportChannel(application, messenger).also { it.register() }
    private val channel = MethodChannel(messenger, "boorusama/mitemite_background")
    val pendingSharedTextIntents = PendingSharedTextIntents<Intent> {
        engine.activityControlSurface.onNewIntent(it)
    }
    private val ready = CompletableDeferred<Unit>()
    private var firstActivityOwnsInitialRoute = fromActivity
    private var nextActivity = 0
    private var attached: Map<String, Any?>? = null

    init {
        Rule34VideoSessionChannel(application, messenger)
        MethodChannel(
            messenger,
            "com.timberpile.boorusama/shared_text_delivery",
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "resume" -> {
                        pendingSharedTextIntents.resume()
                        result.success(null)
                    }
                    "pause" -> {
                        pendingSharedTextIntents.pause()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        }
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "ready" -> {
                    result.success(attached)
                    ready.complete(Unit)
                }
                "schedule" -> {
                    val enabled = call.argument<Boolean>("enabled")
                    val minuteOfDay = call.argument<Int>("minuteOfDay")
                    if (enabled == null ||
                        (enabled && (minuteOfDay == null || minuteOfDay !in 0 until 24 * 60))
                    ) {
                        result.error("invalid_schedule", "Expected enabled state and a valid time", null)
                    } else {
                        jobs.launch {
                            try {
                                MiteMiteBackgroundWorker.setScheduled(
                                    application,
                                    if (enabled) minuteOfDay else null,
                                )
                                result.success(null)
                            } catch (_: Exception) {
                                result.error("schedule_failed", "Could not schedule MiteMite", null)
                            }
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
        AutoBackupAlertStore(application).register(messenger, jobs)
        FlutterEngineCache.getInstance().put(ENGINE_ID, engine)
        engine.navigationChannel.setInitialRoute(firstActivityRoute ?: "/")
        engine.dartExecutor.executeDartEntrypoint(
            DartExecutor.DartEntrypoint.createDefault(),
            listOf("android-app-runtime"),
        )
    }

    fun attachActivity(route: String?): Int {
        val id = ++nextActivity
        attached = mapOf(
            "id" to id,
            "route" to if (firstActivityOwnsInitialRoute) null else route,
        )
        pendingSharedTextIntents.attach()
        firstActivityOwnsInitialRoute = false
        if (ready.isCompleted) channel.invokeMethod("attached", attached)
        return id
    }

    fun detachActivity(id: Int) {
        if (attached?.get("id") != id) return
        attached = null
        pendingSharedTextIntents.detach()
        if (ready.isCompleted) channel.invokeMethod("detached", mapOf("id" to id))
    }

    suspend fun runMiteMite(id: String): Boolean {
        ready.await()
        return suspendCancellableCoroutine { continuation ->
            channel.invokeMethod("run", mapOf("id" to id), object : MethodChannel.Result {
                override fun success(result: Any?) {
                    if (continuation.isActive) continuation.resume(result == true)
                }

                override fun error(code: String, message: String?, details: Any?) {
                    if (continuation.isActive) continuation.resume(false)
                }

                override fun notImplemented() {
                    if (continuation.isActive) continuation.resume(false)
                }
            })
        }
    }

    fun cancelMiteMite(id: String) {
        if (ready.isCompleted) channel.invokeMethod("cancel", mapOf("id" to id))
    }

    companion object {
        const val ENGINE_ID = "boorusama.android_runtime"
        private var runtime: AndroidAppRuntime? = null

        fun get(
            context: Context,
            firstActivityRoute: String? = null,
            fromActivity: Boolean = false,
        ): AndroidAppRuntime {
            check(Looper.myLooper() == Looper.getMainLooper())
            return runtime ?: AndroidAppRuntime(context, firstActivityRoute, fromActivity)
                .also { runtime = it }
        }
    }
}
