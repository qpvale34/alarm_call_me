package com.notecaller.app

import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.net.Uri
import android.os.Binder
import android.os.Build
import android.os.Parcel
import android.util.Log
import android.view.View
import android.widget.RemoteViews
import android.widget.RemoteViewsService
import com.gdelataillade.alarm.services.NotificationLocale
import androidx.annotation.RequiresApi
import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * Shared widget snapshot loader & pure-RemoteViews card renderer.
 *
 * The scrolling grid uses one lazy factory per widget.
 */
object WidgetItemRenderer {
    private const val TAG = "WidgetItemRenderer"
    const val PREFS_NAME = "HomeWidgetPreferences"
    const val KEY_SNAPSHOT_V2 = "widget_snapshot_v2"
    const val KEY_LEGACY_NOTES = "notes_list"
    const val KEY_WIDGET_TAB = "widget_tab"
    const val KEY_WIDGET_REVISION = "widget_revision"
    const val KEY_GRID_SLOT = "widget_grid_slot"
    const val KEY_KNOWN_WIDGET_IDS = "known_widget_ids"
    const val KEY_PAGE_ACTIVE = "widget_page_active"
    const val KEY_PAGE_PAST = "widget_page_past"
    const val MAX_WIDGET_ITEMS = 25
    const val FALLBACK_COMPACT_ITEMS = 10
    const val MAX_COLLECTION_PARCEL_BYTES = 96 * 1024
    const val INLINE_BUDGET_BYTES = 300 * 1024
    private const val MAX_RENDER_TITLE_CHARS = 120
    private const val MAX_RENDER_PREVIEW_CHARS = 140

    // home_widget and older app versions can store a different preference type.
    // A stale value must not abort rendering before click PendingIntents are attached.
    private fun stringPreference(prefs: SharedPreferences, key: String, fallback: String? = null): String? =
        prefs.all[key] as? String ?: fallback

    data class WidgetNoteItem(
        val id: String,
        val title: String,
        val contactName: String,
        val textPreview: String,
        val alarmTimeIso: String,
        val alarmEpochMs: Long,
        val isEnabled: Boolean,
        val isRepeating: Boolean,
        val isPinned: Boolean,
        val hasText: Boolean,
        val hasVoice: Boolean,
        val hasAudio: Boolean,
        val hasImage: Boolean,
        val hasVideo: Boolean,
        val hasLink: Boolean,
        val hasRingtone: Boolean,
        val hasCustomColor: Boolean = false,
        val accentColor: Int = 0,
        val textColor: Int = 0,
        val isNotification: Boolean = false,
        val titleColor: Int = if (hasCustomColor) textColor else 0,
    )

    data class Snapshot(
        val items: List<WidgetNoteItem>,
        val activeCount: Int,
        val pastCount: Int,
        val currentTab: String,
        val appLocale: String,
        val textPassed: String,
        val textUntitled: String,
        val textMediaNote: String,
        val revision: Long,
        val privacyMode: String = PrivacyWidgetRedactor.FULL,
    )

    private data class ParsedTabData(
        val items: List<WidgetNoteItem>,
        val activeCount: Int,
        val pastCount: Int,
    )

    fun normalizeTab(raw: String?): String = if (raw == "past") "past" else "active"

    fun setCurrentTab(context: Context, tab: String) {
        val normalized = normalizeTab(tab)
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        prefs.edit()
            .putString(KEY_WIDGET_TAB, normalized)
            .putInt(if (normalized == "past") KEY_PAGE_PAST else KEY_PAGE_ACTIVE, 0)
            .commit()
    }

    // SharedPreferences already updates its in-memory state on commit. A second
    // process-wide cache would mask the current values after a launcher refresh.
    fun getCurrentTab(widgetData: SharedPreferences): String =
        normalizeTab(stringPreference(widgetData, KEY_WIDGET_TAB, "active"))

    fun getCurrentPage(widgetData: SharedPreferences, tab: String): Int {
        val normalized = normalizeTab(tab)
        val key = if (normalized == "past") KEY_PAGE_PAST else KEY_PAGE_ACTIVE
        return ((widgetData.all[key] as? Number)?.toInt() ?: 0).coerceAtLeast(0)
    }

