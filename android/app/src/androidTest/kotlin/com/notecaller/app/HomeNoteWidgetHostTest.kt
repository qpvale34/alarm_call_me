package com.notecaller.app

import android.appwidget.AppWidgetHost
import android.appwidget.AppWidgetHostView
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.os.ParcelFileDescriptor
import android.os.SystemClock
import android.view.View
import android.widget.GridView
import android.widget.RemoteViews
import android.widget.TextView
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test

/** Exercise the Android service and the actual receiver, not just RemoteViews.apply(). */
class HomeNoteWidgetHostTest {
    @Test
    fun firstBindAndLateLauncherResetShowCurrentSnapshot() {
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
            check(prefs.edit().putBoolean("premium_unlocked", false)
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
            fun firstTitle(root: View): String? {
                if (root.id == R.id.widget_item_title && root is TextView) return root.text.toString()
                if (root is android.view.ViewGroup) {
                    for (i in 0 until root.childCount) {
                        firstTitle(root.getChildAt(i))?.let { return it }
                    }
                }
                return null
            }
            // This host lives outside an Activity. Drive a layout pass for
            // every update, including the transition to an empty collection.
            fun layoutHost() {
                val size = (340 * context.resources.displayMetrics.density).toInt()
                val spec = View.MeasureSpec.makeMeasureSpec(size, View.MeasureSpec.EXACTLY)
                view.measure(spec, spec)
                view.layout(0, 0, size, size)
            }
            fun awaitTitle(expected: String) {
                val deadline = SystemClock.elapsedRealtime() + 8000
                var actual: String? = null
                do {
                    instrumentation.runOnMainSync {
                        layoutHost()
                        actual = firstTitle(view)
                    }
                    if (actual == expected) return
                    SystemClock.sleep(50)
                } while (SystemClock.elapsedRealtime() < deadline)
                error("Host expected $expected, got $actual, layout=${view.childCount}")
            }
            val setup = checkNotNull(manager.getAppWidgetInfo(id)).configure
            assertTrue("Missing first-placement activity",
                setup == ComponentName(context, HomeWidgetSetupActivity::class.java))
            val placement = Intent(AppWidgetManager.ACTION_APPWIDGET_CONFIGURE).apply {
                component = setup
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, id)
            }
            context.startActivity(placement)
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
            awaitTitle("Latest")
            // The foreground placement hook also works without another update broadcast.
            instrumentation.waitForIdleSync()
            manager.updateAppWidget(id, RemoteViews(context.packageName, R.layout.widget_initial))
            save("Placed")
            context.startActivity(placement)
            awaitTitle("Placed")
            // Placement itself must recover even if there is no more broadcast.
            manager.updateAppWidget(id, RemoteViews(context.packageName, R.layout.widget_initial))
            save("Rebound")
            awaitTitle("Rebound")
            save("Resized")
            manager.updateAppWidgetOptions(id, Bundle(options).apply {
                putInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 475)
            })
            awaitTitle("Resized")

            // A launcher may reapply the full RemoteViews without forwarding the
            // separate adapter invalidation. Keep the original host and grid alive.
            fun publishOnly(title: String, rev: Long) {
                val json = """{"active":[{"id":"live","title":"$title","alarmEpochMs":4102444800000}],"past":[]}"""
                check(WidgetItemRenderer.saveSnapshot(context, mapOf(
                    WidgetItemRenderer.KEY_SNAPSHOT_V2 to json,
                    WidgetItemRenderer.KEY_WIDGET_REVISION to rev,
                )))
                manager.updateAppWidget(id, HomeNoteWidgetProvider().scrollingGrid(context, id))
                awaitTitle(title)
            }
            publishOnly("Inserted", 1001)
            publishOnly("Edited", 1002)
            // More changes than adapter slots: a recycled factory must also
            // serve the newest revision, even if the row count stays the same.
            for (rev in 1003L..1006L) publishOnly("Edit $rev", rev)

