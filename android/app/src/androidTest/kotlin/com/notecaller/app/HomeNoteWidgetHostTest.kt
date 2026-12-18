package com.notecaller.app

import android.appwidget.AppWidgetHost
import android.appwidget.AppWidgetHostView
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.os.ParcelFileDescriptor
import android.os.SystemClock
import android.widget.RemoteViews
import android.widget.TextView
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.assertTrue
import org.junit.Test

/** Exercise the Android service and the actual receiver, not just RemoteViews.apply(). */
class HomeNoteWidgetHostTest {
    @Test
    fun directBindAndLauncherUpdatesShowCurrentSnapshot() {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val context = instrumentation.targetContext
        val manager = AppWidgetManager.getInstance(context)
        val provider = ComponentName(context, HomeNoteWidgetProvider::class.java)
        val prefs = context.getSharedPreferences(WidgetItemRenderer.PREFS_NAME, Context.MODE_PRIVATE)
        val original = prefs.all
        val host = AppWidgetHost(context, 0x4e41)
        val id = host.allocateAppWidgetId()
        val options = Bundle().apply {
            putInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 340)
            putInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 340)
        }
        fun save(title: String) {
            val whenMs = System.currentTimeMillis() + 86_400_000
            val json = """{"active":[{"id":"host-note","title":"$title","alarmEpochMs":$whenMs}],"past":[]}"""
            check(prefs.edit().putString(WidgetItemRenderer.KEY_SNAPSHOT_V2, json).commit())
        }
        fun permission(command: String) {
            val fd = instrumentation.uiAutomation.executeShellCommand(
                "appwidget $command --package ${context.packageName}",
            )
            ParcelFileDescriptor.AutoCloseInputStream(fd).use { it.readBytes() }
        }
        var granted = false
        try {
            check(prefs.edit().putBoolean("premium_unlocked", true)
                .putString(PrivacyWidgetRedactor.KEY_MODE, PrivacyWidgetRedactor.FULL).commit())
            WidgetItemRenderer.setCurrentTab(context, "active")
            save("First")
            if (!manager.bindAppWidgetIdIfAllowed(id, provider, options)) {
                permission("grantbind")
                granted = true
                assertTrue("Android refused the test host binding",
                    manager.bindAppWidgetIdIfAllowed(id, provider, options))
            }
            lateinit var view: AppWidgetHostView
            instrumentation.runOnMainSync {
                host.startListening()
                view = host.createView(context, id, manager.getAppWidgetInfo(id))
            }
            fun awaitTitle(expected: String) {
                val deadline = SystemClock.elapsedRealtime() + 8000
                var actual: String? = null
                do {
                    instrumentation.runOnMainSync {
                        actual = view.findViewById<TextView>(R.id.widget_slot_0_title)?.text?.toString()
                    }
                    if (actual == expected) return
                    SystemClock.sleep(50)
                } while (SystemClock.elapsedRealtime() < deadline)
                error("Host expected $expected, got $actual, layout=${view.childCount}")
            }
            // The original notes widget binds directly, without a setup activity.
            assertTrue(checkNotNull(manager.getAppWidgetInfo(id)).configure == null)
            awaitTitle("First")
            save("Updated")
            context.sendBroadcast(Intent("miui.appwidget.action.APPWIDGET_UPDATE").apply {
                component = provider
                putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, id)
            })
            awaitTitle("Updated")
            // Reproduce a host reverting to initialLayout after the first delivery.
            manager.updateAppWidget(id, RemoteViews(context.packageName, R.layout.widget_initial))
            save("Latest")
            context.sendBroadcast(Intent(AppWidgetManager.ACTION_APPWIDGET_UPDATE).apply {
                component = provider
                putExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS, intArrayOf(id))
            })
            awaitTitle("Latest")
            // Resizing must also re-read the latest notes.
            manager.updateAppWidget(id, RemoteViews(context.packageName, R.layout.widget_initial))
            save("Resized")
            val resized = Bundle(options).apply {
                putInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 475)
            }
            manager.updateAppWidgetOptions(id, resized)
            awaitTitle("Resized")
        } finally {
            host.stopListening()
            host.deleteHost()
            if (granted) permission("revokebind")
            val editor = prefs.edit()
            for (key in listOf("premium_unlocked", PrivacyWidgetRedactor.KEY_MODE,
                WidgetItemRenderer.KEY_SNAPSHOT_V2, WidgetItemRenderer.KEY_WIDGET_TAB,
                WidgetItemRenderer.KEY_PAGE_ACTIVE, WidgetItemRenderer.KEY_PAGE_PAST)) {
                when (val previous = original[key]) {
                    is String -> editor.putString(key, previous)
                    is Boolean -> editor.putBoolean(key, previous)
                    is Int -> editor.putInt(key, previous)
                    else -> editor.remove(key)
                }
            }
            editor.commit()
        }
    }
}