    fun setCurrentPage(context: Context, tab: String, page: Int) {
        val normalized = normalizeTab(tab)
        val clamped = page.coerceAtLeast(0)
        val key = if (normalized == "past") KEY_PAGE_PAST else KEY_PAGE_ACTIVE
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        prefs.edit().putInt(key, clamped).commit()
    }

    fun stepPage(context: Context, delta: Int, pageSize: Int) {
        val safePageSize = pageSize.coerceAtLeast(1)
        val snapshot = loadSnapshot(context)
        val totalItems = snapshot.items.size
        val totalPages = if (totalItems <= 0) 1 else ((totalItems + safePageSize - 1) / safePageSize)
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val current = getCurrentPage(prefs, snapshot.currentTab).coerceIn(0, totalPages - 1)
        val next = ((current + delta) % totalPages + totalPages) % totalPages
        setCurrentPage(context, snapshot.currentTab, next)
    }

    fun gridSlot(context: Context): Int = context
        .getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE).getInt(KEY_GRID_SLOT, 0)

    fun advanceGridSlot(context: Context): Int {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val next = (prefs.getInt(KEY_GRID_SLOT, 0) + 1) % 4
        prefs.edit().putInt(KEY_GRID_SLOT, next).commit()
        return next
    }

    fun knownWidgetIds(context: Context): IntArray {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val raw = stringPreference(prefs, KEY_KNOWN_WIDGET_IDS).orEmpty()
        if (raw.isBlank()) return IntArray(0)
        return raw.split(',')
            .mapNotNull { it.trim().toIntOrNull() }
            .filter { it > 0 }
            .distinct()
            .toIntArray()
    }

    fun rememberWidgetIds(context: Context, ids: IntArray) {
        val valid = ids.filter { it > 0 }
        if (valid.isEmpty()) return
        val existing = knownWidgetIds(context).toCollection(LinkedHashSet())
        val beforeSize = existing.size
        existing.addAll(valid)
        if (existing.size == beforeSize) return
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        prefs.edit().putString(KEY_KNOWN_WIDGET_IDS, existing.joinToString(",")).commit()
    }

    fun forgetWidgetIds(context: Context, ids: IntArray) {
        val toRemove = ids.filter { it > 0 }.toSet()
        if (toRemove.isEmpty()) return
        val existing = knownWidgetIds(context).toCollection(LinkedHashSet())
        if (!existing.removeAll(toRemove)) return
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val editor = prefs.edit()
        if (existing.isEmpty()) editor.remove(KEY_KNOWN_WIDGET_IDS)
        else editor.putString(KEY_KNOWN_WIDGET_IDS, existing.joinToString(","))
        editor.commit()
    }

    fun clearKnownWidgetIds(context: Context) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        if (prefs.contains(KEY_KNOWN_WIDGET_IDS)) {
            prefs.edit().remove(KEY_KNOWN_WIDGET_IDS).commit()
        }
    }

    fun saveSnapshot(context: Context, payload: Map<String, Any?>): Boolean {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val editor = prefs.edit()
        val mode = PrivacyWidgetRedactor.mode(prefs)
        (payload[KEY_SNAPSHOT_V2] as? String)?.let { raw ->
            val snapshotJson = PrivacyWidgetRedactor.redactV2(raw, mode)
            val newLocale = payload["app_locale"] as? String
            val snapshotChanged = snapshotJson != stringPreference(prefs, KEY_SNAPSHOT_V2)
            val localeChanged = newLocale != null && newLocale != stringPreference(prefs, "app_locale")
            if (snapshotChanged || localeChanged) {
                // Keep the number of bound RemoteViewsService factories bounded.
                // Re-publishing the same data should not reset the scroll position.
                editor.putInt(KEY_GRID_SLOT, (gridSlot(context) + 1) % 4)
            }
            if (snapshotJson == null) editor.remove(KEY_SNAPSHOT_V2)
            else editor.putString(KEY_SNAPSHOT_V2, snapshotJson)
        }
        (payload["app_locale"] as? String)?.let { editor.putString("app_locale", it) }
        (payload["text_passed"] as? String)?.let { editor.putString("text_passed", it) }
        (payload["text_untitled"] as? String)?.let { editor.putString("text_untitled", it) }
        (payload["text_media_note"] as? String)?.let { editor.putString("text_media_note", it) }
        if (mode == PrivacyWidgetRedactor.FULL) {
            (payload["title"] as? String)?.let { editor.putString("title", it) }
            (payload["content"] as? String)?.let { editor.putString("content", it) }
        } else {
            editor.remove("title").remove("content")
        }
        val revision = (payload[KEY_WIDGET_REVISION] as? Number)?.toLong() ?: System.currentTimeMillis()
        editor.putLong(KEY_WIDGET_REVISION, revision)
        if (!prefs.contains(KEY_WIDGET_TAB)) {
            editor.putString(KEY_WIDGET_TAB, "active")
        }
        // Remove legacy unbounded notes_list blob so SharedPreferences XML stays tiny (<15 KB).
        editor.remove(KEY_LEGACY_NOTES)
        return editor.commit()
    }

    fun savePrivacyMode(context: Context, mode: String): Boolean {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val prevMode = stringPreference(prefs, PrivacyWidgetRedactor.KEY_MODE)
        val editor = prefs.edit().putString(PrivacyWidgetRedactor.KEY_MODE, mode)
        if (prevMode != mode) {
            editor.putInt(KEY_GRID_SLOT, (gridSlot(context) + 1) % 4)
        }
        if (mode != PrivacyWidgetRedactor.FULL) {
            editor.remove("title").remove("content")
            val v2 = stringPreference(prefs, KEY_SNAPSHOT_V2)?.let {
                PrivacyWidgetRedactor.redactV2(it, mode)
            }
            val legacy = stringPreference(prefs, KEY_LEGACY_NOTES)?.let {
                PrivacyWidgetRedactor.redactLegacy(it, mode)
            }
            if (v2 == null) editor.remove(KEY_SNAPSHOT_V2)
            else editor.putString(KEY_SNAPSHOT_V2, v2)
            if (legacy == null) editor.remove(KEY_LEGACY_NOTES)
            else editor.putString(KEY_LEGACY_NOTES, legacy)
        }
        return editor.commit()
    }

    fun privacyMode(context: Context): String = PrivacyWidgetRedactor.mode(
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE),
    )

    fun loadSnapshot(context: Context, combined: Boolean = false): Snapshot {
        val widgetData = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val currentTab = if (combined) "all" else getCurrentTab(widgetData)
        val appLocale = stringPreference(widgetData, "app_locale", null)
            ?: NotificationLocale.languageCode(context)
        val textPassed = stringPreference(widgetData, "text_passed", defaultPassedText(appLocale))
            ?: defaultPassedText(appLocale)
        val textUntitled = stringPreference(widgetData, "text_untitled", defaultUntitledText(appLocale))
            ?: defaultUntitledText(appLocale)
        val textMediaNote = stringPreference(widgetData, "text_media_note", defaultMediaText(appLocale))
            ?: defaultMediaText(appLocale)
        val revision = try {
            widgetData.getLong(KEY_WIDGET_REVISION, 0L)
        } catch (_: ClassCastException) {
            0L
        }

        val mode = PrivacyWidgetRedactor.mode(widgetData)
        val parsed = if (mode == PrivacyWidgetRedactor.HIDDEN) {
            ParsedTabData(emptyList(), 0, 0)
        } else {
            loadTabData(widgetData, currentTab)
        }
        return Snapshot(
            items = if (mode == PrivacyWidgetRedactor.TITLE_ONLY) {
                parsed.items.map(PrivacyWidgetRedactor::redact)
            } else {
                parsed.items
            },
            activeCount = parsed.activeCount,
            pastCount = parsed.pastCount,
            currentTab = currentTab,
            appLocale = appLocale,
            textPassed = textPassed,
            textUntitled = textUntitled,
            textMediaNote = textMediaNote,
            revision = revision,
            privacyMode = mode,
        )
    }

    private fun loadTabData(widgetData: SharedPreferences, currentTab: String): ParsedTabData {
        val now = System.currentTimeMillis()
        val snapshotV2Json = stringPreference(widgetData, KEY_SNAPSHOT_V2)
        if (!snapshotV2Json.isNullOrBlank()) {
            try {
                return parseSnapshotV2(snapshotV2Json, currentTab, now)
            } catch (_: Exception) {
                Log.e(TAG, "Failed to parse widget_snapshot_v2 JSON")
            }
        }

        // Legacy fallback before first sync after upgrade.
        val legacyJson = stringPreference(widgetData, KEY_LEGACY_NOTES)
        return if (!legacyJson.isNullOrBlank()) {
            parseLegacyNotesList(legacyJson, currentTab, now)
        } else {
            ParsedTabData(emptyList(), 0, 0)
        }
    }

    private fun parseSnapshotV2(
        snapshotJson: String,
        currentTab: String,
        nowMs: Long,
    ): ParsedTabData {
        val root = JSONObject(snapshotJson)
        val rawActive = root.optJSONArray("active") ?: JSONArray()
        val rawPast = root.optJSONArray("past") ?: JSONArray()
        val isoParser = newIsoParser()

        val liveActive = ArrayList<WidgetNoteItem>(rawActive.length())
        val newlyExpired = ArrayList<WidgetNoteItem>()

        for (i in 0 until rawActive.length()) {
            val obj = rawActive.optJSONObject(i) ?: continue
            val item = parseItem(obj, isoParser) ?: continue
            val isExpiredOneOff = !item.isRepeating && item.alarmEpochMs > 0L && item.alarmEpochMs < nowMs
            if (isExpiredOneOff) {
                newlyExpired.add(item)
            } else if (item.isEnabled) {
                liveActive.add(item)
            }
        }

        val sortedActive = liveActive.sortedWith(activeComparator)

        val combinedPast = ArrayList<WidgetNoteItem>(newlyExpired.size + rawPast.length())
        val seenIds = HashSet<String>(newlyExpired.size + rawPast.length())
        for (expired in newlyExpired) {
            if (seenIds.add(expired.id)) {
                combinedPast.add(expired)
            }
        }
        for (i in 0 until rawPast.length()) {
            val obj = rawPast.optJSONObject(i) ?: continue
            val item = parseItem(obj, isoParser) ?: continue
            if (seenIds.add(item.id)) {
                combinedPast.add(item)
            }
        }
        val sortedPast = combinedPast.sortedWith(pastComparator)

        return ParsedTabData(
            items = when (currentTab) { "all" -> sortedActive + sortedPast; "active" -> sortedActive; else -> sortedPast },
            activeCount = sortedActive.size,
            pastCount = sortedPast.size,
        )
    }

    private fun parseLegacyNotesList(
        jsonString: String,
        currentTab: String,
        nowMs: Long,
    ): ParsedTabData {
        val allNotes = try {
            JSONArray(jsonString)
        } catch (_: Exception) {
            Log.e(TAG, "Failed to parse legacy notes JSON")
            return ParsedTabData(emptyList(), 0, 0)
        }

        val isoParser = newIsoParser()
        val activeList = ArrayList<WidgetNoteItem>()
        val pastList = ArrayList<WidgetNoteItem>()

        for (i in 0 until allNotes.length()) {
            val obj = allNotes.optJSONObject(i) ?: continue
            val item = parseItem(obj, isoParser) ?: continue
            val isPastByTime = item.alarmEpochMs > 0L && item.alarmEpochMs < nowMs
            val isActive = item.isEnabled && (item.isRepeating || !isPastByTime)
            if (isActive) {
                activeList.add(item)
            } else {
                pastList.add(item)
            }
        }

        val sortedActive = activeList.sortedWith(activeComparator)
        val sortedPast = pastList.sortedWith(pastComparator)

        return ParsedTabData(
            items = when (currentTab) { "all" -> sortedActive + sortedPast; "active" -> sortedActive; else -> sortedPast },
            activeCount = sortedActive.size,
            pastCount = sortedPast.size,
        )
    }

    private fun parseItem(obj: JSONObject, isoParser: SimpleDateFormat): WidgetNoteItem? {
        val alarmIso = obj.optString("alarmTime", "")
        var epochMs = obj.optLong("alarmEpochMs", -1L)
        if (epochMs <= 0L && alarmIso.isNotBlank()) {
            epochMs = parseIsoToEpochMs(alarmIso, isoParser)
        }
        if (epochMs <= 0L && alarmIso.isBlank()) {
            return null
        }

        val hasCustomColor = obj.optInt("hasCustomColor", 0) == 1
        val textColor = obj.optLong("textColor", 0L)
        val legacyTitleColor = if (hasCustomColor) textColor else 0L
        return WidgetNoteItem(
            id = obj.optString("id", ""),
            title = truncateText(obj.optString("title", "").trim(), MAX_RENDER_TITLE_CHARS),
            contactName = truncateText(obj.optString("contactName", "").trim(), MAX_RENDER_TITLE_CHARS),
            textPreview = truncateText(
                obj.optString("textPreview", "").replace("\n", " ").trim(),
                MAX_RENDER_PREVIEW_CHARS,
            ),
            alarmTimeIso = alarmIso,
            alarmEpochMs = epochMs,
            isEnabled = obj.optInt("isEnabled", 1) == 1,
            isRepeating = obj.optInt("isRepeating", 0) == 1,
            isPinned = obj.optInt("isPinned", 0) == 1,
            hasText = obj.optInt("hasText", 0) == 1,
            hasVoice = obj.optInt("hasVoice", 0) == 1,
            hasAudio = obj.optInt("hasAudio", 0) == 1,
            hasImage = obj.optInt("hasImage", 0) == 1,
            hasVideo = obj.optInt("hasVideo", 0) == 1,
            hasLink = obj.optInt("hasLink", 0) == 1,
            hasRingtone = obj.optInt("hasRingtone", 0) == 1,
            hasCustomColor = hasCustomColor,
            accentColor = obj.optLong("accentColor", 0L).toInt(),
            textColor = textColor.toInt(),
            titleColor = obj.optLong("titleColor", legacyTitleColor).toInt(),
            isNotification = obj.optString("deliveryMode") == "notification",
        )
    }

    private val activeComparator = Comparator<WidgetNoteItem> { a, b ->
        if (a.isPinned != b.isPinned) {
            if (a.isPinned) -1 else 1
        } else {
            a.alarmEpochMs.compareTo(b.alarmEpochMs)
        }
    }

    private val pastComparator = Comparator<WidgetNoteItem> { a, b ->
        if (a.isPinned != b.isPinned) {
            if (a.isPinned) -1 else 1
        } else {
            b.alarmEpochMs.compareTo(a.alarmEpochMs)
        }
    }

    fun computeStableItemId(
        item: WidgetNoteItem,
        currentTab: String,
        privacyMode: String = PrivacyWidgetRedactor.FULL,
        appLocale: String = "",
    ): Long {
        val signature = buildString(160) {
            append(currentTab)
            append('|')
            append(privacyMode)
            append('|')
            append(appLocale)
            append('|')
            append(item.id)
            append('|')
            append(item.title)
            append('|')
            append(item.contactName)
            append('|')
            append(item.textPreview)
            append('|')
            append(item.alarmEpochMs)
            append('|')
            append(if (item.isPinned) '1' else '0')
            append(if (item.isRepeating) '1' else '0')
            append(if (item.hasText) '1' else '0')
            append(if (item.hasVoice) '1' else '0')
            append(if (item.hasAudio) '1' else '0')
            append(if (item.hasImage) '1' else '0')
            append(if (item.hasVideo) '1' else '0')
            append(if (item.hasLink) '1' else '0')
            append(if (item.hasRingtone) '1' else '0')
            append(if (item.isNotification) '1' else '0')
            append('|')
            append(if (item.hasCustomColor) '1' else '0')
            append('|')
            append(item.accentColor)
            append('|')
            append(item.textColor)
            append('|')
            append(item.titleColor)
        }
        // FNV-1a 64-bit hash so every visual change generates a fresh stable ID.
        var hash = -0x340d631b7bdddcdbL
        for (i in signature.indices) {
            hash = hash xor signature[i].code.toLong()
            hash *= 0x100000001b3L
        }
        return hash
    }

    fun newDisplayFormatter(appLocale: String): SimpleDateFormat {
        val displayLocale = try {
            Locale(appLocale)
        } catch (_: Exception) {
            Locale.getDefault()
        }
        return SimpleDateFormat("dd MMM HH:mm", displayLocale)
    }

    fun newIsoParser(): SimpleDateFormat = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss", Locale.US)

    fun deliveryModeLabel(item: WidgetNoteItem, locale: String): String =
        if (item.isNotification) {
            when (locale) {
                "en" -> "Notification"
                else -> "Bildirim"
            }
        } else {
            when (locale) {
                "en" -> "Call"
                else -> "Arama"
            }
        }

    fun buildItemRemoteViews(
        context: Context,
        item: WidgetNoteItem,
        snapshot: Snapshot,
        displayFormatter: SimpleDateFormat,
        clickPendingIntent: PendingIntent? = null,
    ): RemoteViews {
        val views = RemoteViews(context.packageName, R.layout.widget_list_item)
        val titleOnly = snapshot.privacyMode == PrivacyWidgetRedactor.TITLE_ONLY
        try {
            val displayTitle = when {
                item.contactName.isNotEmpty() && item.title.isNotEmpty() &&
                    !item.title.equals(item.contactName, ignoreCase = true) ->
                    "${item.contactName} • ${item.title}"
                item.contactName.isNotEmpty() -> item.contactName
                item.title.isNotEmpty() -> item.title
                else -> snapshot.textUntitled
            }
            views.setTextViewText(R.id.widget_item_title, displayTitle)
            val past = snapshot.currentTab == "past"
            views.setTextColor(R.id.widget_item_title, when {
                past -> 0xFF78818D.toInt()
                item.titleColor != 0 -> item.titleColor
                else -> 0xFF1B2430.toInt()
            })
            views.setTextColor(R.id.widget_item_content, when {
                past -> 0xFF838C99.toInt()
                item.textColor != 0 -> item.textColor
                else -> 0xFF465261.toInt()
            })
            views.setTextViewText(
                R.id.widget_item_content,
                when {
                    titleOnly -> ""
                    item.textPreview.isEmpty() || item.textPreview == "null" -> snapshot.textMediaNote
                    else -> item.textPreview
                },
            )

            // Explicit visibilities on every row prevent icon ghosting.
            views.setViewVisibility(R.id.widget_item_content, if (titleOnly) View.GONE else View.VISIBLE)
            views.setViewVisibility(R.id.widget_icon_pin, if (!titleOnly && item.isPinned) View.VISIBLE else View.GONE)
            views.setViewVisibility(R.id.widget_icon_text, if (item.hasText) View.VISIBLE else View.GONE)
            views.setViewVisibility(R.id.widget_icon_voice, if (item.hasVoice) View.VISIBLE else View.GONE)
            views.setViewVisibility(R.id.widget_icon_music, if (item.hasAudio) View.VISIBLE else View.GONE)
            views.setViewVisibility(R.id.widget_icon_image, if (item.hasImage) View.VISIBLE else View.GONE)
            views.setViewVisibility(R.id.widget_icon_video, if (item.hasVideo) View.VISIBLE else View.GONE)
            views.setViewVisibility(R.id.widget_icon_link, if (item.hasLink) View.VISIBLE else View.GONE)
            views.setViewVisibility(R.id.widget_icon_ringtone, if (item.hasRingtone) View.VISIBLE else View.GONE)
            views.setViewVisibility(R.id.widget_icon_repeat, if (!titleOnly && item.isRepeating) View.VISIBLE else View.GONE)

            views.setImageViewResource(
                R.id.widget_icon_delivery,
                if (item.isNotification) R.drawable.widget_ic_notification else R.drawable.widget_ic_call,
            )
            views.setContentDescription(
                R.id.widget_icon_delivery,
                when {
                    titleOnly -> ""
                    snapshot.appLocale == "en" -> if (item.isNotification) "Notification reminder" else "Call reminder"
                    else -> if (item.isNotification) "Bildirim hatırlatması" else "Arama hatırlatması"
                },
            )
            views.setViewVisibility(R.id.widget_icon_delivery, if (titleOnly) View.GONE else View.VISIBLE)
            if (!titleOnly && item.alarmEpochMs > 0L) {
                val formattedTime = displayFormatter.format(Date(item.alarmEpochMs))
                if (snapshot.currentTab == "past") {
                    views.setTextViewText(
                        R.id.widget_item_date,
                        "${snapshot.textPassed} • $formattedTime",
                    )
                    views.setTextColor(R.id.widget_item_date, 0xFF718096.toInt())
                } else {
                    views.setTextViewText(R.id.widget_item_date, formattedTime)
                    views.setTextColor(
                        R.id.widget_item_date,
                        if (item.hasCustomColor && item.accentColor != 0) item.accentColor
                        else 0xFFF5A623.toInt(),
                    )
                }
            } else {
                views.setTextViewText(R.id.widget_item_date, "")
            }

            if (clickPendingIntent != null) {
                // Direct PendingIntent on inline cards (no PendingIntentTemplate / FLAG_MUTABLE quirks).
                views.setOnClickPendingIntent(R.id.widget_list_item_root, clickPendingIntent)
            } else {
                val fillInIntent = Intent().apply {
                    putExtra("note_id", item.id)
                    data = Uri.parse("notecaller://note/${item.id}")
                }
                views.setOnClickFillInIntent(R.id.widget_list_item_root, fillInIntent)
            }
        } catch (e: Exception) {
            Log.e(TAG, "Error building item RemoteViews: ${e.message}")
        }
        return views
    }

    @RequiresApi(Build.VERSION_CODES.S)
    fun buildRemoteCollectionItems(
        context: Context,
        snapshot: Snapshot,
        maxItems: Int = MAX_WIDGET_ITEMS,
        maxParcelBytes: Int = MAX_COLLECTION_PARCEL_BYTES,
    ): RemoteViews.RemoteCollectionItems {
        val displayFormatter = newDisplayFormatter(snapshot.appLocale)
        val builder = RemoteViews.RemoteCollectionItems.Builder()
            .setHasStableIds(true)
            .setViewTypeCount(1)

        val limit = minOf(snapshot.items.size, maxItems)
        var accumulatedBytes = 0
        var addedCount = 0
        for (index in 0 until limit) {
            val item = snapshot.items[index]
            val itemTab = if (index < snapshot.activeCount) "active" else "past"
            val itemViews = buildItemRemoteViews(
                context = context,
                item = item,
                snapshot = snapshot.copy(currentTab = itemTab),
                displayFormatter = displayFormatter,
            )
            val itemBytes = measureRemoteViewsBytes(itemViews)
            if (addedCount > 0 && accumulatedBytes + itemBytes > maxParcelBytes) {
                Log.w(
                    TAG,
                    "Capping widget RemoteCollectionItems at $addedCount items ($accumulatedBytes bytes)",
                )
                break
            }
            builder.addItem(
                computeStableItemId(item, itemTab, snapshot.privacyMode, snapshot.appLocale),
                itemViews,
            )
            accumulatedBytes += itemBytes
            addedCount++
        }
        return builder.build()
    }

    private fun measureRemoteViewsBytes(views: RemoteViews): Int {
        val parcel = Parcel.obtain()
        return try {
            views.writeToParcel(parcel, 0)
            parcel.dataSize()
        } catch (_: Throwable) {
            2048
        } finally {
            parcel.recycle()
        }
    }

    private fun parseIsoToEpochMs(alarmIso: String, isoParser: SimpleDateFormat): Long {
        return try {
            val trimmed = if (alarmIso.length > 19) alarmIso.substring(0, 19) else alarmIso
            isoParser.parse(trimmed)?.time ?: -1L
        } catch (_: Exception) {
            -1L
        }
    }

    private fun truncateText(value: String, maxChars: Int): String {
        if (value.length <= maxChars) return value
        return value.substring(0, maxChars - 1).trimEnd() + "…"
    }

    private fun defaultPassedText(locale: String): String = when (locale) {
        "en" -> "Passed"
        else -> "Geçti"
    }

    private fun defaultUntitledText(locale: String): String = when (locale) {
        "en" -> "Untitled"
        else -> "Başlıksız"
    }

    private fun defaultMediaText(locale: String): String = when (locale) {
        "en" -> "Media Note"
        else -> "Medya Notu"
    }
}

