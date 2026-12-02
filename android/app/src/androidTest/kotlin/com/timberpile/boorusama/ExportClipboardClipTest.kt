package com.timberpile.boorusama

import android.content.ClipDescription
import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class ExportClipboardClipTest {
    @Test
    fun keepsExportAndPlainTextRepresentationsAndFlagsSensitiveClips() {
        val text = "BOORUSAMA-EXPORT:1\nAAEC"
        val sensitive = exportClipboardClip(text, sensitive = true)
        val ordinary = exportClipboardClip(text, sensitive = false)

        for (clip in listOf(sensitive, ordinary)) {
            assertTrue(clip.description.hasMimeType(ReceivedExportChannel.EXPORT_MIME_TYPE))
            assertTrue(clip.description.hasMimeType(ClipDescription.MIMETYPE_TEXT_PLAIN))
            assertEquals(text, clip.getItemAt(0).text.toString())
        }
        assertTrue(sensitive.description.extras!!.getBoolean(ClipDescription.EXTRA_IS_SENSITIVE))
        assertNull(ordinary.description.extras)
    }
}
