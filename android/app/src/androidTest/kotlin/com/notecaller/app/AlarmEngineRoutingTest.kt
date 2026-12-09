package com.notecaller.app

import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.gdelataillade.alarm.alarm.AlarmPlugin
import io.flutter.embedding.engine.FlutterEngine
import org.junit.Assert.assertSame
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class AlarmEngineRoutingTest {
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
