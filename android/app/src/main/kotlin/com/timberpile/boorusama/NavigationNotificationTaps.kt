package com.timberpile.boorusama

import android.content.Intent
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** Owns delivery of the app's backup and MiteMite notification body taps. */
internal class NavigationNotificationTaps(messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "boorusama/navigation_notification_taps")
    private val pending = mutableListOf<Map<String, Any>>()

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "takePending" -> {
                    result.success(pending.toList())
                    pending.clear()
                }
                else -> result.notImplemented()
            }
        }
    }

    fun receive(intent: Intent?, restored: Boolean = false): Boolean {
        // Body taps from flutter_local_notifications 22.3.1. Downloads and
        // other Activity intents continue through their existing plugin paths.
        if (intent?.action != "SELECT_NOTIFICATION") return false
        val payload = intent.getStringExtra("payload") ?: return false
        if (payload != "auto_backup.failure.v1" && !payload.startsWith("mitemite:")) {
            return false
        }
        if (!restored && intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY == 0) {
            pending.add(mapOf("id" to intent.getIntExtra("notificationId", 0), "payload" to payload))
            channel.invokeMethod("available", null)
        }
        return true
    }
}
