package com.notecaller.app

import android.content.Context
import android.content.ContextWrapper
import android.content.SharedPreferences
import android.view.View
import android.widget.TextView
import androidx.test.platform.app.InstrumentationRegistry
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class WidgetPrivacyRenderingTest {
    @Test
    fun titleOnlyRedactsLegacySnapshotAndRendersOnlyTheTitle() = withWidgetPreferences { context, prefs ->
        val legacyNotes = JSONArray().put(note()).put(note().put("isEnabled", 0))
        prefs.edit().putString(WidgetItemRenderer.KEY_LEGACY_NOTES, legacyNotes.toString())
            .putString(PrivacyWidgetRedactor.KEY_MODE, PrivacyWidgetRedactor.TITLE_ONLY)
            .putString("app_locale", "en")
            .commit()

        val snapshot = WidgetItemRenderer.loadSnapshot(context)
        val item = snapshot.items.single()
        assertEquals("Public title", item.title)
        assertEquals("", item.contactName)
        assertEquals("", item.textPreview)
        assertFalse(item.hasVoice)
        assertFalse(item.hasText)
        assertFalse(item.isNotification)

        val provider = HomeNoteWidgetProvider()
        val views = provider.buildWidgetRemoteViews(
            context, 42, intArrayOf(42), snapshot, prefs,
            WidgetItemRenderer.newDisplayFormatter("en"), 1,
        )
        val fallback = provider.buildFallbackRemoteViews(context, 42)
        val legacy = WidgetItemRenderer.buildItemRemoteViews(
            context, item, snapshot, WidgetItemRenderer.newDisplayFormatter("en"),
        )
        InstrumentationRegistry.getInstrumentation().runOnMainSync {
            val root = views.apply(context, null)
            assertEquals("Public title", root.findViewById<TextView>(R.id.widget_slot_0_title).text.toString())
            assertEquals(View.GONE, root.findViewById<View>(R.id.widget_slot_0_content).visibility)
            val fallbackRoot = fallback.apply(context, null)
            assertEquals(
                "Public title",
                fallbackRoot.findViewById<TextView>(R.id.widget_initial_status).text.toString(),
            )
            assertEquals(View.GONE, fallbackRoot.findViewById<View>(R.id.widget_recovery_preview).visibility)
            val legacyRoot = legacy.apply(context, null)
            assertEquals(View.GONE, legacyRoot.findViewById<View>(R.id.widget_item_content).visibility)
            assertEquals("", legacyRoot.findViewById<TextView>(R.id.widget_item_date).text.toString())
        }
    }

    @Test
    fun switchingToHiddenScrubsOldPayloadsAndSuppressesSubsequentStaleWrites() =
        withWidgetPreferences { context, prefs ->
            val raw = snapshotPayload()
            prefs.edit()
                .putString(WidgetItemRenderer.KEY_SNAPSHOT_V2, raw)
                .putString(WidgetItemRenderer.KEY_LEGACY_NOTES, JSONArray().put(note()).toString())
                .putString("title", "Private old header")
                .putString("content", "Private old body")
                .putString("app_locale", "en")
                .commit()
            assertEquals("Private body", WidgetItemRenderer.loadSnapshot(context).items.single().textPreview)

            assertTrue(WidgetItemRenderer.savePrivacyMode(context, PrivacyWidgetRedactor.TITLE_ONLY))
            val redactedV2 = prefs.getString(WidgetItemRenderer.KEY_SNAPSHOT_V2, "").orEmpty()
            val redactedLegacy = prefs.getString(WidgetItemRenderer.KEY_LEGACY_NOTES, "").orEmpty()
            assertTrue(redactedV2.contains("Public title"))
            assertTrue(redactedLegacy.contains("Public title"))
            assertFalse(redactedV2.contains("Private"))
            assertFalse(redactedLegacy.contains("Private"))
            assertFalse(prefs.contains("title"))
            assertFalse(prefs.contains("content"))

            assertTrue(WidgetItemRenderer.savePrivacyMode(context, PrivacyWidgetRedactor.HIDDEN))
            assertTrue(WidgetItemRenderer.saveSnapshot(context, mapOf(
                WidgetItemRenderer.KEY_SNAPSHOT_V2 to raw,
                "title" to "Private old header",
                "content" to "Private old body",
            )))
            assertFalse(prefs.contains(WidgetItemRenderer.KEY_SNAPSHOT_V2))
            assertFalse(prefs.contains(WidgetItemRenderer.KEY_LEGACY_NOTES))
            assertFalse(prefs.contains("title"))
            assertFalse(prefs.contains("content"))

            // Emulate a legacy writer that updates app-private prefs without the native channel.
            prefs.edit().putString(WidgetItemRenderer.KEY_SNAPSHOT_V2, raw).commit()
            val hidden = WidgetItemRenderer.loadSnapshot(context)
            assertTrue(hidden.items.isEmpty())
            assertEquals(0, hidden.activeCount)
            assertEquals(0, hidden.pastCount)

            val fallback = HomeNoteWidgetProvider().buildFallbackRemoteViews(context, 42)
            InstrumentationRegistry.getInstrumentation().runOnMainSync {
                val view = fallback.apply(context, null)
                assertEquals("Notes hidden", view.findViewById<TextView>(R.id.widget_initial_status).text.toString())
                assertEquals("", view.findViewById<TextView>(R.id.widget_recovery_preview).text.toString())
            }
        }

    private fun note(): JSONObject = JSONObject()
        .put("id", "test-note")
        .put("title", "Public title")
        .put("contactName", "Private contact")
        .put("textPreview", "Private body")
        .put("alarmEpochMs", System.currentTimeMillis() + 86_400_000)
        .put("isEnabled", 1)
        .put("hasText", 1)
        .put("hasVoice", 1)
        .put("deliveryMode", "notification")

    private fun snapshotPayload(): String = JSONObject()
        .put("v", 2)
        .put("active", JSONArray().put(note()))
        .put("past", JSONArray().put(note()))
        .toString()

    private fun withWidgetPreferences(block: (Context, SharedPreferences) -> Unit) {
        val base = InstrumentationRegistry.getInstrumentation().targetContext
        val prefs = base.getSharedPreferences("widget_privacy_rendering_test", Context.MODE_PRIVATE)
        val context = object : ContextWrapper(base) {
            override fun getSharedPreferences(name: String, mode: Int): SharedPreferences =
                if (name == WidgetItemRenderer.PREFS_NAME) prefs
                else super.getSharedPreferences(name, mode)
        }
        prefs.edit().clear().commit()
        try {
            block(context, prefs)
        } finally {
            prefs.edit().clear().commit()
        }
    }
}