// Opt-in diagnostics for the disposable launcher test. Never log note data.
internal inline fun traceWidgetFlow(message: () -> String) {
    if (Log.isLoggable("WidgetFlow", Log.DEBUG)) {
        Log.println(Log.DEBUG, "WidgetFlow", message())
    }
}

class WidgetRemoteViewsService : RemoteViewsService() {
    override fun onGetViewFactory(intent: Intent): RemoteViewsFactory {
        return WidgetRemoteViewsFactory(this.applicationContext)
    }
}

class WidgetRemoteViewsFactory(private val context: Context) : RemoteViewsService.RemoteViewsFactory {
    companion object {
        private const val TAG = "WidgetFactory"
    }

    @Volatile
    private var snapshot: WidgetItemRenderer.Snapshot = WidgetItemRenderer.Snapshot(
        items = emptyList(),
        activeCount = 0,
        pastCount = 0,
        currentTab = "active",
        appLocale = "tr",
        textPassed = "Geçti",
        textUntitled = "Başlıksız",
        textMediaNote = "Medya Notu",
        revision = 0L,
    )

    @Volatile
    private var lastLoadedRawSnapshot: String? = null

    @Volatile
    private var lastLoadedUnlocked: Boolean = false

    private val preferences = context.getSharedPreferences(WidgetItemRenderer.PREFS_NAME, Context.MODE_PRIVATE)

