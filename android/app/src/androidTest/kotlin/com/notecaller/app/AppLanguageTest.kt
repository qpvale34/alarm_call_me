package com.notecaller.app

import android.content.Context
import android.content.ContextWrapper
import android.content.Intent
import android.graphics.drawable.BitmapDrawable
import android.net.Uri
import android.widget.ImageView
import android.widget.TextView
import androidx.test.platform.app.InstrumentationRegistry
import com.gdelataillade.alarm.services.CallerAvatarLocale
import com.gdelataillade.alarm.services.NotificationHandler
import com.gdelataillade.alarm.services.NotificationLocale
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test

class AppLanguageTest {
    @Test
    fun scheduledCallerPortraitsFollowCurrentAppLanguage() {
        val english = NotificationLocale.resolveLanguage(null, "US")
        val turkish = NotificationLocale.resolveLanguage("tr", "US")

        assertEquals("assets/images/police_us.webp",
            CallerAvatarLocale.resolve("assets/images/police.webp", english))
        assertEquals("assets/images/soldier_us.webp",
            CallerAvatarLocale.resolve("assets/images/soldier.png", english))
        assertEquals("assets/images/police_us.webp",
            CallerAvatarLocale.resolve("/private/call_avatars/7290bc83.avatar.png", english))
        assertEquals("assets/images/soldier_us.webp",
            CallerAvatarLocale.resolve("/private/call_avatars/1baa5fb5.avatar.png", english))
        assertEquals("assets/images/police.webp",
            CallerAvatarLocale.resolve("assets/images/police_us.webp", turkish))
        assertEquals("/private/photos/7290bc83.avatar.png",
            CallerAvatarLocale.resolve("/private/photos/7290bc83.avatar.png", english))
        assertEquals("/private/call_avatars/custom.avatar.png",
            CallerAvatarLocale.resolve("/private/call_avatars/custom.avatar.png", english))
    }

    @Test
    fun regionOnlyAppliesBeforeAnExplicitLanguageChoice() {
        assertEquals("tr", NotificationLocale.resolveLanguage(null, "TR"))
        assertEquals("en", NotificationLocale.resolveLanguage(null, "DE"))
        assertEquals("en", NotificationLocale.resolveLanguage("ar", ""))
        assertEquals("tr", NotificationLocale.resolveLanguage("tr_TR", "US"))
        assertEquals("en", NotificationLocale.resolveLanguage("en-US", "TR"))
    }

    @Test
    fun launcherLabelChangesWithoutBreakingExistingCallIntents() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val pm = context.packageManager
        val launcher = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
            .setPackage(context.packageName)
        val direct = Intent(launcher).setData(Uri.parse("notecaller://open_app"))
        val pending = NotificationHandler(context).buildCallOpenPendingIntent("language", 382)
        val initial = NotificationLocale.languageCode(context)
        try {
            for ((language, name) in listOf("tr" to "Not Asistanı", "en" to "Notes Assistant")) {
                val phone = if (language == "en") "tr" else "en"
                AppLanguageController.selectLauncher(context, language, systemLanguage = phone)
                val entry = pm.queryIntentActivities(launcher, 0).single()
                assertEquals(name, entry.loadLabel(pm).toString())
                assertEquals(MainActivity::class.java.name, entry.activityInfo.targetActivity)
                assertEquals(MainActivity::class.java.name, pm.queryIntentActivities(direct, 0).single().activityInfo.name)
                assertEquals(pending, NotificationHandler(context).buildCallOpenPendingIntent("language", 382))
            }
        } finally {
            AppLanguageController.selectLauncher(context, initial)
        }
        assertEquals(1, pm.queryIntentActivities(launcher, 0).size)
    }

    @Test
    fun bothWidgetsUseTheSelectedLanguageAndTheRightArtwork() {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val context = object : ContextWrapper(instrumentation.targetContext) {
            override fun getSharedPreferences(name: String, mode: Int) =
                super.getSharedPreferences("isolated_language_test", mode)
        }
        val prefs = context.getSharedPreferences("isolated_language_test", Context.MODE_PRIVATE)
        try {
            for (language in listOf("tr", "en")) {
                prefs.edit().putString("flutter.locale", language).apply()
                val strings = NotificationLocale.localizedContext(context)
                val english = language == "en"
                assertEquals(if (english) "Notes Assistant" else "Not Asistanı", strings.getString(R.string.app_name))
                val art = if (english) R.drawable.quick_note_art_en else R.drawable.quick_note_art_tr
                val quick = NaturalNoteWidgetProvider.preview(context)
                val notes = AppLanguageController.notesPreview(context, language)
                instrumentation.runOnMainSync {
                    val icon = quick.apply(context, null).findViewById<ImageView>(R.id.natural_note_widget_icon)
                    assertNotNull(icon.drawable)
                    val expected = (strings.getDrawable(art) as BitmapDrawable).bitmap
                    assertTrue(expected.sameAs((icon.drawable as BitmapDrawable).bitmap))
                    assertEquals(if (english) "Quick Note" else "Hızlı Not", icon.contentDescription.toString())
                    val tab = notes.apply(context, null).findViewById<TextView>(R.id.widget_preview_item_1_title)
                    assertEquals(strings.getString(R.string.widget_preview_item_1_title), tab.text.toString())
                }
            }
        } finally {
            prefs.edit().clear().apply()
        }
    }
}
