package com.gdelataillade.alarm.services

import android.app.LocaleManager
import android.content.Context
import android.content.res.Configuration
import android.content.res.Resources
import android.os.Build
import androidx.core.os.ConfigurationCompat
import java.util.Locale

object NotificationLocale {
    fun systemLocale(context: Context): Locale {
        if (Build.VERSION.SDK_INT >= 33) {
            context.getSystemService(LocaleManager::class.java)?.systemLocales?.get(0)?.let { return it }
        }
        return ConfigurationCompat.getLocales(Resources.getSystem().configuration)[0] ?: Locale.getDefault()
    }

    fun resolveLanguage(saved: String?, region: String): String {
        val code = saved?.substringBefore('_')?.substringBefore('-')?.lowercase(Locale.ROOT)
        return when (code) {
            "en", "tr" -> code
            else -> if (region.equals("TR", ignoreCase = true)) "tr" else "en"
        }
    }

    fun languageCode(context: Context): String {
        val preferences = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        return resolveLanguage(preferences.getString("flutter.locale", null), systemLocale(context).country)
    }

    fun localizedContext(context: Context, language: String = languageCode(context)): Context {
        val locale = Locale.forLanguageTag(language)
        val configuration = Configuration(context.resources.configuration).apply {
            setLocale(locale)
        }
        return context.createConfigurationContext(configuration)
    }
}