    @Synchronized
    private fun reloadSnapshot(source: String) {
        val identity = Binder.clearCallingIdentity()
        try {
            val freshPrefs = context.getSharedPreferences(WidgetItemRenderer.PREFS_NAME, Context.MODE_PRIVATE)
            val unlocked = WidgetPremiumGate.isUnlocked(context)
            val raw = freshPrefs.getString(WidgetItemRenderer.KEY_SNAPSHOT_V2, null)
            snapshot = if (unlocked) {
                WidgetItemRenderer.loadSnapshot(context, combined = true)
            } else {
                snapshot.copy(items = emptyList())
            }
            lastLoadedUnlocked = unlocked
            lastLoadedRawSnapshot = raw
            traceWidgetFlow { "W6 $source rev=${snapshot.revision} count=${snapshot.items.size}" }
        } catch (e: Exception) {
            snapshot = snapshot.copy(items = emptyList())
            Log.e(TAG, "Error in reloadSnapshot: ${e.message}")
        } finally {
            Binder.restoreCallingIdentity(identity)
        }
    }

    override fun onCreate() {
        reloadSnapshot("create")
    }

    override fun onDataSetChanged() {
        reloadSnapshot("changed")
    }

    override fun onDestroy() {
        snapshot = snapshot.copy(items = emptyList())
    }

