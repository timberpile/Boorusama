package com.timberpile.boorusama

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import androidx.work.WorkManager
import java.time.ZonedDateTime
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class MiteMiteDailyCheckSchedulingTest {
    @Test
    fun changesTheTimeOnTheSameWorkAndCancelsItWhenDisabled() = runBlocking {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val manager = WorkManager.getInstance(context)
        suspend fun activeWork() = manager
            .getWorkInfosForUniqueWorkFlow("boorusama.mitemite.daily")
            .first()
            .filterNot { it.state.isFinished }

        assumeTrue("The test must preserve an existing Daily Check", activeWork().isEmpty())
        val now = ZonedDateTime.now()
        val firstMinute = minuteOfDay(now.plusHours(2))
        val secondMinute = minuteOfDay(now.plusHours(3))
        try {
            MiteMiteBackgroundWorker.setScheduled(context, firstMinute)
            val first = activeWork().single()
            assertEquals(
                MiteMiteBackgroundWorker.nextCheck(firstMinute, now).toInstant().toEpochMilli(),
                first.nextScheduleTimeMillis,
            )

            MiteMiteBackgroundWorker.setScheduled(context, firstMinute)
            assertEquals(first.generation, activeWork().single().generation)

            MiteMiteBackgroundWorker.setScheduled(context, secondMinute)
            val updated = activeWork().single()
            assertEquals(first.id, updated.id)
            assertTrue(updated.generation > first.generation)
            assertEquals(
                MiteMiteBackgroundWorker.nextCheck(secondMinute, now).toInstant().toEpochMilli(),
                updated.nextScheduleTimeMillis,
            )
        } finally {
            MiteMiteBackgroundWorker.setScheduled(context, null)
        }
        assertTrue(activeWork().isEmpty())
    }

    private fun minuteOfDay(time: ZonedDateTime): Int = time.hour * 60 + time.minute
}
