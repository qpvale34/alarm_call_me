package com.gdelataillade.alarm.services

import android.content.Context
import android.content.res.Configuration
import java.util.Locale

object NotificationLocale {
    fun localizedContext(context: Context): Context {
        val preferences = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val language = preferences.getString("flutter.locale", null)?.substringBefore('_')
        val locale = if (language == "en") Locale.ENGLISH else Locale.forLanguageTag("tr")
        val configuration = Configuration(context.resources.configuration).apply {
            setLocale(locale)
        }
        return context.createConfigurationContext(configuration)
    }
}