    private fun currentSnapshot(): WidgetItemRenderer.Snapshot {
        // Android can reuse an already-created factory when a slot cycles back.
        val identity = Binder.clearCallingIdentity()
        val revision: Long
        val rawSnapshot: String?
        val unlocked: Boolean
        try {
            revision = try {
                preferences.getLong(WidgetItemRenderer.KEY_WIDGET_REVISION, 0L)
            } catch (_: ClassCastException) {
                0L
            }
            rawSnapshot = preferences.getString(WidgetItemRenderer.KEY_SNAPSHOT_V2, null)
            unlocked = WidgetPremiumGate.isUnlocked(context)
        } finally {
            Binder.restoreCallingIdentity(identity)
        }
        if (snapshot.revision != revision || rawSnapshot != lastLoadedRawSnapshot || unlocked != lastLoadedUnlocked) {
            reloadSnapshot("revision")
        }
        val mode = WidgetItemRenderer.privacyMode(context)
        val cached = snapshot
        return when {
            mode == cached.privacyMode -> cached
            mode == PrivacyWidgetRedactor.HIDDEN -> cached.copy(
                items = emptyList(), activeCount = 0, pastCount = 0, privacyMode = mode,
            )
            mode == PrivacyWidgetRedactor.TITLE_ONLY -> cached.copy(
                items = cached.items.map(PrivacyWidgetRedactor::redact), privacyMode = mode,
            )
            else -> cached
        }
    }

