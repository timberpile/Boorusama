package com.timberpile.boorusama

import android.content.Context
import android.util.Log
import androidx.work.CoroutineWorker
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkInfo
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import androidx.work.await
import androidx.work.workDataOf
import java.time.LocalTime
import java.time.ZonedDateTime
import java.util.UUID
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull

class MiteMiteBackgroundWorker(context: Context, private val params: WorkerParameters) :
    CoroutineWorker(context, params) {

    override suspend fun doWork(): Result {
        val request = UUID.randomUUID().toString()
        val complete = withContext(Dispatchers.Main.immediate) {
            val runtime = AndroidAppRuntime.get(applicationContext)
            var answered = false
            try {
                withTimeoutOrNull(RUN_BUDGET_MS) {
                    runtime.runMiteMite(request).also { answered = true }
                }
            } finally {
                if (!answered) runtime.cancelMiteMite(request)
            }
        }
        if (complete != true && runAttemptCount < 1) return Result.retry()
        try {
            scheduleNextCheck()
        } catch (error: CancellationException) {
            throw error
        } catch (error: Exception) {
            Log.w("BoorusamaMiteMite", "Could not set the next Daily Check time", error)
        }
        return Result.success()
    }

    private suspend fun scheduleNextCheck() = scheduleLock.withLock {
        val manager = WorkManager.getInstance(applicationContext)
        val current = manager.getWorkInfoByIdFlow(id).first()
        // A running worker must leave a newer setting or cancellation alone.
        if (current?.state != WorkInfo.State.RUNNING ||
            current.generation != params.generation
        ) {
            return@withLock
        }
        val minuteOfDay = inputData.getInt(MINUTE_OF_DAY, DEFAULT_MINUTE_OF_DAY)
        enqueueDailyCheck(manager, minuteOfDay, ZonedDateTime.now())
    }

    companion object {
        private const val DAILY_WORK = "boorusama.mitemite.daily"
        private const val RUN_BUDGET_MS = 8 * 60 * 1000L
        private const val MINUTE_OF_DAY = "minuteOfDay"
        private const val DEFAULT_MINUTE_OF_DAY = 8 * 60
        private val scheduleLock = Mutex()

        suspend fun setScheduled(context: Context, minuteOfDay: Int?) = scheduleLock.withLock {
            val manager = WorkManager.getInstance(context)
            if (minuteOfDay == null) {
                manager.cancelUniqueWork(DAILY_WORK).await()
                return@withLock
            }
            val now = ZonedDateTime.now()
            val tag = scheduleTag(minuteOfDay, now)
            val alreadyScheduled = manager.getWorkInfosForUniqueWorkFlow(DAILY_WORK).first()
                .any { !it.state.isFinished && tag in it.tags }
            if (!alreadyScheduled) {
                enqueueDailyCheck(manager, minuteOfDay, now)
            }
        }

        private fun scheduleTag(minuteOfDay: Int, now: ZonedDateTime) =
            "$DAILY_WORK:$minuteOfDay:${now.zone.id}"

        private suspend fun enqueueDailyCheck(
            manager: WorkManager,
            minuteOfDay: Int,
            now: ZonedDateTime,
        ) {
            val request = PeriodicWorkRequestBuilder<MiteMiteBackgroundWorker>(24, TimeUnit.HOURS)
                .setInputData(workDataOf(MINUTE_OF_DAY to minuteOfDay))
                .addTag(scheduleTag(minuteOfDay, now))
                .setNextScheduleTimeOverride(nextCheck(minuteOfDay, now).toInstant().toEpochMilli())
                .build()
            manager.enqueueUniquePeriodicWork(DAILY_WORK, ExistingPeriodicWorkPolicy.UPDATE, request)
                .await()
        }

        internal fun nextCheck(minuteOfDay: Int, now: ZonedDateTime): ZonedDateTime {
            require(minuteOfDay in 0 until 24 * 60)
            val time = LocalTime.ofSecondOfDay(minuteOfDay * 60L)
            val today = now.toLocalDate()
            val todayCheck = today.atTime(time).atZone(now.zone)
            return if (todayCheck.isAfter(now)) {
                todayCheck
            } else {
                today.plusDays(1).atTime(time).atZone(now.zone)
            }
        }
    }
}
