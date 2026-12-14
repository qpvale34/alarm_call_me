package com.notecaller.app

import android.app.LocaleManager
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProviderInfo
import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.os.LocaleList
import android.util.Log
import android.widget.RemoteViews
import com.gdelataillade.alarm.services.NotificationLocale

/** Runs in order with widget updates. The Flutter locale preference owns the choice. */
internal object AppLanguageController {
    fun sync(context: Context, language: String) {
        if (language != NotificationLocale.languageCode(context)) return
        if (Build.VERSION.SDK_INT >= 33) {
            runCatching {
                val manager = context.getSystemService(LocaleManager::class.java) ?: return@runCatching
                val requested = LocaleList.forLanguageTags(language)
                if (manager.applicationLocales != requested) manager.applicationLocales = requested
            }.onFailure { Log.w("AppLanguage", "Could not set Android app language", it) }
        }
        runCatching { selectLauncher(context, language) }
            .onFailure { Log.w("AppLanguage", "Could not change launcher name", it) }
        runCatching {
            val manager = AppWidgetManager.getInstance(context)
            val quick = ComponentName(context, NaturalNoteWidgetProvider::class.java)
            val ids = manager.getAppWidgetIds(quick)
            if (ids.isNotEmpty()) NaturalNoteWidgetProvider().onUpdate(context, manager, ids)
            if (Build.VERSION.SDK_INT >= 35) {
                val prefs = context.getSharedPreferences("widget_previews", Context.MODE_PRIVATE)
                val version = context.packageManager.getPackageInfo(context.packageName, 0).lastUpdateTime
                val key = "$version:$language"
                if (prefs.getString("version", null) == key) return@runCatching
                val category = AppWidgetProviderInfo.WIDGET_CATEGORY_HOME_SCREEN
                val notes = ComponentName(context, HomeNoteWidgetProvider::class.java)
                val noteSet = manager.setWidgetPreview(notes, category, notesPreview(context, language))
                val quickSet = manager.setWidgetPreview(quick, category, NaturalNoteWidgetProvider.preview(context))
                if (noteSet && quickSet) prefs.edit().putString("version", key).apply()
            }
        }.onFailure { Log.w("AppLanguage", "Could not update widget language", it) }
    }

    internal fun selectLauncher(
        context: Context,
        language: String,
        systemLanguage: String = NotificationLocale.systemLocale(context).language,
    ) {
        val pm = context.packageManager
        val standard = ComponentName(context.packageName, "${context.packageName}.DefaultLauncher")
        val english = ComponentName(context.packageName, "${context.packageName}.EnglishLauncher")
        val turkish = ComponentName(context.packageName, "${context.packageName}.TurkishLauncher")
        // Leave the original icon in place when the system already labels it correctly.
        val show = when {
            systemLanguage == language -> standard
            language == "tr" -> turkish
            else -> english
        }
        val enabled = PackageManager.COMPONENT_ENABLED_STATE_ENABLED
        val disabled = PackageManager.COMPONENT_ENABLED_STATE_DISABLED
        val flags = PackageManager.DONT_KILL_APP
        val changes = listOf(show, standard, english, turkish).distinct().mapNotNull { entry ->
            val visible = when (val state = pm.getComponentEnabledSetting(entry)) {
                PackageManager.COMPONENT_ENABLED_STATE_DEFAULT -> entry == standard
                else -> state == enabled
            }
            if (visible == (entry == show)) null else entry to (if (entry == show) enabled else disabled)
        }
        if (changes.isEmpty()) return
        if (Build.VERSION.SDK_INT >= 33) {
            pm.setComponentEnabledSettings(changes.map { (entry, state) ->
                PackageManager.ComponentEnabledSetting(entry, state, flags)
            })
        } else {
            // Always make the new entry available before hiding the previous one.
            changes.forEach { (entry, state) -> pm.setComponentEnabledSetting(entry, state, flags) }
        }
    }

    internal fun notesPreview(context: Context, language: String): RemoteViews {
        val strings = NotificationLocale.localizedContext(context, language)
        return RemoteViews(context.packageName, R.layout.widget_preview).apply {
            fun label(view: Int, text: Int) = setTextViewText(view, strings.getString(text))
            label(R.id.widget_preview_action_note_label, R.string.widget_preview_action_note)
            label(R.id.widget_preview_action_voice_label, R.string.widget_preview_action_voice)
            label(R.id.widget_preview_action_image_label, R.string.widget_preview_action_image)
            label(R.id.widget_preview_action_link_label, R.string.widget_preview_action_link)
            label(R.id.widget_preview_tab_active_text, R.string.widget_preview_tab_active)
            label(R.id.widget_preview_tab_past_text, R.string.widget_preview_tab_past)
            label(R.id.widget_preview_item_1_title, R.string.widget_preview_item_1_title)
            label(R.id.widget_preview_item_1_content, R.string.widget_preview_item_1_content)
            label(R.id.widget_preview_item_2_title, R.string.widget_preview_item_2_title)
            label(R.id.widget_preview_item_2_content, R.string.widget_preview_item_2_content)
        }
    }
}
