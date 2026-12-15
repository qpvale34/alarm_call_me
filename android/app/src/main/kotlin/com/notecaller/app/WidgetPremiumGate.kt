package com.notecaller.app

import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.view.View
import android.widget.RemoteViews
import com.gdelataillade.alarm.services.NotificationLocale

/** Shared fail-closed premium check for both native widget providers. */
internal object WidgetPremiumGate {
    private const val KEY = "premium_unlocked"

    fun isUnlocked(context: Context): Boolean {
        val data = context.getSharedPreferences(
            WidgetItemRenderer.PREFS_NAME,
            Context.MODE_PRIVATE,
        ).all
        if (data[KEY] == true) return true
        val expiration = (data["premium_reward_expires_at"] as? String)?.toLongOrNull() ?: return false
        return expiration > System.currentTimeMillis()
    }

    fun lockedViews(context: Context, compact: Boolean = false): RemoteViews = RemoteViews(
        context.packageName,
        R.layout.locked_widget_layout,
    ).apply {
        val strings = NotificationLocale.localizedContext(context)
        setTextViewText(R.id.widget_premium_title, strings.getString(R.string.widget_premium_title))
        setTextViewText(R.id.widget_premium_message, strings.getString(R.string.widget_premium_message))
        setViewVisibility(R.id.widget_premium_title, if (compact) View.GONE else View.VISIBLE)
        setViewVisibility(R.id.widget_premium_message, if (compact) View.GONE else View.VISIBLE)
        setViewVisibility(R.id.widget_premium_compact, if (compact) View.VISIBLE else View.GONE)
        val intent = Intent(context, MainActivity::class.java).apply {
            action = Intent.ACTION_VIEW
            data = Uri.parse(if (compact) "notecaller://natural_note" else "notecaller://premium")
            setPackage(context.packageName)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        }
        setOnClickPendingIntent(
            R.id.widget_premium_locked,
            PendingIntent.getActivity(
                context,
                918273,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            ),
        )
    }

}
