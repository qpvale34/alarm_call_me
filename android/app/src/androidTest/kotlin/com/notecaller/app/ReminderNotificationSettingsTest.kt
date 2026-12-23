package com.notecaller.app

import android.app.Activity
import android.app.Notification
import android.app.PendingIntent
import android.content.Context
import android.content.ContextWrapper
import android.content.Intent
import android.content.SharedPreferences
import android.graphics.Bitmap
import android.graphics.drawable.BitmapDrawable
import android.media.RingtoneManager
import android.os.Build
import android.provider.Settings
import androidx.test.platform.app.InstrumentationRegistry
import com.gdelataillade.alarm.alarm.R as AlarmResources
import com.gdelataillade.alarm.models.NotificationSettings
import com.gdelataillade.alarm.services.NotificationHandler
import com.gdelataillade.alarm.services.ReminderNotification
import java.util.UUID
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assume.assumeTrue
import org.junit.Test

class ReminderNotificationSettingsTest {
    @Test
    fun incomingCallOpensTheSameActivityFromLockScreenAndNotification() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val launcher = PendingIntent.getActivity(
            context, 71, Intent(context, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE,
        )
        val notification = NotificationHandler(context).buildNotification(
            NotificationSettings(
                title = "Caller", body = "Note", androidNoteId = "note-71",
                androidUseCallStyle = true, androidLargeIconPath = "assets/missing.png",
            ),
            fullScreen = true, pendingIntent = launcher, alarmId = 71,
        )
        org.junit.Assert.assertNotNull(notification.fullScreenIntent)
        assertEquals(notification.contentIntent, notification.fullScreenIntent)
        assertEquals(Notification.CATEGORY_CALL, notification.category)
    }

    @Test
    fun scheduledPngPortraitMatchesItsWebpReplacement() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val launcher = PendingIntent.getActivity(
            context, 72, Intent(context, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE,
        )
        val handler = NotificationHandler(context)
        fun portrait(path: String): Bitmap {
            val notification = handler.buildNotification(
                NotificationSettings(title = "Caller", body = "Note", androidLargeIconPath = path),
                fullScreen = false, pendingIntent = launcher, alarmId = 72,
            )
            val icon = requireNotNull(notification.getLargeIcon())
            return (icon.loadDrawable(context) as BitmapDrawable).bitmap
        }

        val old = portrait("assets/images/doctor.png")
        assertEquals(true, old.sameAs(portrait("assets/images/doctor.webp")))
        assertEquals(false, old.sameAs(portrait("assets/images/manager.webp")))
    }

    @Test
    fun sameReminderUsesCurrentContentAndLockScreenSettings() = withPreferences { context, prefs ->
        val title = "Note title"
        val body = "Note contents"
        val genericTitle = context.getString(AlarmResources.string.note_reminder_generic_title)
        val genericBody = context.getString(AlarmResources.string.note_reminder_generic_body)

        val initial = ReminderNotification.build(context, title, body)
        assertContent(initial, title, body)
        assertEquals(body, initial.extras.getCharSequence(Notification.EXTRA_BIG_TEXT))
        assertEquals(Notification.VISIBILITY_PUBLIC, initial.visibility)
        assertNull(initial.publicVersion)

        prefs.edit().putBoolean("flutter.pref_notification_show_title", false).apply()
        assertContent(ReminderNotification.build(context, title, body), genericTitle, body)

        prefs.edit().putBoolean("flutter.pref_notification_show_content", false).apply()
        assertContent(ReminderNotification.build(context, title, body), genericTitle, genericBody)

        prefs.edit()
            .remove("flutter.pref_notification_show_title")
            .remove("flutter.pref_notification_show_content")
            .putBoolean("flutter.pref_notification_lock_screen_content", false)
            .apply()
        val redacted = ReminderNotification.build(context, title, body)
        assertContent(redacted, title, body)
        assertEquals(Notification.VISIBILITY_PRIVATE, redacted.visibility)
        assertContent(checkNotNull(redacted.publicVersion), genericTitle, genericBody)
    }

    @Test
    fun channelIdUsesDeliverySettingsAndReusesEquivalentConfigurations() = withPreferences { context, prefs ->
        assumeTrue(Build.VERSION.SDK_INT >= Build.VERSION_CODES.O)
        val originalId = ReminderNotification.build(context, "Title", "Body").channelId
        val defaults = mapOf(
            "sound_enabled" to true,
            "vibration_enabled" to true,
            "lock_screen_content" to true,
            "heads_up" to false,
            "badge" to true,
        )
        for ((setting, default) in defaults) {
            val key = "flutter.pref_notification_$setting"
            prefs.edit().putBoolean(key, !default).apply()
            val updatedId = ReminderNotification.build(context, "Title", "Body").channelId
            assertNotEquals(setting, originalId, updatedId)
            assertEquals(updatedId, ReminderNotification.build(context, "Changed title", "Changed body").channelId)
            prefs.edit().remove(key).apply()
            assertEquals(originalId, ReminderNotification.build(context, "Title", "Body").channelId)
        }

        prefs.edit()
            .putBoolean("flutter.pref_notification_show_title", false)
            .putBoolean("flutter.pref_notification_show_content", false)
            .putString("flutter.pref_notification_sound_uri", "content://missing.notecaller.test/sound")
            .apply()
        assertEquals(originalId, ReminderNotification.build(context, "Title", "Body").channelId)
    }

    @Test
    fun cancelledPickerIgnoresReturnedSoundAndDefaultSelectionClearsCustomSound() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val data = Intent().putExtra(RingtoneManager.EXTRA_RINGTONE_PICKED_URI, Settings.System.DEFAULT_NOTIFICATION_URI)
        assertEquals(
            mapOf("cancelled" to true, "uri" to null, "name" to null),
            NotificationSettingsController.pickerResult(context, Activity.RESULT_CANCELED, data),
        )
        assertEquals(
            mapOf("cancelled" to false, "uri" to null, "name" to null),
            NotificationSettingsController.pickerResult(context, Activity.RESULT_OK, data),
        )
    }

    private fun assertContent(notification: Notification, title: String, body: String) {
        assertEquals(title, notification.extras.getCharSequence(Notification.EXTRA_TITLE))
        assertEquals(body, notification.extras.getCharSequence(Notification.EXTRA_TEXT))
    }

    private fun withPreferences(block: (Context, SharedPreferences) -> Unit) {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val prefs = context.getSharedPreferences("reminder_notification_test_${UUID.randomUUID()}", Context.MODE_PRIVATE)
        val isolatedContext = object : ContextWrapper(context) {
            override fun getSharedPreferences(name: String, mode: Int) = prefs
        }
        try {
            block(isolatedContext, prefs)
        } finally {
            prefs.edit().clear().apply()
        }
    }
}
