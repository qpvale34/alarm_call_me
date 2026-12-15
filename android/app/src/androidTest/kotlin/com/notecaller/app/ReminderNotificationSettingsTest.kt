package com.notecaller.app

import android.app.Activity
import android.app.Notification
import android.app.NotificationManager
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
import android.text.Spanned
import android.text.style.ForegroundColorSpan
import androidx.test.platform.app.InstrumentationRegistry
import com.gdelataillade.alarm.alarm.R as AlarmResources
import com.gdelataillade.alarm.models.NotificationSettings
import com.gdelataillade.alarm.services.NotificationHandler
import com.gdelataillade.alarm.services.NotificationLocale
import com.gdelataillade.alarm.services.ReminderNotification
import java.util.UUID
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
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
        assertNotNull(notification.fullScreenIntent)
        assertEquals(notification.contentIntent, notification.fullScreenIntent)
        assertEquals(Notification.CATEGORY_CALL, notification.category)
    }

    @Test
    fun visibleCallKeepsAnOngoingActionableNotificationOnTheSameChannel() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val handler = NotificationHandler(context)
        val alarmId = 73
        val settings = NotificationSettings(
            title = "Caller",
            body = "Note",
            androidNoteId = "note-73",
            androidUseCallStyle = true,
        )
        val open = handler.buildCallOpenPendingIntent("note-73", alarmId)
        val incoming = handler.buildNotification(settings, true, open, alarmId)
        val visible = handler.buildNotification(settings, false, open, alarmId, suppressHeadsUp = true)
        val silenceLabel = NotificationLocale.localizedContext(context)
            .getString(AlarmResources.string.note_call_silence)
        val incomingSilence = incoming.actions.single { it.title.toString() == silenceLabel }
        val visibleSilence = visible.actions.single { it.title.toString() == silenceLabel }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            assertEquals(incoming.channelId, visible.channelId)
            assertEquals(0L, incoming.timeoutAfter)
            assertEquals(0L, visible.timeoutAfter)
        }
        for (notification in listOf(incoming, visible)) {
            assertTrue(notification.flags and Notification.FLAG_ONGOING_EVENT != 0)
            assertEquals(0, notification.flags and Notification.FLAG_AUTO_CANCEL)
            assertEquals(open, notification.contentIntent)
            assertNotNull(notification.deleteIntent)
            assertEquals(3, notification.actions.size)
        }
        assertEquals(incomingSilence.actionIntent, visibleSilence.actionIntent)
        assertNotEquals(incomingSilence.actionIntent, incoming.deleteIntent)
        assertNotEquals(incomingSilence.actionIntent, incoming.contentIntent)
        assertTrue(visible.flags and Notification.FLAG_ONLY_ALERT_ONCE != 0)
        assertNull(visible.fullScreenIntent)
    }

    @Test
    fun notificationTextTracksTheAppLanguageAndPreservesNoteContent() = withPreferences { context, prefs ->
        val handler = NotificationHandler(context)
        val noteId = "localized-note"
        val alarmId = 74
        val open = handler.buildCallOpenPendingIntent(noteId, alarmId)
        val settings = NotificationSettings(
            title = "  Çağrı  ",
            body = "Kullanıcının notu.",
            androidNoteId = noteId,
            androidUseCallStyle = true,
        )

        prefs.edit().putString("flutter.locale", "tr").apply()
        val turkish = handler.buildNotification(settings, true, open, alarmId)
        assertContent(turkish, settings.title, settings.body)
        assertEquals("${settings.title} arıyor", turkish.tickerText.toString())
        assertTrue(turkish.actions.any { it.title.toString() == "Sustur" })

        prefs.edit().putString("flutter.locale", "en").apply()
        val english = handler.buildNotification(settings, false, open, alarmId, suppressHeadsUp = true)
        assertContent(english, settings.title, settings.body)
        assertEquals("${settings.title} is calling", english.tickerText.toString())
        assertTrue(english.actions.any { it.title.toString().equals("Silence", ignoreCase = true) })
        assertContent(
            handler.buildNotification(settings.copy(title = "", body = ""), true, open, alarmId),
            "Notes Assistant",
            "Incoming call",
        )
        assertContent(ReminderNotification.build(context, "", ""), "Notes Assistant reminder", "You have a reminder.")
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val manager = requireNotNull(context.getSystemService(NotificationManager::class.java))
            val callChannel = requireNotNull(manager.getNotificationChannel(english.channelId))
            val reminderChannelId = requireNotNull(ReminderNotification.ensureCurrentChannel(context))
            val reminderChannel = requireNotNull(manager.getNotificationChannel(reminderChannelId))
            assertEquals("Alarm notifications", callChannel.name.toString())
            assertEquals("Note reminders", reminderChannel.name.toString())
        }

        prefs.edit().putString("flutter.locale", "ar").apply()
        val useTurkish = NotificationLocale.systemLocale(context).country == "TR"
        val legacy = handler.buildNotification(settings.copy(title = "", body = ""), true, open, alarmId)
        assertContent(legacy, if (useTurkish) "Not Asistanı" else "Notes Assistant",
            if (useTurkish) "Gelen arama" else "Incoming call")
    }

    @Test
    fun aTurkishPhoneDoesNotTranslateEnglishCallActionsOrShowRelativeTime() = withPreferences { context, prefs ->
        prefs.edit().putString("flutter.locale", "en").apply()
        val handler = NotificationHandler(context, systemLanguage = "tr")
        val open = handler.buildCallOpenPendingIntent("note", 81)
        val settings = NotificationSettings(
            title = "Priest", body = "Note", androidNoteId = "note", androidUseCallStyle = true,
        )
        val call = handler.buildNotification(settings, true, open, 81)
        val visible = handler.buildNotification(settings, false, open, 81, suppressHeadsUp = true)
        for (notification in listOf(call, visible)) {
            if (Build.VERSION.SDK_INT >= 31) {
                assertEquals(Notification.CallStyle::class.java.name, notification.extras.getString(Notification.EXTRA_TEMPLATE))
            }
            assertEquals(listOf("DECLINE", "SILENCE", "ANSWER"), notification.actions.map { it.title.toString() })
            val colors = listOf(0, 2).map { index ->
                val label = notification.actions[index].title as Spanned
                label.getSpans(0, label.length, ForegroundColorSpan::class.java).single().foregroundColor
            }
            assertEquals(listOf(0xffe86961.toInt(), 0xff5abb86.toInt()), colors)
        }
        assertEquals(call.actions.map { it.actionIntent }, visible.actions.map { it.actionIntent })
        assertEquals(call.deleteIntent, call.actions[0].actionIntent)
        assertEquals(3, call.actions.map { it.actionIntent }.distinct().size)
        assertEquals(Notification.CATEGORY_CALL, call.category)
        assertEquals(open, call.fullScreenIntent)
        assertEquals(open, call.contentIntent)
        assertEquals(0L, call.`when`)
        assertEquals(false, call.extras.getBoolean(Notification.EXTRA_SHOW_WHEN))
        prefs.edit().putString("flutter.locale", "tr").apply()
        val reverse = NotificationHandler(context, systemLanguage = "en").buildNotification(settings, true, open, 81)
        assertEquals(listOf("Reddet", "Sustur", "Yanıtla"), reverse.actions.map { it.title.toString() })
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
        val strings = NotificationLocale.localizedContext(context)
        val genericTitle = strings.getString(AlarmResources.string.note_reminder_generic_title)
        val genericBody = strings.getString(AlarmResources.string.note_reminder_generic_body)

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
        val manager = requireNotNull(context.getSystemService(NotificationManager::class.java))
        // build() only constructs a notification. Posting it or opening its
        // system settings creates the channel for the active preferences.
        assertEquals(originalId, ReminderNotification.ensureCurrentChannel(context))
        assertEquals(NotificationManager.IMPORTANCE_HIGH, requireNotNull(manager.getNotificationChannel(originalId)).importance)
        val defaults = mapOf(
            "sound_enabled" to true,
            "vibration_enabled" to true,
            "lock_screen_content" to true,
            "heads_up" to true,
            "badge" to true,
        )
        for ((setting, default) in defaults) {
            val key = "flutter.pref_notification_$setting"
            prefs.edit().putBoolean(key, !default).apply()
            val updatedId = ReminderNotification.build(context, "Title", "Body").channelId
            assertNotEquals(setting, originalId, updatedId)
            if (setting == "heads_up") {
                assertEquals(updatedId, ReminderNotification.ensureCurrentChannel(context))
                assertEquals(NotificationManager.IMPORTANCE_DEFAULT, requireNotNull(manager.getNotificationChannel(updatedId)).importance)
            }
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
