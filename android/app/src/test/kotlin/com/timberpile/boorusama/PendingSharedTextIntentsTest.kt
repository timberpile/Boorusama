package com.timberpile.boorusama

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class PendingSharedTextIntentsTest {
    @Test
    fun `shares arriving before Dart listens are replayed once in delivery order`() {
        val delivered = mutableListOf<String>()
        val buffer = PendingSharedTextIntents<String> { delivered.add(it) }
        buffer.attach()
        assertTrue(buffer.enqueueIfWaiting("first"))
        assertTrue(buffer.enqueueIfWaiting("second"))
        assertTrue(delivered.isEmpty())
        buffer.resume()
        buffer.resume()
        assertEquals(listOf("first", "second"), delivered)
        assertFalse(buffer.enqueueIfWaiting("already listening"))
    }

    @Test
    fun `a detached receiver holds new shares until its replacement listens`() {
        val delivered = mutableListOf<String>()
        val buffer = PendingSharedTextIntents<String> { delivered.add(it) }
        buffer.attach()
        buffer.resume()
        buffer.pause()
        assertTrue(buffer.enqueueIfWaiting("next"))
        assertTrue(delivered.isEmpty())
        buffer.resume()
        assertEquals(listOf("next"), delivered)
    }

    @Test
    fun `replacing the activity retains Dart readiness and buffered shares`() {
        val delivered = mutableListOf<String>()
        val buffer = PendingSharedTextIntents<String> { delivered.add(it) }
        buffer.attach()
        assertTrue(buffer.enqueueIfWaiting("first"))
        buffer.detach()
        buffer.resume()
        assertTrue(delivered.isEmpty())
        buffer.attach()
        assertEquals(listOf("first"), delivered)
        assertFalse(buffer.enqueueIfWaiting("warm"))
    }
}
