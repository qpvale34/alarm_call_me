package com.notecaller.app

import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import com.gdelataillade.alarm.alarm.AlarmService
import com.gdelataillade.alarm.alarm.R as AlarmResources
import com.gdelataillade.alarm.models.NotificationSettings
import com.gdelataillade.alarm.services.NotificationHandler
import com.gdelataillade.alarm.services.NotificationLocale

/**
 * App-level notification controls.
 *
 * Visible ringing notifications are created exclusively by alarm's foreground
 * service. Once the call screen has focus, this manager updates the same
 * notification ID and channel without asking Android to alert again.
 */
class NativeCallNotificationManager(private val context: Context) {
    companion object {
        private const val RETIRED_NOTIFICATION_ID_OFFSET = 700000000
    }

    private val notificationManager =
        context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

    fun cleanupLegacyIncomingCall(alarmId: Int) {
        notificationManager.cancel(
            RETIRED_NOTIFICATION_ID_OFFSET + (kotlin.math.abs(alarmId) % 100000000)
        )
    }

    fun setCallUiVisible(args: Map<*, *>) {
        val alarmId = (args["alarmId"] as? Number)?.toInt() ?: return
        if (alarmId !in AlarmService.ringingAlarmIds) return
        val noteId = args["noteId"] as? String ?: return
        val strings = NotificationLocale.localizedContext(context)
        val title = (args["callerName"] as? String).orEmpty()
            .ifBlank { strings.getString(AlarmResources.string.note_call_default_title) }
        val body = (args["body"] as? String).orEmpty()
        val imagePath = args["contactImagePath"] as? String
        val fallbackIntent = context.packageManager
            .getLaunchIntentForPackage(context.packageName)
            ?: Intent(Intent.ACTION_MAIN).setPackage(context.packageName)
        val contentIntent = PendingIntent.getActivity(
            context,
            alarmId,
            fallbackIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val quietNotification = NotificationHandler(context).buildNotification(
            NotificationSettings(
                title = title,
                body = body,
                icon = "ic_notification_call",
                androidLargeIconPath = imagePath,
                androidNoteId = noteId,
                androidUseCallStyle = true,
            ),
            false,
            contentIntent,
            alarmId,
            true,
        )
        notificationManager.notify(alarmId, quietNotification)
    }

    fun canUseFullScreenIntent(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            notificationManager.canUseFullScreenIntent()
        } else {
            true
        }
    }

    fun openFullScreenIntentSettings() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            val intent = Intent(Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT).apply {
                data = Uri.parse("package:${context.packageName}")
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            context.startActivity(intent)
        }
    }
}
