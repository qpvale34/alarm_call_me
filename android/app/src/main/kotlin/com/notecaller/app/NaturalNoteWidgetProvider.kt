package com.notecaller.app

import android.content.ComponentName
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.widget.RemoteViews
import com.gdelataillade.alarm.services.NotificationLocale

/** Independent one-tap widget for the natural-language note surface. */
open class NaturalNoteWidgetProvider : AppWidgetProvider() {
    companion object {
        internal const val EXTRA_QUICK_NOTE = "com.notecaller.app.QUICK_NOTE_WIDGET"

        internal fun preview(context: Context): RemoteViews {
            val language = NotificationLocale.languageCode(context)
            val strings = NotificationLocale.localizedContext(context, language)
            return RemoteViews(context.packageName, R.layout.natural_note_widget_layout).apply {
                setImageViewResource(R.id.natural_note_widget_icon,
                    if (language == "en") R.drawable.quick_note_art_en else R.drawable.quick_note_art_tr)
                setContentDescription(R.id.natural_note_widget_icon,
                    strings.getString(R.string.natural_note_widget_label))
                setContentDescription(R.id.natural_note_widget_button,
                    strings.getString(R.string.natural_note_widget_description))
            }
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            AppWidgetManager.ACTION_APPWIDGET_UPDATE,
            AppWidgetManager.ACTION_APPWIDGET_OPTIONS_CHANGED,
            AppWidgetManager.ACTION_APPWIDGET_RESTORED,
            "android.appwidget.action.APPWIDGET_ENABLE_AND_UPDATE",
            "miui.appwidget.action.APPWIDGET_UPDATE",
            Intent.ACTION_MY_PACKAGE_REPLACED, Intent.ACTION_USER_UNLOCKED -> {
                val manager = AppWidgetManager.getInstance(context)
                val provider = ComponentName(context, javaClass)
                val ids = manager.getAppWidgetIds(provider).toMutableSet()
                fun include(id: Int) {
                    if (id > 0 && id !in ids && manager.getAppWidgetInfo(id)?.provider == provider) {
                        ids.add(id)
                    }
                }
                intent.getIntArrayExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS)?.forEach(::include)
                include(intent.getIntExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, AppWidgetManager.INVALID_APPWIDGET_ID))
                onUpdate(context, manager, ids.toIntArray())
            }
        }
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: Bundle,
    ) {
        onUpdate(context, appWidgetManager, intArrayOf(appWidgetId))
    }

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        ids.forEach { id ->
            if (!WidgetPremiumGate.isUnlocked(context)) {
                manager.updateAppWidget(id, WidgetPremiumGate.lockedViews(context, compact = true))
                return@forEach
            }
            val voice = this is QuickVoiceWidgetProvider
            val views = if (voice) QuickVoiceWidgetProvider.voicePreview(context) else preview(context)
            val open = HomeNoteWidgetProvider.buildActivityPendingIntent(
                context, 9100 + id, if (voice) "notecaller://quick_voice" else "notecaller://natural_note",
            )
            if (voice) views.setOnClickPendingIntent(R.id.quick_voice_widget_button, open)
            else views.setOnClickPendingIntent(R.id.natural_note_widget_button, open)
            manager.updateAppWidget(id, views)
        }
    }
}

class QuickVoiceWidgetProvider : NaturalNoteWidgetProvider() {
    companion object {
        fun voicePreview(context: Context): RemoteViews {
            val language = NotificationLocale.languageCode(context)
            val strings = NotificationLocale.localizedContext(context, language)
            return RemoteViews(context.packageName, R.layout.quick_voice_widget_layout).apply {
                setImageViewResource(R.id.quick_voice_widget_icon, if (language == "tr")
                    R.drawable.quick_voice_art_tr else R.drawable.quick_voice_art_en)
                setContentDescription(R.id.quick_voice_widget_icon, strings.getString(R.string.quick_voice_widget_label))
                setContentDescription(R.id.quick_voice_widget_button, strings.getString(R.string.quick_voice_widget_description))
            }
        }
    }
}
