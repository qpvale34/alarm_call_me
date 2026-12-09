package com.notecaller.app

import android.content.SharedPreferences
import org.json.JSONArray
import org.json.JSONObject

internal object PrivacyWidgetRedactor {
    const val KEY_MODE = "privacy_widget_mode"
    const val FULL = "full"
    const val TITLE_ONLY = "titleOnly"
    const val HIDDEN = "hidden"
    val modes = setOf(FULL, TITLE_ONLY, HIDDEN)

    fun mode(prefs: SharedPreferences): String {
        val saved = prefs.all[KEY_MODE] ?: return FULL
        return (saved as? String)?.takeIf { it in modes } ?: HIDDEN
    }

    fun redact(item: WidgetItemRenderer.WidgetNoteItem): WidgetItemRenderer.WidgetNoteItem =
        item.copy(
            contactName = "",
            textPreview = "",
            hasText = false,
            hasVoice = false,
            hasAudio = false,
            hasImage = false,
            hasVideo = false,
            hasLink = false,
            hasRingtone = false,
            hasCustomColor = false,
            accentColor = 0,
            textColor = 0,
            titleColor = 0,
            isNotification = false,
        )

    // Preserve the fields required for stable click actions, tab selection, and ordering.
    private val titleFields = listOf(
        "id", "title", "alarmTime", "alarmTimeIso", "alarmEpochMs",
        "isEnabled", "isRepeating", "isPinned",
    )

    private fun redactItems(items: JSONArray?): JSONArray {
        val result = JSONArray()
        if (items == null) return result
        for (index in 0 until items.length()) {
            val raw = items.optJSONObject(index) ?: continue
            val item = JSONObject()
            for (key in titleFields) {
                if (raw.has(key)) item.put(key, raw.get(key))
            }
            result.put(item)
        }
        return result
    }

    fun redactV2(json: String, mode: String): String? {
        if (mode == FULL) return json
        if (mode == HIDDEN) return null
        return runCatching {
            val root = JSONObject(json)
            JSONObject()
                .put("v", root.optInt("v", 2))
                .put("active", redactItems(root.optJSONArray("active")))
                .put("past", redactItems(root.optJSONArray("past")))
                .toString()
        }.getOrNull()
    }

    fun redactLegacy(json: String, mode: String): String? =
        if (mode == TITLE_ONLY) runCatching { redactItems(JSONArray(json)).toString() }.getOrNull()
        else null

    fun hiddenTitle(locale: String): String = when (locale) {
        "en" -> "Notes hidden"
        "ar" -> "الملاحظات مخفية"
        else -> "Notlar gizli"
    }

    fun hiddenSubtitle(locale: String): String = when (locale) {
        "en" -> "Tap to open NoteCaller"
        "ar" -> "اضغط لفتح NoteCaller"
        else -> "NoteCaller’ı açmak için dokunun"
    }
}
