package com.timberpile.boorusama

import java.time.ZoneId
import java.time.ZonedDateTime
import org.junit.Assert.assertEquals
import org.junit.Test

class MiteMiteDailyCheckTest {
    private val zone = ZoneId.of("Europe/Vienna")

    @Test
    fun choosesTodayBeforeTheSelectedTimeAndTomorrowAfterIt() {
        val morning = local(11, 28, 7, 30)
        assertEquals(local(11, 28, 8, 0), MiteMiteBackgroundWorker.nextCheck(8 * 60, morning))
        val afterCheck = local(11, 28, 8, 15)
        assertEquals(local(11, 29, 8, 0), MiteMiteBackgroundWorker.nextCheck(8 * 60, afterCheck))
    }

    @Test
    fun keepsTheLocalTimeAcrossADaylightSavingChange() {
        val beforeChange = local(3, 28, 8, 0)
        assertEquals(local(3, 29, 8, 0), MiteMiteBackgroundWorker.nextCheck(8 * 60, beforeChange))
    }

    @Test
    fun movesPastANonexistentTimeWithoutShiftingTheNextDay() {
        val selected = 2 * 60 + 30
        val beforeChange = local(3, 28, 3, 30)
        val shifted = MiteMiteBackgroundWorker.nextCheck(selected, beforeChange)
        assertEquals(local(3, 29, 3, 30), shifted)
        assertEquals(local(3, 30, 2, 30), MiteMiteBackgroundWorker.nextCheck(selected, shifted))
    }

    @Test
    fun usesOnlyTheFirstOccurrenceOfARepeatedTime() {
        val selected = 2 * 60 + 30
        val repeated = local(10, 25, 2, 30)
        assertEquals(repeated, MiteMiteBackgroundWorker.nextCheck(selected, local(10, 25, 1, 30)))
        assertEquals(local(10, 26, 2, 30), MiteMiteBackgroundWorker.nextCheck(selected, repeated))
    }

    private fun local(month: Int, day: Int, hour: Int, minute: Int): ZonedDateTime =
        ZonedDateTime.of(2026, month, day, hour, minute, 0, 0, zone)
}
