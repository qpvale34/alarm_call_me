package com.notecaller.app

import android.app.Activity
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Intent
import android.os.Bundle

/** Publish the cached, privacy-filtered widget before the launcher finishes placement.
 * Some launchers defer the first background update until after the app is opened.
 */
class HomeWidgetSetupActivity : Activity() {
    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        val id = intent.getIntExtra(
            AppWidgetManager.EXTRA_APPWIDGET_ID,
            AppWidgetManager.INVALID_APPWIDGET_ID,
        )
        val result = Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, id)
        setResult(RESULT_CANCELED, result)
        try {
            val manager = AppWidgetManager.getInstance(this)
            if (id == AppWidgetManager.INVALID_APPWIDGET_ID || id < 0) return
            // Never send the notes layout to the one-tap shortcut or vice versa.
            when (manager.getAppWidgetInfo(id)?.provider) {
                ComponentName(this, QuickVoiceWidgetProvider::class.java) ->
                    QuickVoiceWidgetProvider().onUpdate(applicationContext, manager, intArrayOf(id))
                ComponentName(this, NaturalNoteWidgetProvider::class.java) ->
                    NaturalNoteWidgetProvider().onUpdate(applicationContext, manager, intArrayOf(id))
                ComponentName(this, HomeNoteWidgetProvider::class.java) ->
                HomeNoteWidgetProvider.publishPlacement(applicationContext, id)
                else -> return
            }
            setResult(RESULT_OK, result)
        } finally {
            finish()
        }
    }
}
