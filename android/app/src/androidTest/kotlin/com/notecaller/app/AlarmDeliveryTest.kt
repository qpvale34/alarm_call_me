package com.notecaller.app

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Intent
import android.os.Build
import android.os.SystemClock
import androidx.test.platform.app.InstrumentationRegistry
import com.gdelataillade.alarm.alarm.AlarmReceiver
import com.gdelataillade.alarm.alarm.AlarmService
import com.gdelataillade.alarm.api.AlarmApiImpl
import com.gdelataillade.alarm.generated.AlarmSettingsWire
import com.gdelataillade.alarm.generated.NotificationSettingsWire
import com.gdelataillade.alarm.generated.VolumeSettingsWire
import com.gdelataillade.alarm.services.AlarmStorage
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

class AlarmDeliveryTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val context = instrumentation.targetContext
    private val api = AlarmApiImpl(context)

    private fun command(run: ((Result<Unit>) -> Unit) -> Unit) {
        val done = CountDownLatch(1)
        var failure: Throwable? = null
        run { result ->
            failure = result.exceptionOrNull()
            done.countDown()
        }
        assertTrue("Alarm command timed out", done.await(10, TimeUnit.SECONDS))
        failure?.let { throw it }
    }

    private fun call(id: Long, time: Long) = AlarmSettingsWire(
        id = id, millisecondsSinceEpoch = time, assetAudioPath = "assets/audio/tune.mp3",
        volumeSettings = VolumeSettingsWire(fadeSteps = emptyList(), volumeEnforced = false, showSystemUI = false),
        notificationSettings = NotificationSettingsWire(
            title = "Reminder $id", body = "Test", androidNoteId = "note-$id",
            keepNotificationAfterAlarmEnds = false, androidUseCallStyle = true, androidNotificationOnly = false
        ),
        loopAudio = true, vibrate = false, warningNotificationOnKill = false,
        androidFullScreenIntent = false, allowAlarmOverlap = false, iOSBackgroundAudio = false,
        androidStopAlarmOnTermination = false
    )

    private fun deliver(settings: AlarmSettingsWire) {
        command { api.setAlarm(settings, it) }
        // Fire the actual registered broadcast without waiting for a minute or
        // changing the device's exact alarm permission on the test runner.
        val pending = requireNotNull(PendingIntent.getBroadcast(
            context, settings.id.toInt(), Intent(context, AlarmReceiver::class.java),
            PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE
        ))
        pending.send()
        val deadline = SystemClock.elapsedRealtime() + 8000
        do {
            instrumentation.waitForIdleSync()
            if (api.isRinging(settings.id)) return
            SystemClock.sleep(50)
        } while (SystemClock.elapsedRealtime() < deadline)
        error("No incoming call for ${settings.id}")
    }

    private fun registration(id: Long): PendingIntent? = PendingIntent.getBroadcast(
        context, id.toInt(), Intent(context, AlarmReceiver::class.java),
        PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE
    )

    @Test
    fun longScheduleReservesNearestSlotsAndAdvancesWithoutFlutter() {
        val owner = "window-test"
        val start = System.currentTimeMillis() + 600_000L
        val slots = (0L until 6L).map { index ->
            val alarm = call(812001L + index, start + index * 86_400_000L)
            alarm.copy(notificationSettings = alarm.notificationSettings.copy(
                androidNoteId = owner, androidUseCallStyle = false, androidNotificationOnly = true
            ))
        }
        fun registered() = slots.filter { registration(it.id) != null }.map { it.id }
        try {
            // Deliberately insert the nearest last, as can happen after snooze or retry.
            for (slot in slots.reversed()) command { api.setAlarm(slot, it) }
            assertEquals(slots.take(3).map { it.id }, registered())
            val saved = runBlocking { AlarmStorage(context).getSavedAlarms() }
            assertEquals(slots.size, saved.count { it.notificationSettings.androidNoteId == owner })
            requireNotNull(registration(slots[0].id)).send()
            val deadline = SystemClock.elapsedRealtime() + 8000L
            while (registration(slots[3].id) == null && SystemClock.elapsedRealtime() < deadline) {
                SystemClock.sleep(50)
            }
            assertTrue(registration(slots[3].id) != null)
            command { api.stopAlarm(slots[1].id, it) }
            assertTrue(registration(slots[4].id) != null)
            assertTrue(registration(slots[5].id) == null)
        } finally {
            for (slot in slots) command { api.stopAlarm(slot.id, it) }
            context.getSystemService(android.app.NotificationManager::class.java)
                ?.cancel("note_reminders", slots.first().id.toInt())
        }
    }

    @Test
    fun refreshingAndSilencingOneCallDoesNotSwallowTheNext() {
        val time = System.currentTimeMillis() + 600_000L
        val first = call(811001L, time)
        val second = call(811002L, time + 60_000L)
        try {
            deliver(first)
            val manager = requireNotNull(context.getSystemService(AlarmManager::class.java))
            if (Build.VERSION.SDK_INT < 31 || manager.canScheduleExactAlarms()) {
                assertTrue(manager.nextAlarmClock != null)
            }
            command { api.setAlarm(first, it) }
            assertTrue(api.isRinging(first.id))
            instrumentation.runOnMainSync {
                assertTrue(AlarmService.instance!!.silenceRingingAlarm(first.id.toInt()))
            }
            deliver(second)
            assertEquals(listOf(second.id.toInt()), AlarmService.ringingAlarmIds)
        } finally {
            command { api.stopAlarm(second.id, it) }
            command { api.stopAlarm(first.id, it) }
        }
    }
}
