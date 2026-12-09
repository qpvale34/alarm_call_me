package com.gdelataillade.alarm.services

import android.annotation.SuppressLint
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.RectF
import android.net.Uri
import android.os.Build
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.Person
import androidx.core.graphics.drawable.IconCompat
import com.gdelataillade.alarm.alarm.AlarmReceiver
import com.gdelataillade.alarm.models.NotificationSettings
import java.io.File
import kotlin.math.min

/**
 * Builds the foreground-service notification that owns an audible alarm.
 *
 * NoteCaller supplies optional Android presentation data so the service's
 * required foreground notification is already the visible call notification;
 * the application does not need to post a competing second card.
 */
class NotificationHandler(private val context: Context) {
    companion object {
        private const val TAG = "NotificationHandler"
        private const val CHANNEL_ID = "alarm_plugin_channel"
        private const val CHANNEL_NAME = "Alarm Notification"
        private const val VISIBLE_CALL_CHANNEL_ID = "alarm_visible_call_channel"
        private const val VISIBLE_CALL_CHANNEL_NAME = "Visible call screen"
        private const val AVATAR_SIZE_PX = 192
        private const val FALLBACK_AVATAR_ASSET = "flutter_assets/assets/images/manager.webp"
    }

    fun buildCallOpenPendingIntent(noteId: String, alarmId: Int): PendingIntent =
        callActivityIntent("open", noteId, alarmId, 10)

    init {
        createNotificationChannel()
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                CHANNEL_NAME,
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                setSound(null, null)
                lockscreenVisibility = NotificationCompat.VISIBILITY_PUBLIC
                setShowBadge(false)
            }