    override fun getCount(): Int = currentSnapshot().items.size

    override fun getViewAt(position: Int): RemoteViews {
        val currentSnapshot = currentSnapshot()
        if (position < 0 || position >= currentSnapshot.items.size) {
            return RemoteViews(context.packageName, R.layout.widget_list_item)
        }
        if (position == 0) traceWidgetFlow { "W7 first cell rev=${currentSnapshot.revision}" }
        val displayFormatter = WidgetItemRenderer.newDisplayFormatter(currentSnapshot.appLocale)
        return WidgetItemRenderer.buildItemRemoteViews(
            context = context,
            item = currentSnapshot.items[position],
            snapshot = currentSnapshot.copy(currentTab = if (position < currentSnapshot.activeCount) "active" else "past"),
            displayFormatter = displayFormatter,
        )
    }

    override fun getLoadingView(): RemoteViews? = null

    override fun getViewTypeCount(): Int = 1

    override fun getItemId(position: Int): Long {
        val snap = currentSnapshot()
        if (position < 0 || position >= snap.items.size) {
            return position.toLong()
        }
        val itemTab = if (position < snap.activeCount) "active" else "past"
        return WidgetItemRenderer.computeStableItemId(
            snap.items[position],
            itemTab,
            snap.privacyMode,
            snap.appLocale,
        )
    }

    override fun hasStableIds(): Boolean = true
}
