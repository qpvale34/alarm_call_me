package com.notecaller.app

import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.gdelataillade.alarm.alarm.AlarmPlugin
import com.gdelataillade.alarm.models.AlarmSettings
import com.gdelataillade.alarm.models.NotificationSettings
import com.gdelataillade.alarm.models.VolumeSettings
import io.flutter.embedding.engine.FlutterEngine
import java.util.Date
import org.junit.Assert.assertFalse
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class AlarmEngineRoutingTest {
    @Test
    fun restoredNoteIgnoresLegacyKillWarningWithoutChangingOtherAlarms() {
        val settings = AlarmSettings(
            id = 77,
            dateTime = Date(),
            assetAudioPath = null,
            volumeSettings = VolumeSettings(null, null, emptyList(), false),
            notificationSettings = NotificationSettings("Call", "Body", androidNoteId = "note-77"),
            loopAudio = true,
            vibrate = true,
            warningNotificationOnKill = true,
            androidFullScreenIntent = true,
        )
        assertFalse(settings.requiresKillWarning)
        assertTrue(settings.copy(notificationSettings = NotificationSettings("Alarm", "Body")).requiresKillWarning)
    }

    @Test
    fun headlessEngineDoesNotTakeOverActivityAlarmEvents() {
        ActivityScenario.launch(MainActivity::class.java).use { scenario ->
            scenario.onActivity { activity ->
                val activityTrigger = requireNotNull(AlarmPlugin.alarmTriggerApi)
                val headlessEngine = FlutterEngine(activity.applicationContext)
                try {
                    check(headlessEngine.plugins.has(AlarmPlugin::class.java))
                    assertSame(activityTrigger, AlarmPlugin.alarmTriggerApi)
                } finally {
                    headlessEngine.destroy()
                }
                assertSame(activityTrigger, AlarmPlugin.alarmTriggerApi)
            }
        }
    }
}