            fun syncGrid(json: String, rev: Long) {
                val result = java.util.concurrent.CompletableFuture<Boolean>()
                HomeNoteWidgetProvider.saveSnapshotAndRefresh(context, mapOf(
                    WidgetItemRenderer.KEY_SNAPSHOT_V2 to json,
                    WidgetItemRenderer.KEY_WIDGET_REVISION to rev,
                )) { result.complete(it) }
                check(result.get(5, java.util.concurrent.TimeUnit.SECONDS))
            }
            syncGrid("""{"active":[],"past":[]}""", 1007)
            val emptyUntil = SystemClock.elapsedRealtime() + 8000
            var empty = false
            var state = ""
            do {
                instrumentation.runOnMainSync {
                    layoutHost()
                    val grid = view.findViewById<android.widget.GridView>(R.id.widget_notes_grid)
                    val count = grid?.adapter?.count
                    val visibility = view.findViewById<View>(R.id.widget_grid_empty)?.visibility
                    state = "count=$count, emptyVisibility=$visibility, gridVisibility=${grid?.visibility}"
                    empty = count == 0 && visibility == View.VISIBLE
                }
                if (!empty) SystemClock.sleep(50)
            } while (!empty && SystemClock.elapsedRealtime() < emptyUntil)
            assertTrue("Last deletion must show the empty state: $state", empty)
            syncGrid("""{"active":[],"past":[{"id":"hist","title":"History","alarmEpochMs":1000}]}""", 1008)
            awaitTitle("History")
            syncGrid("""{"active":[{"id":"new","title":"Live","alarmEpochMs":4102444800000}],"past":[{"id":"hist","title":"History","alarmEpochMs":1000}]}""", 1009)
            awaitTitle("Live")

            // Stale tabs and previous page limits must not hide notes.
            val active = org.json.JSONArray()
            for (index in 1..30) {
                active.put(org.json.JSONObject().put("id", "n$index").put("title", "Note $index")
                    .put("alarmEpochMs", System.currentTimeMillis() + 86400000L * index))
            }
            val past = org.json.JSONArray()
                .put(org.json.JSONObject().put("id", "recent").put("title", "Recent").put("alarmEpochMs", 2000L))
                .put(org.json.JSONObject().put("id", "pin").put("title", "Pinned").put("alarmEpochMs", 1000L).put("isPinned", 1))
            val raw = org.json.JSONObject().put("active", active).put("past", past)
            check(prefs.edit().putString(WidgetItemRenderer.KEY_SNAPSHOT_V2, raw.toString())
                .putString(WidgetItemRenderer.KEY_WIDGET_TAB, "past").commit())
            val factory = WidgetRemoteViewsFactory(context)
            factory.onCreate()
            try {
                check(factory.getCount() == 32)
                instrumentation.runOnMainSync {
                    fun titleAt(index: Int): TextView = factory.getViewAt(index)
                        .apply(context, null).findViewById(R.id.widget_item_title)
                    check(titleAt(0).text.toString() == "Note 1")
                    check(titleAt(29).text.toString() == "Note 30")
                    check(titleAt(30).text.toString() == "Pinned")
                    check(titleAt(31).text.toString() == "Recent")
                    check(titleAt(30).currentTextColor != titleAt(0).currentTextColor)
                }
            } finally {
                factory.onDestroy()
            }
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

