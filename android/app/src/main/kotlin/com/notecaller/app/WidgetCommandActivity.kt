package com.notecaller.app

import android.app.Activity
import android.app.KeyguardManager
import android.appwidget.AppWidgetManager
import android.content.Intent
import android.graphics.Color
import android.graphics.drawable.ColorDrawable
import android.os.Bundle
import android.view.View
import android.view.WindowManager
import kotlin.math.roundToInt

/** Normal taps finish before drawing. A retained launcher view can still
 * serve the previous PendingIntent even after Android accepted the update.
 */
class WidgetCommandActivity : Activity() {
    private val provider = HomeNoteWidgetProvider()
    private val prefs by lazy { getSharedPreferences(WidgetItemRenderer.PREFS_NAME, MODE_PRIVATE) }
    private val widgetId by lazy { intent.getIntExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, 0) }

    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        if (state != null || !WidgetPremiumGate.isUnlocked(this)) {
            HomeNoteWidgetProvider.refreshAllAsync(applicationContext)
            finish()
            return
        }
        val current = prefs.getLong(HomeNoteWidgetProvider.revisionKey(widgetId), 0L)
        val displayed = intent.data?.lastPathSegment?.toLongOrNull() ?: current
        val previous = prefs.getString(HomeNoteWidgetProvider.commandKey(widgetId), null)
        val retained = displayed < current
        if (retained && intent.action == previous) {
            // Repeating Next or Toggle from a frozen view must not advance twice.
            HomeNoteWidgetProvider.refreshAll(this, intArrayOf(widgetId))
        } else {
            execute(intent)
        }
        if (!retained) {
            finish()
            return
        }
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        window.setBackgroundDrawable(ColorDrawable(Color.TRANSPARENT))
        setFinishOnTouchOutside(true)
        showCurrentWidget()
    }

    private fun execute(command: Intent) {
        val key = HomeNoteWidgetProvider.revisionKey(widgetId)
        prefs.edit().putLong(key, prefs.getLong(key, 0L) + 1L)
            .putString(HomeNoteWidgetProvider.commandKey(widgetId), command.action).apply()
        provider.handleWidgetIntent(applicationContext, command)
    }

    // Keep the original card intents, privacy redaction, layout and paging.
    // This panel needs no overlay permission and does not start Flutter.
    private fun showCurrentWidget() {
        if (getSystemService(KeyguardManager::class.java)?.isKeyguardLocked == true ||
            !WidgetPremiumGate.isUnlocked(this)) {
            finish()
            return
        }
        val options = AppWidgetManager.getInstance(this).getAppWidgetOptions(widgetId)
        val grid = HomeNoteWidgetProvider.usesGrid(options, prefs, widgetId)
        val snapshot = WidgetItemRenderer.loadSnapshot(this)
        val views = provider.buildWidgetRemoteViews(
            this, widgetId, intArrayOf(widgetId), snapshot, prefs,
            WidgetItemRenderer.newDisplayFormatter(snapshot.appLocale),
            HomeNoteWidgetProvider.resolvePageSize(options, grid, snapshot.items.size), grid,
        )
        val root = views.apply(this, null)
        fun bind(action: String, vararg ids: Int) {
            for (id in ids) root.findViewById<View>(id)?.setOnClickListener {
                execute(Intent(action).putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widgetId))
                showCurrentWidget()
            }
        }
        bind(HomeNoteWidgetProvider.ACTION_TAB_ACTIVE, R.id.widget_tab_active,
            R.id.widget_tab_active_icon, R.id.widget_tab_active_text)
        bind(HomeNoteWidgetProvider.ACTION_TAB_PAST, R.id.widget_tab_past,
            R.id.widget_tab_past_icon, R.id.widget_tab_past_text)
        bind(HomeNoteWidgetProvider.ACTION_TOGGLE_LAYOUT, R.id.widget_layout_toggle, R.id.widget_layout_touch_area)
        bind(HomeNoteWidgetProvider.ACTION_PAGE_PREV, R.id.widget_page_prev)
        bind(HomeNoteWidgetProvider.ACTION_PAGE_NEXT, R.id.widget_page_next)
        bind(HomeNoteWidgetProvider.ACTION_REFRESH, R.id.widget_page_indicator)
        setContentView(root)
        val config = resources.configuration
        val density = resources.displayMetrics.density
        val height = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 400)
            .coerceAtLeast(220).coerceAtMost(config.screenHeightDp - 32)
        window.setLayout(((config.screenWidthDp - 24) * density).roundToInt(), (height * density).roundToInt())
    }
}
