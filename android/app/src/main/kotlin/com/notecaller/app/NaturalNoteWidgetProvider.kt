package com.notecaller.app

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.widget.RemoteViews
import com.gdelataillade.alarm.services.NotificationLocale

/** Independent one-tap widget for the natural-language note surface. */
class NaturalNoteWidgetProvider : AppWidgetProvider() {
    companion object {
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
            val views = preview(context)
            val intent = Intent(context, MainActivity::class.java).apply {
                action = Intent.ACTION_VIEW
                data = android.net.Uri.parse("notecaller://natural_note")
                setPackage(context.packageName)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            }
            views.setOnClickPendingIntent(
                R.id.natural_note_widget_button,
                PendingIntent.getActivity(
                    context,
                    9100 + id,
                    intent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
                ),
            )
            manager.updateAppWidget(id, views)
        }
    }
}
