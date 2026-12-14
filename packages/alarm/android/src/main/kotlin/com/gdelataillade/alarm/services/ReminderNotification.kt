package com.gdelataillade.alarm.services

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ContentResolver
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.AudioManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import com.gdelataillade.alarm.alarm.R
import com.gdelataillade.alarm.models.AlarmSettings
import java.io.IOException
import java.util.UUID

object ReminderNotification {
    private const val TAG = "note_reminders"
    private const val PREVIEW_TAG = "note_reminders_preview"
    private const val PREVIEW_ID = -1
    private const val PREVIEW_TIMEOUT_MILLIS = 10_000L
    private val previewHandler by lazy { Handler(Looper.getMainLooper()) }

    fun show(context: Context, alarm: AlarmSettings) {
        val settings = alarm.notificationSettings
        post(context, TAG, alarm.id, settings.title, settings.body, settings.androidNoteId)
    }

    fun preview(context: Context, title: String, body: String): Boolean =
        post(context, PREVIEW_TAG, PREVIEW_ID, title, body, timeoutMillis = PREVIEW_TIMEOUT_MILLIS)

    fun ensureCurrentChannel(context: Context): String? = ensureChannel(context, readConfig(context))

    fun build(context: Context, title: String, body: String): Notification {
        val config = readConfig(context)
        return build(context, title, body, config, config.channelId).build()
    }

    private fun post(
        context: Context,
        tag: String,
        id: Int,
        title: String,
        body: String,
        noteId: String? = null,
        timeoutMillis: Long = 0,
    ): Boolean {
        if (!NotificationManagerCompat.from(context).areNotificationsEnabled()) return false

        val config = readConfig(context)
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val channelId = ensureChannel(context, config)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && channelId != null) {
            val channel = manager.getNotificationChannel(channelId) ?: return false
            if (channel.importance == NotificationManager.IMPORTANCE_NONE) return false
        }

        val builder = build(context, title, body, config, channelId ?: TAG)
        if (timeoutMillis > 0) builder.setTimeoutAfter(timeoutMillis)
        context.packageManager.getLaunchIntentForPackage(context.packageName)?.let { launch ->
            noteId?.let {
                launch.action = Intent.ACTION_VIEW
                launch.data = Uri.Builder().scheme("notecaller").authority("note").appendPath(it).build()
            }
            val open = PendingIntent.getActivity(
                context, id, launch, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            builder.setContentIntent(open)
        }
        manager.notify(tag, id, builder.build())
        if (timeoutMillis > 0 && Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            previewHandler.removeCallbacksAndMessages(null)
            previewHandler.postDelayed({ manager.cancel(tag, id) }, timeoutMillis)
        }
        return true
    }

    private fun build(
        context: Context,
        title: String,
        body: String,
        config: Config,
        channelId: String,
    ): NotificationCompat.Builder {
        val strings = NotificationLocale.localizedContext(context)
        val genericTitle = strings.getString(R.string.note_reminder_generic_title)
        val genericBody = strings.getString(R.string.note_reminder_generic_body)
        val shownTitle = title.takeIf { config.showTitle && it.isNotBlank() } ?: genericTitle
        val shownBody = body.takeIf { config.showContent && it.isNotBlank() } ?: genericBody
        val builder = baseBuilder(context, channelId)
            .setContentTitle(shownTitle)
            .setContentText(shownBody)
            .setStyle(NotificationCompat.BigTextStyle().bigText(shownBody))
            .setVisibility(config.visibility)

        if (!config.lockScreenContent) {
            builder.setPublicVersion(
                baseBuilder(context, channelId)
                    .setContentTitle(genericTitle)
                    .setContentText(genericBody)
                    .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
                    .build(),
            )
        }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            val priority = if (config.headsUp) NotificationCompat.PRIORITY_HIGH else NotificationCompat.PRIORITY_DEFAULT
            builder.setPriority(priority)
                .setSound(config.sound, AudioManager.STREAM_NOTIFICATION)
                .setDefaults(if (config.vibration) Notification.DEFAULT_VIBRATE else 0)
        }
        return builder
    }

    private fun baseBuilder(context: Context, channelId: String) =
        NotificationCompat.Builder(context, channelId)
            .setSmallIcon(android.R.drawable.ic_popup_reminder)
            .setCategory(NotificationCompat.CATEGORY_REMINDER)
            .setAutoCancel(true)

    private fun ensureChannel(context: Context, config: Config): String? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return null

        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val channelId = config.channelId
        val name = NotificationLocale.localizedContext(context).getString(R.string.note_reminders_channel)
        val existingChannel = manager.getNotificationChannel(channelId)
        if (existingChannel == null) {
            val importance = if (config.headsUp) {
                NotificationManager.IMPORTANCE_HIGH
            } else {
                NotificationManager.IMPORTANCE_DEFAULT
            }
            val audioAttributes = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_NOTIFICATION)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build()
            val channel = NotificationChannel(channelId, name, importance).apply {
                setSound(config.sound, audioAttributes)
                enableVibration(config.vibration)
                setShowBadge(config.badge)
                lockscreenVisibility = config.visibility
            }
            manager.createNotificationChannel(channel)
        } else if (existingChannel.name.toString() != name) {
            existingChannel.name = name
            manager.createNotificationChannel(existingChannel)
        }
        return channelId
    }

    private fun readConfig(context: Context): Config {
        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE).all
        val soundEnabled = prefs["flutter.pref_notification_sound_enabled"] as? Boolean ?: true
        val soundUri = prefs["flutter.pref_notification_sound_uri"] as? String
        return Config(
            sound = if (soundEnabled) resolveSoundUri(context, soundUri) else null,
            vibration = prefs["flutter.pref_notification_vibration_enabled"] as? Boolean ?: true,
            showTitle = prefs["flutter.pref_notification_show_title"] as? Boolean ?: true,
            showContent = prefs["flutter.pref_notification_show_content"] as? Boolean ?: true,
            lockScreenContent = prefs["flutter.pref_notification_lock_screen_content"] as? Boolean ?: true,
            headsUp = prefs["flutter.pref_notification_heads_up"] as? Boolean ?: false,
            badge = prefs["flutter.pref_notification_badge"] as? Boolean ?: true,
        )
    }

    fun resolveSoundUri(context: Context, value: String?): Uri {
        val default = Settings.System.DEFAULT_NOTIFICATION_URI
        val uri = value?.let(Uri::parse) ?: return default
        if (uri == default || uri.scheme != ContentResolver.SCHEME_CONTENT) return default

        return try {
            context.contentResolver.openAssetFileDescriptor(uri, "r")?.use { uri } ?: default
        } catch (_: IOException) {
            default
        } catch (_: IllegalArgumentException) {
            default
        } catch (_: SecurityException) {
            default
        }
    }

    private data class Config(
        val sound: Uri?,
        val vibration: Boolean,
        val showTitle: Boolean,
        val showContent: Boolean,
        val lockScreenContent: Boolean,
        val headsUp: Boolean,
        val badge: Boolean,
    ) {
        val visibility: Int
            get() = if (lockScreenContent) NotificationCompat.VISIBILITY_PUBLIC else NotificationCompat.VISIBILITY_PRIVATE

        // Channel settings are immutable after creation. Each distinct delivery configuration gets a stable ID.
        val channelId: String
            get() {
                val channelSettings = "$vibration:$lockScreenContent:$headsUp:$badge:$sound"
                return "${TAG}_${UUID.nameUUIDFromBytes(channelSettings.toByteArray(Charsets.UTF_8))}"
            }
    }
}