    @Test
    fun scrollingGridDeliversInlineNotesWithoutServiceBinding() {
        assumeTrue(Build.VERSION.SDK_INT >= Build.VERSION_CODES.S)
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val context = instrumentation.targetContext
        val prefs = context.getSharedPreferences(WidgetItemRenderer.PREFS_NAME, Context.MODE_PRIVATE)
        val original = prefs.all
        val futureMs = System.currentTimeMillis() + 86_400_000L
        try {
            check(prefs.edit().putBoolean("premium_unlocked", false)
                .putString(PrivacyWidgetRedactor.KEY_MODE, PrivacyWidgetRedactor.FULL)
                .putString(WidgetItemRenderer.KEY_WIDGET_TAB, "active")
                .commit())
            val threeNotes = """{"active":[""" +
                """{"id":"n1","title":"Note 1","alarmEpochMs":$futureMs},""" +
                """{"id":"n2","title":"Note 2","alarmEpochMs":${futureMs + 60_000L}},""" +
                """{"id":"n3","title":"Note 3","alarmEpochMs":${futureMs + 120_000L}}""" +
                """],"past":[]}"""
            check(WidgetItemRenderer.saveSnapshot(context, mapOf(
                WidgetItemRenderer.KEY_SNAPSHOT_V2 to threeNotes,
                WidgetItemRenderer.KEY_WIDGET_REVISION to 2001L,
            )))
            val views3 = HomeNoteWidgetProvider().scrollingGrid(context, 99)
            instrumentation.runOnMainSync {
                val parent = AppWidgetHostView(context)
                val applied = views3.apply(context, parent)
                val grid = applied.findViewById<GridView>(R.id.widget_notes_grid)
                assertEquals(3, grid.adapter?.count)
            }

            val fourNotes = """{"active":[""" +
                """{"id":"n1","title":"Note 1","alarmEpochMs":$futureMs},""" +
                """{"id":"n2","title":"Note 2","alarmEpochMs":${futureMs + 60_000L}},""" +
                """{"id":"n3","title":"Note 3","alarmEpochMs":${futureMs + 120_000L}},""" +
                """{"id":"n4","title":"Note 4","alarmEpochMs":${futureMs + 180_000L}}""" +
                """],"past":[]}"""
            check(WidgetItemRenderer.saveSnapshot(context, mapOf(
                WidgetItemRenderer.KEY_SNAPSHOT_V2 to fourNotes,
                WidgetItemRenderer.KEY_WIDGET_REVISION to 2002L,
            )))
            val views4 = HomeNoteWidgetProvider().scrollingGrid(context, 99)
            instrumentation.runOnMainSync {
                val parent = AppWidgetHostView(context)
                val applied = views4.apply(context, parent)
                val grid = applied.findViewById<GridView>(R.id.widget_notes_grid)
                assertEquals(4, grid.adapter?.count)
                val row4 = grid.adapter?.getView(3, null, grid)
                assertEquals("Note 4", row4?.findViewById<TextView>(R.id.widget_item_title)?.text?.toString())
            }
            assertTrue(views3.layoutId != views4.layoutId)
            val hostView = AppWidgetHostView(context)
            lateinit var firstGrid: GridView
            instrumentation.runOnMainSync {
                hostView.updateAppWidget(views3)
                firstGrid = hostView.findViewById(R.id.widget_notes_grid)
            }
            assertEquals(3, firstGrid.adapter?.count)
            lateinit var secondGrid: GridView
            instrumentation.runOnMainSync {
                hostView.updateAppWidget(views4)
                secondGrid = hostView.findViewById(R.id.widget_notes_grid)
            }
            assertTrue(secondGrid !== firstGrid)
            assertEquals(4, secondGrid.adapter?.count)
            val row4 = secondGrid.adapter?.getView(3, null, secondGrid)
            assertEquals("Note 4", row4?.findViewById<TextView>(R.id.widget_item_title)?.text?.toString())
            val sampleItem = WidgetItemRenderer.WidgetNoteItem(
                id = "n4",
                title = "Note 4",
                contactName = "",
                textPreview = "",
                alarmTimeIso = "",
                alarmEpochMs = futureMs + 180_000L,
                isEnabled = true,
                isRepeating = false,
                isPinned = false,
                hasText = false,
                hasVoice = false,
                hasAudio = false,
                hasImage = false,
                hasVideo = false,
                hasLink = false,
                hasRingtone = false,
            )
            assertTrue(
                WidgetItemRenderer.computeStableItemId(sampleItem, "active") !=
                    WidgetItemRenderer.computeStableItemId(sampleItem, "past"),
            )
            assertTrue(
                WidgetItemRenderer.computeStableItemId(sampleItem, "active") !=
                    WidgetItemRenderer.computeStableItemId(
                        sampleItem.copy(hasCustomColor = true, accentColor = 0xFF112233.toInt()),
                        "active",
                    ),
            )
            val (fallbackViews, fallbackInline) = HomeNoteWidgetProvider()
                .buildScrollingGrid(context, 99, allowInline = false)
            assertTrue(!fallbackInline)
            instrumentation.runOnMainSync {
                val parent = AppWidgetHostView(context)
                val applied = fallbackViews.apply(context, parent)
                val grid = applied.findViewById<GridView>(R.id.widget_notes_grid)
                assertTrue(grid.adapter == null || grid.adapter.count == 0)
            }
            val layoutIds = listOf(
                R.layout.widget_scroll_grid,
                R.layout.widget_scroll_grid_alt1,
                R.layout.widget_scroll_grid_alt2,
                R.layout.widget_scroll_grid_alt3,
            )
            assertEquals(4, layoutIds.toSet().size)
            instrumentation.runOnMainSync {
                val parent = AppWidgetHostView(context)
                for (layoutId in layoutIds) {
                    val inflated = android.widget.RemoteViews(context.packageName, layoutId).apply(context, parent)
                    assertTrue(inflated.findViewById<GridView>(R.id.widget_notes_grid) != null)
                    assertTrue(inflated.findViewById<TextView>(R.id.widget_grid_empty) != null)
                }
            }
            val slotBefore = WidgetItemRenderer.gridSlot(context)
            val slotAdvanced = WidgetItemRenderer.advanceGridSlot(context)
            assertEquals((slotBefore + 1) % 4, slotAdvanced)
            val flushLatch = java.util.concurrent.CountDownLatch(1)
            HomeNoteWidgetProvider.saveSnapshotAndRefresh(
                context,
                mapOf(
                    WidgetItemRenderer.KEY_SNAPSHOT_V2 to fourNotes,
                    WidgetItemRenderer.KEY_WIDGET_REVISION to 2003L,
                ),
            ) {
                flushLatch.countDown()
            }
            assertTrue(flushLatch.await(5, java.util.concurrent.TimeUnit.SECONDS))
            HomeNoteWidgetProvider.flushIfDirtyOnAppBackground(context)
            val deadlineMs = System.currentTimeMillis() + 3_000L
            while (HomeNoteWidgetProvider.hasPendingBackgroundFlush() && System.currentTimeMillis() < deadlineMs) {
                Thread.sleep(50L)
            }
            assertTrue(!HomeNoteWidgetProvider.hasPendingBackgroundFlush())

            // 100 notes with 140-char textPreview must still fit inline; 301 must fall back.
            val preview140 = "p".repeat(140)
            fun buildNotesJson(count: Int): String {
                val items = org.json.JSONArray()
                for (index in 1..count) {
                    items.put(
                        org.json.JSONObject()
                            .put("id", "note-realistic-id-$index")
                            .put("title", "Note $index")
                            .put("textPreview", preview140)
                            .put("alarmEpochMs", futureMs + index * 60_000L),
                    )
                }
                return org.json.JSONObject().put("active", items).put("past", org.json.JSONArray()).toString()
            }
            check(WidgetItemRenderer.saveSnapshot(context, mapOf(
                WidgetItemRenderer.KEY_SNAPSHOT_V2 to buildNotesJson(100),
                WidgetItemRenderer.KEY_WIDGET_REVISION to 2004L,
            )))
            val (hundredViews, hundredInline) = HomeNoteWidgetProvider().buildScrollingGrid(context, 99)
            assertTrue(hundredInline)
            val snapshot100 = WidgetItemRenderer.loadSnapshot(context, combined = true)
            val formatter100 = WidgetItemRenderer.newDisplayFormatter(snapshot100.appLocale)
            val legacyBytes = snapshot100.items.sumOf { WidgetItemRenderer.measureRemoteViewsBytes(WidgetItemRenderer.buildItemRemoteViews(context, it, snapshot100.copy(currentTab = "active"), formatter100)).toLong() }
            android.util.Log.i("WidgetBudget", "100 rows separate=$legacyBytes combined=${WidgetItemRenderer.measureRemoteViewsBytes(hundredViews)} inline=$hundredInline")
            instrumentation.runOnMainSync {
                val parent = AppWidgetHostView(context)
                val applied = hundredViews.apply(context, parent)
                val grid = applied.findViewById<GridView>(R.id.widget_notes_grid)
                assertEquals(100, grid.adapter?.count)
                val lastRow = grid.adapter?.getView(99, null, grid)
                assertEquals("Note 100", lastRow?.findViewById<TextView>(R.id.widget_item_title)?.text?.toString())
            }
            check(WidgetItemRenderer.saveSnapshot(context, mapOf(
                WidgetItemRenderer.KEY_SNAPSHOT_V2 to buildNotesJson(301),
                WidgetItemRenderer.KEY_WIDGET_REVISION to 2005L,
            )))
            val (_, overCapInline) = HomeNoteWidgetProvider().buildScrollingGrid(context, 99)
            assertTrue(!overCapInline)
        } finally {
            val editor = prefs.edit()
            for (key in listOf("premium_unlocked", PrivacyWidgetRedactor.KEY_MODE,
                WidgetItemRenderer.KEY_SNAPSHOT_V2, WidgetItemRenderer.KEY_WIDGET_TAB,
                WidgetItemRenderer.KEY_WIDGET_REVISION, WidgetItemRenderer.KEY_GRID_SLOT,
                WidgetItemRenderer.KEY_KNOWN_WIDGET_IDS)) {
                when (val previous = original[key]) {
                    is String -> editor.putString(key, previous)
                    is Boolean -> editor.putBoolean(key, previous)
                    is Int -> editor.putInt(key, previous)
                    is Long -> editor.putLong(key, previous)
                    else -> editor.remove(key)
                }
            }
            editor.commit()
        }
    }
}
