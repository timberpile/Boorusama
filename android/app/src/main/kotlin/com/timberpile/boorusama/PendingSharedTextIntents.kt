package com.timberpile.boorusama

/** Keeps text shares until Dart has subscribed and handled the launch share. */
internal class PendingSharedTextIntents<T>(private val deliver: (T) -> Unit) {
    private var attached = false
    private var listening = false
    private val pending = ArrayDeque<T>()

    fun enqueueIfWaiting(intent: T): Boolean {
        if (listening && attached) return false
        pending.addLast(intent)
        return true
    }

    fun resume() {
        listening = true
        drain()
    }

    fun pause() {
        listening = false
    }

    fun attach() {
        attached = true
        drain()
    }

    fun detach() {
        attached = false
    }

    private fun drain() {
        while (listening && attached && pending.isNotEmpty()) deliver(pending.removeFirst())
    }
}