            val notificationManager =
                context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            notificationManager.createNotificationChannel(channel)
            notificationManager.createNotificationChannel(
                NotificationChannel(
                    VISIBLE_CALL_CHANNEL_ID,
                    VISIBLE_CALL_CHANNEL_NAME,
                    NotificationManager.IMPORTANCE_LOW
                ).apply {
                    setSound(null, null)
                    lockscreenVisibility = NotificationCompat.VISIBILITY_PUBLIC
                    setShowBadge(false)
                }
            )
        }
    }

    // We need to use Resources.getIdentifier because resources are registered by Flutter.
    @SuppressLint("DiscouragedApi")
    fun buildNotification(
        notificationSettings: NotificationSettings,
        fullScreen: Boolean,
        pendingIntent: PendingIntent,
        alarmId: Int,
        suppressHeadsUp: Boolean = false,
    ): Notification {
        val channelId = if (suppressHeadsUp) VISIBLE_CALL_CHANNEL_ID else CHANNEL_ID
        val priority = if (suppressHeadsUp) {
            NotificationCompat.PRIORITY_LOW
        } else {
            NotificationCompat.PRIORITY_MAX
        }
        val defaultIconResId =
            context.packageManager.getApplicationInfo(context.packageName, 0).icon
        val iconResId = if (notificationSettings.icon != null) {
            val resId = context.resources.getIdentifier(
                notificationSettings.icon,
                "drawable",
                context.packageName
            )
            if (resId != 0) resId else defaultIconResId
        } else {
            defaultIconResId
        }

        val stopPendingIntent = stopPendingIntent(alarmId)
        val avatar = resolveAvatar(notificationSettings.androidLargeIconPath)
        val noteId = notificationSettings.androidNoteId

        if (notificationSettings.androidUseCallStyle && !noteId.isNullOrBlank()) {
            return buildIncomingCallNotification(
                notificationSettings,
                fullScreen,
                alarmId,
                noteId,
                iconResId,
                stopPendingIntent,
                avatar,
                channelId,
                priority,
                suppressHeadsUp = suppressHeadsUp,
            )
        }

        val notificationBuilder = NotificationCompat.Builder(context, channelId)
            .setSmallIcon(iconResId)
            .setContentTitle(notificationSettings.title)
            .setContentText(notificationSettings.body)
            .setPriority(priority)
            .setCategory(NotificationCompat.CATEGORY_ALARM)
            .setAutoCancel(true)
            .setOngoing(true)
            .setOnlyAlertOnce(suppressHeadsUp)
            .setContentIntent(pendingIntent)
            .setDeleteIntent(stopPendingIntent)
            .setSound(null)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)

        if (fullScreen) {
            notificationBuilder.setFullScreenIntent(pendingIntent, true)
        }
        if (avatar != null) {
            notificationBuilder.setLargeIcon(avatar)
        }
        notificationSettings.stopButton?.let {
            notificationBuilder.addAction(0, it, stopPendingIntent)
        }
        notificationSettings.iconColor?.let {
            notificationBuilder.setColor(it)
        }
        return notificationBuilder.build()
    }

    private fun buildIncomingCallNotification(
        settings: NotificationSettings,
        fullScreen: Boolean,
        alarmId: Int,
        noteId: String,
        iconResId: Int,
        declineIntent: PendingIntent,
        avatar: Bitmap?,
        channelId: String,
        priority: Int,
        suppressHeadsUp: Boolean = false,
    ): Notification {
        val openIntent = callActivityIntent("open", noteId, alarmId, 10)
        val answerIntent = callActivityIntent("answer", noteId, alarmId, 20)
        val callerName = settings.title.trim().ifEmpty {
            settings.body.trim().ifEmpty { "Not Asistan" }
        }
        val personBuilder = Person.Builder().setName(callerName).setImportant(true)
        if (avatar != null) {
            personBuilder.setIcon(IconCompat.createWithBitmap(avatar))
        }
        val caller = personBuilder.build()

        val builder = NotificationCompat.Builder(context, channelId)
            .setSmallIcon(iconResId)
            .setContentTitle(callerName)
            .setContentText(settings.body)
            .setTicker("$callerName arıyor")
            .setCategory(NotificationCompat.CATEGORY_CALL)
            .setPriority(priority)
            .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setOngoing(true)
            .setAutoCancel(false)
            .setOnlyAlertOnce(suppressHeadsUp)
            .setContentIntent(openIntent)
            .setDeleteIntent(declineIntent)
            .addPerson(caller)
        // Do not colorize: several OEM skins paint an unwanted dark
        // backing pill behind the decline CallStyle button.
        runCatching {
            builder.setStyle(
                NotificationCompat.CallStyle
                    .forIncomingCall(caller, declineIntent, answerIntent)
                    .setIsVideo(false)
            )
        }.onFailure {
            Log.w(TAG, "Falling back from CallStyle notification", it)
            val declineLabel = settings.stopButton?.takeIf { label ->
                label.isNotBlank()
            } ?: "Reddet"
            builder.addAction(0, declineLabel, declineIntent)
            builder.addAction(0, "Yanıtla", answerIntent)
        }

        if (fullScreen) {
            builder.setFullScreenIntent(openIntent, true)
        }
        if (avatar != null) {
            builder.setLargeIcon(avatar)
        }
        return builder.build()
    }

    private fun stopPendingIntent(alarmId: Int): PendingIntent {
        val stopIntent = Intent(context, AlarmReceiver::class.java).apply {
            action = AlarmReceiver.ACTION_ALARM_STOP
            putExtra("id", alarmId)
        }
        return PendingIntent.getBroadcast(
            context,
            alarmId,
            stopIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }

    private fun callActivityIntent(
        action: String,
        noteId: String,
        alarmId: Int,
        requestSalt: Int,
    ): PendingIntent {
        return PendingIntent.getActivity(
            context,
            (kotlin.math.abs(alarmId) % 10000000) * 100 + requestSalt,
            buildCallActivityIntent(action, noteId, alarmId),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }

    private fun buildCallActivityIntent(action: String, noteId: String, alarmId: Int): Intent {
        val uri = Uri.Builder()
            .scheme("notecaller")
            .authority("call")
            .appendPath(action)
            .appendQueryParameter("noteId", noteId)
            .appendQueryParameter("alarmId", alarmId.toString())
            .build()
        val launcher = context.packageManager.getLaunchIntentForPackage(context.packageName)
        return Intent(Intent.ACTION_VIEW, uri).apply {
            component = launcher?.component
            setPackage(context.packageName)
            addCategory(Intent.CATEGORY_DEFAULT)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or
                Intent.FLAG_ACTIVITY_CLEAR_TOP)
        }
    }

    private fun resolveAvatar(path: String?): Bitmap? {
        val decoded = try {
            val requestedPath = path?.takeIf { it.isNotBlank() }
            when {
                // Already scheduled alarms can still reference the original PNG portraits.
                requestedPath?.startsWith("assets/images/") == true && requestedPath.endsWith(".png") ->
                    decodeSampledAsset("flutter_assets/" + requestedPath.removeSuffix(".png") + ".webp")
                requestedPath?.startsWith("assets/") == true ->
                    decodeSampledAsset("flutter_assets/$requestedPath")
                requestedPath != null && File(requestedPath).exists() -> decodeSampledFile(requestedPath)
                else -> null
            }
        } catch (_: Exception) {
            null
        } ?: try {
            decodeSampledAsset(FALLBACK_AVATAR_ASSET)
        } catch (_: java.io.IOException) {
            null
        } ?: return null
        val rounded = centerCropCircle(decoded, AVATAR_SIZE_PX)
        if (decoded !== rounded && !decoded.isRecycled) {
            decoded.recycle()
        }
        return rounded
    }

    private fun decodeSampledAsset(assetPath: String): Bitmap? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        context.assets.open(assetPath).use { BitmapFactory.decodeStream(it, null, bounds) }
        val options = BitmapFactory.Options().apply {
            inSampleSize = calculateSampleSize(bounds.outWidth, bounds.outHeight)
        }
        return context.assets.open(assetPath).use { BitmapFactory.decodeStream(it, null, options) }
    }

    private fun decodeSampledFile(path: String): Bitmap? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, bounds)
        val options = BitmapFactory.Options().apply {
            inSampleSize = calculateSampleSize(bounds.outWidth, bounds.outHeight)
        }
        return BitmapFactory.decodeFile(path, options)
    }

    private fun calculateSampleSize(width: Int, height: Int): Int {
        val target = AVATAR_SIZE_PX * 2
        var size = 1
        while (width / (size * 2) >= target && height / (size * 2) >= target) {
            size *= 2
        }
        return size
    }

    private fun centerCropCircle(source: Bitmap, size: Int): Bitmap {
        val output = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(output)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG)
        val sourceSize = min(source.width, source.height)
        val left = (source.width - sourceSize) / 2
        val top = (source.height - sourceSize) / 2
        canvas.drawOval(RectF(0f, 0f, size.toFloat(), size.toFloat()), paint)
        paint.xfermode = android.graphics.PorterDuffXfermode(
            android.graphics.PorterDuff.Mode.SRC_IN
        )
        canvas.drawBitmap(
            source,
            Rect(left, top, left + sourceSize, top + sourceSize),
            RectF(0f, 0f, size.toFloat(), size.toFloat()),
            paint,
        )
        paint.xfermode = null
        return output
    }
}
