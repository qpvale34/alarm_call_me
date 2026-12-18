package com.notecaller.app

import android.app.ActivityOptions
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import com.gdelataillade.alarm.services.NotificationLocale
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.util.SizeF
import android.view.View
import android.widget.RemoteViews
import java.util.Date
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

/**
 * Bulletproof static-slot RemoteViews AppWidgetProvider.
 *
 * Key reliability guarantees across Android 8-16 and OEM launchers (Xiaomi MIUI/HyperOS,
 * Samsung One UI, Oppo ColorOS, Huawei EMUI, Pixel Launcher):
 * 1. Renders visible note cards into pre-declared static slots in the widget layouts using
 *    only primitive API-1 RemoteViews operations (setTextViewText, setViewVisibility,
 *    setTextColor, setOnClickPendingIntent) — ZERO ListView, ZERO RemoteCollectionItems,
 *    ZERO RemoteViewsService, ZERO removeAllViews/addView nested RemoteViews bugs.
 * 2. Unions AppWidgetManager.getAppWidgetIds(...) with candidate EXTRA_APPWIDGET_IDS AND falls
 *    back to AppWidgetManager.updateAppWidget(ComponentName, RemoteViews) when getAppWidgetIds
 *    returns empty on MIUI/HyperOS so newly added or cached widgets are never skipped.
 * 3. Handles standard AppWidget actions, MIUI custom actions (`miui.appwidget.action.APPWIDGET_UPDATE`),
 *    reboot/unlock/upgrade intents, and unknown refresh intents safely.
 * 4. Interactive widget controls dispatch direct foreground broadcasts to this provider (zero popup
 *    Activity transitions, zero `updateAppWidgetOptions` rebind races) and publish API 31+ size-mapped
 *    `RemoteViews` height buckets so rows and pagination never clip when launchers report inflated bounds.
 * 5. Try a minimal clickable RemoteViews if an update fails.
 * 6. Never calls super.onReceive (R8 MemberRebindingAnalysis release safety).
 */
class HomeNoteWidgetProvider : AppWidgetProvider() {

    private data class SlotViewIds(
        val root: Int,
        val pin: Int,
        val title: Int,
        val date: Int,
        val content: Int,
        val badges: Int,
        val metaBadges: Int,
        val repeat: Int,
    )

    companion object {
        private const val TAG = "HomeNoteWidget"
        const val ACTION_TAB_ACTIVE = "com.notecaller.app.ACTION_TAB_ACTIVE"
        const val ACTION_TAB_PAST = "com.notecaller.app.ACTION_TAB_PAST"
        const val ACTION_PAGE_PREV = "com.notecaller.app.ACTION_PAGE_PREV"
        const val ACTION_PAGE_NEXT = "com.notecaller.app.ACTION_PAGE_NEXT"
        const val ACTION_REFRESH = "com.notecaller.app.ACTION_REFRESH"
        internal const val ACTION_TOGGLE_LAYOUT = "com.notecaller.app.ACTION_TOGGLE_WIDGET_LAYOUT"
        private const val ACTION_MIUI_APPWIDGET_UPDATE =
            "miui.appwidget.action.APPWIDGET_UPDATE"
        // AppWidgetProvider dispatches this hidden system action to both
        // onEnabled and onUpdate on a first bind or after boot.
        private const val ACTION_ENABLE_AND_UPDATE =
            "android.appwidget.action.APPWIDGET_ENABLE_AND_UPDATE"

        private const val DEFAULT_TITLE_COLOR = 0xFF1A2530.toInt()
        private const val DEFAULT_CONTENT_COLOR = 0xFF4A5568.toInt()
        private const val DEFAULT_ACTIVE_ACCENT = 0xFFF5A623.toInt()
        private const val DEFAULT_PAST_ACCENT = 0xFF718096.toInt()
        // Outer padding, quick actions, tabs, body spacing, and pagination.
        private const val CHROME_HEIGHT_DP = 141
        private const val PAGINATION_HEIGHT_DP = 30
        private const val CARD_ROW_HEIGHT_DP = 82
        private const val BUCKET_HEIGHT_SAFETY_DP = 2
        private const val MAX_RESPONSIVE_ROWS = 6
        internal const val EXTRA_PAGE_SIZE = "com.notecaller.app.EXTRA_PAGE_SIZE"

        // The small layouts omit the extra 19 cards. Hidden views also cost
        // inflation time in the launcher, even when only one note is visible.
        private const val SMALL_SLOT_COUNT = 6

        private val SLOT_IDS = arrayOf(
            SlotViewIds(
                R.id.widget_slot_0, R.id.widget_slot_0_pin, R.id.widget_slot_0_title,
                R.id.widget_slot_0_date, R.id.widget_slot_0_content, R.id.widget_slot_0_badges,
                R.id.widget_slot_0_meta_badges, R.id.widget_slot_0_repeat,
            ),
            SlotViewIds(
                R.id.widget_slot_1, R.id.widget_slot_1_pin, R.id.widget_slot_1_title,
                R.id.widget_slot_1_date, R.id.widget_slot_1_content, R.id.widget_slot_1_badges,
                R.id.widget_slot_1_meta_badges, R.id.widget_slot_1_repeat,
            ),
            SlotViewIds(
                R.id.widget_slot_2, R.id.widget_slot_2_pin, R.id.widget_slot_2_title,
                R.id.widget_slot_2_date, R.id.widget_slot_2_content, R.id.widget_slot_2_badges,
                R.id.widget_slot_2_meta_badges, R.id.widget_slot_2_repeat,
            ),
            SlotViewIds(
                R.id.widget_slot_3, R.id.widget_slot_3_pin, R.id.widget_slot_3_title,
                R.id.widget_slot_3_date, R.id.widget_slot_3_content, R.id.widget_slot_3_badges,
                R.id.widget_slot_3_meta_badges, R.id.widget_slot_3_repeat,
            ),
            SlotViewIds(
                R.id.widget_slot_4, R.id.widget_slot_4_pin, R.id.widget_slot_4_title,
                R.id.widget_slot_4_date, R.id.widget_slot_4_content, R.id.widget_slot_4_badges,
                R.id.widget_slot_4_meta_badges, R.id.widget_slot_4_repeat,
            ),
            SlotViewIds(
                R.id.widget_slot_5, R.id.widget_slot_5_pin, R.id.widget_slot_5_title,
                R.id.widget_slot_5_date, R.id.widget_slot_5_content, R.id.widget_slot_5_badges,
                R.id.widget_slot_5_meta_badges, R.id.widget_slot_5_repeat,
            ),
            SlotViewIds(
                R.id.widget_slot_6, R.id.widget_slot_6_pin, R.id.widget_slot_6_title,
                R.id.widget_slot_6_date, R.id.widget_slot_6_content, R.id.widget_slot_6_badges,
                R.id.widget_slot_6_meta_badges, R.id.widget_slot_6_repeat,
            ),
            SlotViewIds(
                R.id.widget_slot_7, R.id.widget_slot_7_pin, R.id.widget_slot_7_title,
                R.id.widget_slot_7_date, R.id.widget_slot_7_content, R.id.widget_slot_7_badges,
                R.id.widget_slot_7_meta_badges, R.id.widget_slot_7_repeat,
            ),
            SlotViewIds(
                R.id.widget_slot_8, R.id.widget_slot_8_pin, R.id.widget_slot_8_title,
                R.id.widget_slot_8_date, R.id.widget_slot_8_content, R.id.widget_slot_8_badges,
                R.id.widget_slot_8_meta_badges, R.id.widget_slot_8_repeat,
            ),
            SlotViewIds(
                R.id.widget_slot_9, R.id.widget_slot_9_pin, R.id.widget_slot_9_title,
                R.id.widget_slot_9_date, R.id.widget_slot_9_content, R.id.widget_slot_9_badges,
                R.id.widget_slot_9_meta_badges, R.id.widget_slot_9_repeat,
            ),
            SlotViewIds(
                R.id.widget_slot_10, R.id.widget_slot_10_pin, R.id.widget_slot_10_title,
                R.id.widget_slot_10_date, R.id.widget_slot_10_content, R.id.widget_slot_10_badges,
                R.id.widget_slot_10_meta_badges, R.id.widget_slot_10_repeat,
            ),
            SlotViewIds(
                R.id.widget_slot_11, R.id.widget_slot_11_pin, R.id.widget_slot_11_title,
                R.id.widget_slot_11_date, R.id.widget_slot_11_content, R.id.widget_slot_11_badges,
                R.id.widget_slot_11_meta_badges, R.id.widget_slot_11_repeat,
            ),
            SlotViewIds(
                R.id.widget_slot_12, R.id.widget_slot_12_pin, R.id.widget_slot_12_title,
                R.id.widget_slot_12_date, R.id.widget_slot_12_content, R.id.widget_slot_12_badges,
                R.id.widget_slot_12_meta_badges, R.id.widget_slot_12_repeat,
            ),
            SlotViewIds(
                R.id.widget_slot_13, R.id.widget_slot_13_pin, R.id.widget_slot_13_title,
                R.id.widget_slot_13_date, R.id.widget_slot_13_content, R.id.widget_slot_13_badges,
                R.id.widget_slot_13_meta_badges, R.id.widget_slot_13_repeat,
            ),
            SlotViewIds(
                R.id.widget_slot_14, R.id.widget_slot_14_pin, R.id.widget_slot_14_title,
                R.id.widget_slot_14_date, R.id.widget_slot_14_content, R.id.widget_slot_14_badges,
                R.id.widget_slot_14_meta_badges, R.id.widget_slot_14_repeat,
            ),
            SlotViewIds(
                R.id.widget_slot_15, R.id.widget_slot_15_pin, R.id.widget_slot_15_title,
                R.id.widget_slot_15_date, R.id.widget_slot_15_content, R.id.widget_slot_15_badges,
                R.id.widget_slot_15_meta_badges, R.id.widget_slot_15_repeat,
            ),
            SlotViewIds(
                R.id.widget_slot_16, R.id.widget_slot_16_pin, R.id.widget_slot_16_title,
                R.id.widget_slot_16_date, R.id.widget_slot_16_content, R.id.widget_slot_16_badges,
                R.id.widget_slot_16_meta_badges, R.id.widget_slot_16_repeat,
            ),
            SlotViewIds(
                R.id.widget_slot_17, R.id.widget_slot_17_pin, R.id.widget_slot_17_title,
                R.id.widget_slot_17_date, R.id.widget_slot_17_content, R.id.widget_slot_17_badges,
                R.id.widget_slot_17_meta_badges, R.id.widget_slot_17_repeat,
            ),
            SlotViewIds(
                R.id.widget_slot_18, R.id.widget_slot_18_pin, R.id.widget_slot_18_title,
                R.id.widget_slot_18_date, R.id.widget_slot_18_content, R.id.widget_slot_18_badges,
                R.id.widget_slot_18_meta_badges, R.id.widget_slot_18_repeat,
            ),
            SlotViewIds(
                R.id.widget_slot_19, R.id.widget_slot_19_pin, R.id.widget_slot_19_title,
                R.id.widget_slot_19_date, R.id.widget_slot_19_content, R.id.widget_slot_19_badges,
                R.id.widget_slot_19_meta_badges, R.id.widget_slot_19_repeat,
            ),
            SlotViewIds(
                R.id.widget_slot_20, R.id.widget_slot_20_pin, R.id.widget_slot_20_title,
                R.id.widget_slot_20_date, R.id.widget_slot_20_content, R.id.widget_slot_20_badges,
                R.id.widget_slot_20_meta_badges, R.id.widget_slot_20_repeat,
            ),
            SlotViewIds(
                R.id.widget_slot_21, R.id.widget_slot_21_pin, R.id.widget_slot_21_title,
                R.id.widget_slot_21_date, R.id.widget_slot_21_content, R.id.widget_slot_21_badges,
                R.id.widget_slot_21_meta_badges, R.id.widget_slot_21_repeat,
            ),
            SlotViewIds(
                R.id.widget_slot_22, R.id.widget_slot_22_pin, R.id.widget_slot_22_title,
                R.id.widget_slot_22_date, R.id.widget_slot_22_content, R.id.widget_slot_22_badges,
                R.id.widget_slot_22_meta_badges, R.id.widget_slot_22_repeat,
            ),
            SlotViewIds(
                R.id.widget_slot_23, R.id.widget_slot_23_pin, R.id.widget_slot_23_title,
                R.id.widget_slot_23_date, R.id.widget_slot_23_content, R.id.widget_slot_23_badges,
                R.id.widget_slot_23_meta_badges, R.id.widget_slot_23_repeat,
            ),
            SlotViewIds(
                R.id.widget_slot_24, R.id.widget_slot_24_pin, R.id.widget_slot_24_title,
                R.id.widget_slot_24_date, R.id.widget_slot_24_content, R.id.widget_slot_24_badges,
                R.id.widget_slot_24_meta_badges, R.id.widget_slot_24_repeat,
            ),
        )

        private val GRID_ROW_IDS = intArrayOf(
            R.id.widget_grid_row_0,
            R.id.widget_grid_row_1,
            R.id.widget_grid_row_2,
            R.id.widget_grid_row_3,
            R.id.widget_grid_row_4,
            R.id.widget_grid_row_5,
            R.id.widget_grid_row_6,
            R.id.widget_grid_row_7,
            R.id.widget_grid_row_8,
            R.id.widget_grid_row_9,
            R.id.widget_grid_row_10,
            R.id.widget_grid_row_11,
            R.id.widget_grid_row_12,
        )

        private val refreshLock = Any()
        private val mainHandler = Handler(Looper.getMainLooper())
        private const val HOST_SETTLE_MS = 1200L
        private val syncExecutor = Executors.newSingleThreadScheduledExecutor { runnable ->
            Thread(runnable, "NoteCallerWidgetSync").apply { isDaemon = false }
        }

        // Placement can finish after the last Android update broadcast. A host
        // can also replace its view while handling a click. Re-read the latest
        // data and permissions once, never replay an intent or an old view.
        private var pendingRecheck: java.util.concurrent.ScheduledFuture<*>? = null

        @Synchronized
        private fun cancelPendingRecheck() {
            pendingRecheck?.cancel(false)
            pendingRecheck = null
        }

        @Synchronized
        private fun recheckHost(context: Context, delayMs: Long) {
            val app = context.applicationContext ?: context
            pendingRecheck?.cancel(false)
            pendingRecheck = syncExecutor.schedule(
                Runnable { refreshAll(app) }, delayMs, TimeUnit.MILLISECONDS,
            )
        }

        internal fun publishPlacement(context: Context, id: Int) {
            refreshAll(context, intArrayOf(id))
            recheckHost(context, HOST_SETTLE_MS)
        }

        fun resolveAllWidgetIds(
            context: Context,
            appWidgetManager: AppWidgetManager,
            candidateIds: IntArray? = null,
        ): IntArray {
            val merged = LinkedHashSet<Int>()
            try {
                val activeIds = appWidgetManager.getAppWidgetIds(
                    ComponentName(context, HomeNoteWidgetProvider::class.java),
                )
                if (activeIds != null) {
                    for (id in activeIds) {
                        if (id != AppWidgetManager.INVALID_APPWIDGET_ID) {
                            merged.add(id)
                        }
                    }
                }
            } catch (e: Throwable) {
                Log.e(TAG, "Error resolving active widget IDs: ${e.message}")
            }
            if (candidateIds != null) {
                for (id in candidateIds) {
                    if (id <= 0 || id in merged) continue
                    // Some launchers send all widget IDs in one refresh. Do not
                    // replace the separate quick shortcut with a notes layout.
                    val owner = runCatching { appWidgetManager.getAppWidgetInfo(id)?.provider }.getOrNull()
                    if (owner == null || owner == ComponentName(context, HomeNoteWidgetProvider::class.java)) {
                        merged.add(id)
                    }
                }
            }
            return merged.toIntArray()
        }

        fun saveSnapshotAndRefresh(
            context: Context,
            payload: Map<String, Any?>,
            onComplete: ((Boolean) -> Unit)? = null,
        ) {
            val appContext = context.applicationContext ?: context
            syncExecutor.execute {
                var ok = false
                try {
                    val saved = WidgetItemRenderer.saveSnapshot(appContext, payload)
                    ok = refreshAll(appContext) && saved
                } catch (e: Throwable) {
                    Log.e(TAG, "Error in saveSnapshotAndRefresh: ${e.message}")
                }
                if (onComplete != null) {
                    mainHandler.post {
                        try {
                            onComplete(ok)
                        } catch (_: Throwable) {
                        }
                    }
                }
            }
        }

        fun setPrivacyMode(
            context: Context,
            mode: String,
            onComplete: (Boolean) -> Unit,
        ) {
            val appContext = context.applicationContext ?: context
            syncExecutor.execute {
                val saved = synchronized(refreshLock) {
                    val committed = runCatching {
                        WidgetItemRenderer.savePrivacyMode(appContext, mode)
                    }.getOrDefault(false)
                    // A failed SharedPreferences commit can still update the in-memory view.
                    // Publish using the current mode before returning to Flutter.
                    if (!refreshAll(appContext)) refreshAllAsync(appContext)
                    committed
                }
                mainHandler.post { onComplete(saved) }
            }
        }

        internal fun syncLanguage(context: Context, language: String) {
            val app = context.applicationContext
            syncExecutor.execute { AppLanguageController.sync(app, language) }
        }

        fun refreshAllAsync(context: Context) {
            val appContext = context.applicationContext ?: context
            syncExecutor.execute {
                try {
                    refreshAll(appContext)
                } catch (e: Throwable) {
                    Log.e(TAG, "Error in refreshAllAsync: ${e.message}")
                }
            }
        }

        fun refreshAll(
            context: Context,
            candidateIds: IntArray? = null,
            interactive: Boolean = false,
        ): Boolean {
            return try {
                val appContext = context.applicationContext ?: context
                val prefs = appContext.getSharedPreferences(
                    WidgetItemRenderer.PREFS_NAME,
                    Context.MODE_PRIVATE,
                )
                val appWidgetManager = AppWidgetManager.getInstance(appContext)
                val widgetIds = resolveAllWidgetIds(appContext, appWidgetManager, candidateIds)
                HomeNoteWidgetProvider().updateWidgets(
                    context = appContext,
                    appWidgetManager = appWidgetManager,
                    appWidgetIds = widgetIds,
                    widgetData = prefs,
                    interactive = interactive,
                )
            } catch (e: Throwable) {
                Log.e(TAG, "Error in refreshAll: ${e.message}")
                false
            }
        }

        private fun widgetOptions(
            appWidgetManager: AppWidgetManager,
            widgetId: Int,
        ): Bundle {
            if (widgetId == AppWidgetManager.INVALID_APPWIDGET_ID) return Bundle.EMPTY
            return try {
                appWidgetManager.getAppWidgetOptions(widgetId)
            } catch (_: Throwable) {
                Bundle.EMPTY
            }
        }

        internal fun usesGrid(options: Bundle, prefs: SharedPreferences, widgetId: Int): Boolean =
            (prefs.all["widget_grid_$widgetId"] as? Boolean)
                ?: (options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH) >= 300)

        // The original provider shipped a single RemoteViews per widget ID.
        // Only opt into a size map when the host actually advertises multiple
        // heights. Xiaomi launchers can keep showing a stale map after a tap.
        @Suppress("DEPRECATION")
        internal fun useSizeMap(
            options: Bundle,
            manufacturer: String = Build.MANUFACTURER,
            brand: String = Build.BRAND,
        ): Boolean {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return false
            val xiaomi = listOf("xiaomi", "redmi", "poco")
            if (manufacturer.lowercase() in xiaomi || brand.lowercase() in xiaomi) return false
            val sizes = options.getParcelableArrayList<SizeF>(AppWidgetManager.OPTION_APPWIDGET_SIZES)
                ?: return false
            return sizes.map { it.height }.distinct().size > 1
        }

        internal fun requiredHeightDp(rows: Int, needsPager: Boolean): Int =
            (if (needsPager) CHROME_HEIGHT_DP else CHROME_HEIGHT_DP - PAGINATION_HEIGHT_DP) +
                rows.coerceAtLeast(1) * CARD_ROW_HEIGHT_DP

        internal fun responsivePageSizes(
            options: Bundle,
            grid: Boolean,
            itemCount: Int,
        ): LinkedHashMap<Float, Int> {
            val cols = if (grid) 2 else 1
            val maxSlots = if (grid) {
                (GRID_ROW_IDS.size * 2).coerceAtMost(SLOT_IDS.size)
            } else {
                SLOT_IDS.size
            }
            val optionsPageSize = resolvePageSize(options, grid, itemCount)
            val result = LinkedHashMap<Float, Int>()
            if (itemCount <= 0) {
                result[1f] = optionsPageSize.coerceAtLeast(cols)
                return result
            }
            val optionsRows = ((optionsPageSize + cols - 1) / cols).coerceAtLeast(1)
            val maxRows = minOf(MAX_RESPONSIVE_ROWS, maxOf(optionsRows + 1, 3))
            var previousPageSize = -1
            for (rows in 1..maxRows) {
                val pageSize = (rows * cols).coerceAtMost(maxSlots)
                if (pageSize == previousPageSize) break
                val needsPager = itemCount > pageSize
                val threshold = if (result.isEmpty()) {
                    1f
                } else {
                    (requiredHeightDp(rows, needsPager) + BUCKET_HEIGHT_SAFETY_DP).toFloat()
                }
                result[threshold] = pageSize
                previousPageSize = pageSize
                if (!needsPager) break
            }
            if (optionsPageSize > previousPageSize && previousPageSize < itemCount) {
                val extraRows = (optionsPageSize + cols - 1) / cols
                val needsPager = itemCount > optionsPageSize
                val threshold = (requiredHeightDp(extraRows, needsPager) + BUCKET_HEIGHT_SAFETY_DP).toFloat()
                result[threshold] = optionsPageSize
            }
            return result
        }

        internal fun resolvePageSize(options: Bundle, grid: Boolean, itemCount: Int? = null): Int {
            val height = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT)
            fun capacity(chrome: Int): Int {
                val rows = if (height <= 0) 1 else
                    (height - chrome).coerceAtLeast(0) / CARD_ROW_HEIGHT_DP
                return if (grid) (rows.coerceAtMost(GRID_ROW_IDS.size) * 2)
                    .coerceAtMost(SLOT_IDS.size)
                    else rows.coerceAtMost(SLOT_IDS.size)
            }
            // Do not create an extra page just to reserve space for its own controls.
            val withoutPager = capacity(CHROME_HEIGHT_DP - PAGINATION_HEIGHT_DP)
            if (itemCount != null && itemCount <= withoutPager) return withoutPager
            return capacity(CHROME_HEIGHT_DP)
        }

        internal fun buildActivityPendingIntent(
            context: Context,
            requestCode: Int,
            uriString: String,
            extraNoteId: String? = null,
        ): PendingIntent {
            val intent = Intent(context, MainActivity::class.java).apply {
                action = Intent.ACTION_VIEW
                data = Uri.parse(uriString)
                setPackage(context.packageName)
                addFlags(
                    Intent.FLAG_ACTIVITY_NEW_TASK or
                        Intent.FLAG_ACTIVITY_CLEAR_TOP,
                )
                if (uriString == "notecaller://natural_note") {
                    addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP)
                    putExtra(NaturalNoteWidgetProvider.EXTRA_QUICK_NOTE, true)
                }
                if (extraNoteId != null) {
                    putExtra("note_id", extraNoteId)
                }
            }
            return activityPendingIntent(context, requestCode, intent)
        }

        private fun activityPendingIntent(context: Context, requestCode: Int, intent: Intent): PendingIntent {
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.VANILLA_ICE_CREAM) {
                try {
                    val options = ActivityOptions.makeBasic().apply {
                        setPendingIntentCreatorBackgroundActivityStartMode(
                            ActivityOptions.MODE_BACKGROUND_ACTIVITY_START_ALLOWED,
                        )
                    }
                    return PendingIntent.getActivity(
                        context,
                        requestCode,
                        intent,
                        flags,
                        options.toBundle(),
                    )
                } catch (e: Throwable) {
                    Log.w(TAG, "Falling back to standard PendingIntent.getActivity: ${e.message}")
                }
            }
            return PendingIntent.getActivity(context, requestCode, intent, flags)
        }

        internal fun buildCommandPendingIntent(
            context: Context,
            requestCode: Int,
            actionName: String,
            widgetId: Int,
            widgetIds: IntArray,
            pageSize: Int = 0,
        ): PendingIntent {
            val intent = Intent(context, HomeNoteWidgetProvider::class.java).apply {
                action = actionName
                setPackage(context.packageName)
                addFlags(Intent.FLAG_RECEIVER_FOREGROUND or Intent.FLAG_INCLUDE_STOPPED_PACKAGES)
                putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widgetId)
                putExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS, widgetIds)
                if (pageSize > 0) {
                    putExtra(EXTRA_PAGE_SIZE, pageSize)
                }
            }
            return PendingIntent.getBroadcast(
                context,
                requestCode,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }

        private fun buildItemBadges(item: WidgetItemRenderer.WidgetNoteItem): String {
            val sb = StringBuilder(16)
            if (item.hasText) sb.append("📝")
            if (item.hasVoice) {
                if (sb.isNotEmpty()) sb.append(' ')
                sb.append("🎤")
            }
            if (item.hasAudio) {
                if (sb.isNotEmpty()) sb.append(' ')
                sb.append("🎵")
            }
            if (item.hasImage) {
                if (sb.isNotEmpty()) sb.append(' ')
                sb.append("🖼")
            }
            if (item.hasVideo) {
                if (sb.isNotEmpty()) sb.append(' ')
                sb.append("🎬")
            }
            if (item.hasLink) {
                if (sb.isNotEmpty()) sb.append(' ')
                sb.append("🔗")
            }
            if (item.hasRingtone) {
                if (sb.isNotEmpty()) sb.append(' ')
                sb.append("🔔")
            }
            return sb.toString()
        }
    }

    override fun onEnabled(context: Context) {
        initializeTab(context)
        refreshAll(context)
    }

    private fun initializeTab(context: Context) {
        try {
            val appContext = context.applicationContext ?: context
            val prefs = appContext.getSharedPreferences(
                WidgetItemRenderer.PREFS_NAME,
                Context.MODE_PRIVATE,
            )
            if (!prefs.contains(WidgetItemRenderer.KEY_WIDGET_TAB)) {
                WidgetItemRenderer.setCurrentTab(appContext, "active")
            }
        } catch (e: Throwable) {
            Log.e(TAG, "Error in onEnabled: ${e.message}")
        }
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: Bundle,
    ) {
        val prefs = context.getSharedPreferences(WidgetItemRenderer.PREFS_NAME, Context.MODE_PRIVATE)
        updateWidgets(context, appWidgetManager, intArrayOf(appWidgetId), prefs, appWidgetId to newOptions)
    }

    override fun onRestored(
        context: Context,
        oldWidgetIds: IntArray?,
        newWidgetIds: IntArray?,
    ) {
        refreshAll(context, newWidgetIds)
    }

    // A launcher can recreate the host view after the first update. Re-read
    // IDs, dimensions, access and notes once after placement. Never replay
    // an old RemoteViews or a user's tab/page command.
    private fun publishOnBind(context: Context, ids: IntArray?, initialize: Boolean = false) {
        fun publish() {
            if (initialize) initializeTab(context)
            refreshAll(context, ids)
        }
        val pending = goAsync()
        if (pending == null) {
            publish()
            return
        }
        syncExecutor.execute {
            try {
                publish()
                recheckHost(context, HOST_SETTLE_MS)
            } finally {
                // Let queued button presses through without waiting 1.2 seconds.
                pending.finish()
            }
        }
    }

    // NOTE: Intentionally do NOT call super.onReceive(context, intent) to avoid
    // R8 MemberRebindingAnalysis abstract BroadcastReceiver.onReceive issues in release APKs.
    override fun onReceive(context: Context, intent: Intent) {
        // Also accept broadcasts from widgets installed before this upgrade.
        handleWidgetIntent(context, intent)
    }

    internal fun handleWidgetIntent(context: Context, intent: Intent) {
        try {
            val appContext = context.applicationContext ?: context
            val widgetId = intent.getIntExtra(
                AppWidgetManager.EXTRA_APPWIDGET_ID,
                AppWidgetManager.INVALID_APPWIDGET_ID,
            )
            val arrayIds = intent.getIntArrayExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS)
            val extraIds = if (widgetId != AppWidgetManager.INVALID_APPWIDGET_ID) {
                (arrayIds ?: IntArray(0)) + widgetId
            } else {
                arrayIds
            }
            if (intent.action in arrayOf(
                    ACTION_TAB_ACTIVE, ACTION_TAB_PAST, ACTION_TOGGLE_LAYOUT,
                    ACTION_PAGE_PREV, ACTION_PAGE_NEXT,
                ) && !WidgetPremiumGate.isUnlocked(appContext)
            ) {
                refreshAll(appContext, extraIds)
                return
            }
            when (intent.action) {
                ACTION_TAB_ACTIVE, ACTION_TAB_PAST -> {
                    val nextTab = if (intent.action == ACTION_TAB_ACTIVE) "active" else "past"
                    WidgetItemRenderer.setCurrentTab(appContext, nextTab)
                    cancelPendingRecheck()
                    refreshAll(appContext, extraIds, interactive = true)
                }
                ACTION_TOGGLE_LAYOUT -> {
                    val manager = AppWidgetManager.getInstance(appContext)
                    val targetId = if (widgetId > 0) {
                        widgetId
                    } else {
                        resolveAllWidgetIds(appContext, manager, extraIds).firstOrNull() ?: 0
                    }
                    val prefs = appContext.getSharedPreferences(WidgetItemRenderer.PREFS_NAME, Context.MODE_PRIVATE)
                    val options = widgetOptions(manager, targetId)
                    prefs.edit().putBoolean("widget_grid_$targetId", !usesGrid(options, prefs, targetId)).commit()
                    cancelPendingRecheck()
                    refreshAll(appContext, extraIds, interactive = true)
                }
                ACTION_PAGE_PREV, ACTION_PAGE_NEXT -> {
                    val delta = if (intent.action == ACTION_PAGE_NEXT) 1 else -1
                    val explicitPageSize = intent.getIntExtra(EXTRA_PAGE_SIZE, 0)
                    val pageSize = if (explicitPageSize > 0) {
                        explicitPageSize
                    } else {
                        val appWidgetManager = AppWidgetManager.getInstance(appContext)
                        val targetId = if (widgetId != AppWidgetManager.INVALID_APPWIDGET_ID) {
                            widgetId
                        } else {
                            resolveAllWidgetIds(appContext, appWidgetManager, extraIds).firstOrNull() ?: 0
                        }
                        val prefs = appContext.getSharedPreferences(WidgetItemRenderer.PREFS_NAME, Context.MODE_PRIVATE)
                        val options = widgetOptions(appWidgetManager, targetId)
                        resolvePageSize(options, usesGrid(options, prefs, targetId),
                            WidgetItemRenderer.loadSnapshot(appContext).items.size)
                    }
                    if (pageSize > 0) {
                        WidgetItemRenderer.stepPage(appContext, delta, pageSize)
                    }
                    cancelPendingRecheck()
                    refreshAll(appContext, extraIds, interactive = true)
                }
                ACTION_REFRESH -> {
                    cancelPendingRecheck()
                    refreshAll(appContext, extraIds)
                }
                ACTION_ENABLE_AND_UPDATE -> publishOnBind(appContext, extraIds, initialize = true)
                AppWidgetManager.ACTION_APPWIDGET_UPDATE,
                ACTION_MIUI_APPWIDGET_UPDATE -> {
                    publishOnBind(appContext, extraIds)
                }
                AppWidgetManager.ACTION_APPWIDGET_ENABLED -> {
                    onEnabled(appContext)
                }
                AppWidgetManager.ACTION_APPWIDGET_OPTIONS_CHANGED -> {
                    val extras = intent.extras
                    if (widgetId != AppWidgetManager.INVALID_APPWIDGET_ID) {
                        val options = extras?.getBundle(
                            AppWidgetManager.EXTRA_APPWIDGET_OPTIONS,
                        ) ?: Bundle()
                        onAppWidgetOptionsChanged(
                            appContext,
                            AppWidgetManager.getInstance(appContext),
                            widgetId,
                            options,
                        )
                    } else {
                        refreshAll(appContext, extraIds)
                    }
                }
                AppWidgetManager.ACTION_APPWIDGET_DELETED -> {
                    val id = intent.getIntExtra(
                        AppWidgetManager.EXTRA_APPWIDGET_ID,
                        AppWidgetManager.INVALID_APPWIDGET_ID,
                    )
                    if (id != AppWidgetManager.INVALID_APPWIDGET_ID) {
                        appContext.getSharedPreferences(WidgetItemRenderer.PREFS_NAME, Context.MODE_PRIVATE)
                            .edit().remove("widget_grid_$id").remove("widget_base_$id")
                            .remove("widget_revision_$id").remove("widget_command_$id").apply()
                        onDeleted(appContext, intArrayOf(id))
                    }
                }
                AppWidgetManager.ACTION_APPWIDGET_DISABLED -> {
                    onDisabled(appContext)
                }
                AppWidgetManager.ACTION_APPWIDGET_RESTORED -> {
                    publishOnBind(appContext, extraIds)
                }
                Intent.ACTION_BOOT_COMPLETED,
                Intent.ACTION_USER_UNLOCKED,
                Intent.ACTION_MY_PACKAGE_REPLACED -> publishOnBind(appContext, extraIds)
                Intent.ACTION_LOCALE_CHANGED,
                Intent.ACTION_TIME_CHANGED,
                Intent.ACTION_TIMEZONE_CHANGED,
                "android.intent.action.QUICKBOOT_POWERON" -> {
                    refreshAll(appContext)
                }
                else -> {
                    // Catch-all for any OEM-specific widget refresh broadcast
                    refreshAll(appContext, extraIds)
                }
            }
        } catch (e: Throwable) {
            Log.e(TAG, "Widget broadcast failed: ${intent.action}", e)
        }
    }

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        val appContext = context.applicationContext ?: context
        val prefs = appContext.getSharedPreferences(
            WidgetItemRenderer.PREFS_NAME,
            Context.MODE_PRIVATE,
        )
        updateWidgets(appContext, appWidgetManager, appWidgetIds, prefs)
    }

    fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        updateWidgets(context, appWidgetManager, appWidgetIds, widgetData)
    }

    private fun updateWidgets(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
        resizedWidget: Pair<Int, Bundle>? = null,
        interactive: Boolean = false,
    ): Boolean {
        return synchronized(refreshLock) {
            val unlocked = WidgetPremiumGate.isUnlocked(context)
            try {
                if (!unlocked) {
                    val locked = WidgetPremiumGate.lockedViews(context)
                    val lockedIds = resolveAllWidgetIds(context, appWidgetManager, appWidgetIds)
                    if (lockedIds.isEmpty()) {
                        appWidgetManager.updateAppWidget(
                            ComponentName(context, HomeNoteWidgetProvider::class.java), locked,
                        )
                    } else {
                        lockedIds.forEach {
                            widgetData.edit().remove("widget_base_$it").apply()
                            appWidgetManager.updateAppWidget(it, locked)
                        }
                    }
                    return@synchronized true
                }
                val resolvedIds = resolveAllWidgetIds(context, appWidgetManager, appWidgetIds)
                val snapshot = WidgetItemRenderer.loadSnapshot(context)
                val displayFormatter = WidgetItemRenderer.newDisplayFormatter(snapshot.appLocale)

                if (resolvedIds.isEmpty()) {
                    // MIUI / HyperOS fallback: even if getAppWidgetIds momentarily returns empty,
                    // push the latest RemoteViews by ComponentName so active instances update immediately.
                    try {
                        val component = ComponentName(context, HomeNoteWidgetProvider::class.java)
                        val grid = usesGrid(Bundle.EMPTY, widgetData, 0)
                        val views = buildAdaptiveWidgetRemoteViews(
                            context = context,
                            widgetId = 0,
                            resolvedIds = IntArray(0),
                            snapshot = snapshot,
                            widgetData = widgetData,
                            displayFormatter = displayFormatter,
                            options = Bundle.EMPTY,
                            grid = grid,
                        )
                        appWidgetManager.updateAppWidget(component, views)
                    } catch (e: Throwable) {
                        Log.e(TAG, "ComponentName fallback update failed", e)
                        appWidgetManager.updateAppWidget(
                            ComponentName(context, HomeNoteWidgetProvider::class.java),
                            buildFallbackRemoteViews(context, 0),
                        )
                    }
                    return@synchronized true
                }

                var publishedAll = true
                resolvedIds.forEach { widgetId ->
                    try {
                        val options = resizedWidget?.takeIf { it.first == widgetId }?.second
                            ?: widgetOptions(appWidgetManager, widgetId)
                        val grid = usesGrid(options, widgetData, widgetId)
                        val views = buildAdaptiveWidgetRemoteViews(
                            context = context,
                            widgetId = widgetId,
                            resolvedIds = resolvedIds,
                            snapshot = snapshot,
                            widgetData = widgetData,
                            displayFormatter = displayFormatter,
                            options = options,
                            grid = grid,
                            narrow = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH) in 1..169,
                        )
                        // Partial updates require a full base for this precise widget.
                        // The host keeps the same control tree across all three commands.
                        val key = "widget_base_$widgetId"
                        val stable = !useSizeMap(options) && views.layoutId in
                            listOf(R.layout.widget_layout_grid_small, R.layout.widget_layout_grid) &&
                            snapshot.privacyMode == PrivacyWidgetRedactor.FULL
                        val previous = widgetData.getInt(key, 0)
                        val next = if (stable) views.layoutId else 0
                        val patched = interactive && stable && previous == next && runCatching {
                            appWidgetManager.partiallyUpdateAppWidget(intArrayOf(widgetId), views)
                        }.onFailure { Log.w(TAG, "Partial update rejected for $widgetId", it) }.isSuccess
                        if (!patched) {
                            appWidgetManager.updateAppWidget(widgetId, views)
                            if (previous != next) widgetData.edit().putInt(key, next).apply()
                        }
                    } catch (e: Throwable) {
                        widgetData.edit().remove("widget_base_$widgetId").apply()
                        Log.e(TAG, "Error updating widget $widgetId", e)
                        try {
                            val fallback = buildFallbackRemoteViews(context, widgetId)
                            appWidgetManager.updateAppWidget(widgetId, fallback)
                        } catch (fallbackError: Throwable) {
                            Log.e(TAG, "Recovery update failed for $widgetId", fallbackError)
                            publishedAll = false
                        }
                    }
                }
                publishedAll
            } catch (e: Throwable) {
                Log.e(TAG, "Error in updateWidgets", e)
                // Snapshot/preferences failures happen before the per-widget guard.
                // Still publish an interactive recovery view to every known instance.
                val recoveryIds = resolveAllWidgetIds(context, appWidgetManager, appWidgetIds)
                if (recoveryIds.isEmpty()) {
                    try {
                        appWidgetManager.updateAppWidget(
                            ComponentName(context, HomeNoteWidgetProvider::class.java),
                            if (unlocked) buildFallbackRemoteViews(context, 0)
                            else WidgetPremiumGate.lockedViews(context),
                        )
                    } catch (fallbackError: Throwable) {
                        Log.e(TAG, "Component recovery update failed", fallbackError)
                    }
                }
                recoveryIds.forEach { widgetId ->
                    widgetData.edit().remove("widget_base_$widgetId").apply()
                    try {
                        appWidgetManager.updateAppWidget(
                            widgetId,
                            if (unlocked) buildFallbackRemoteViews(context, widgetId)
                            else WidgetPremiumGate.lockedViews(context),
                        )
                    } catch (fallbackError: Throwable) {
                        Log.e(TAG, "Recovery update failed for $widgetId", fallbackError)
                    }
                }
                false
            }
        }
    }

    private fun bindQuickActions(context: Context, views: RemoteViews) {
        val shortcuts = arrayOf(
            Triple(R.id.widget_action_note, 6, "notecaller://create_note"),
            Triple(R.id.widget_action_voice, 5, "notecaller://create_note/voice"),
            Triple(R.id.widget_action_image, 4, "notecaller://create_note/camera"),
            Triple(R.id.widget_action_link, 7, "notecaller://create_note/link"),
        )
        shortcuts.forEach { (viewId, requestCode, uri) ->
            views.setOnClickPendingIntent(
                viewId,
                buildActivityPendingIntent(context, requestCode, uri),
            )
        }
    }

    internal fun buildFallbackRemoteViews(
        context: Context,
        widgetId: Int,
        snapshot: WidgetItemRenderer.Snapshot? =
            runCatching { WidgetItemRenderer.loadSnapshot(context) }.getOrNull(),
    ): RemoteViews {
        val locale = snapshot?.appLocale ?: NotificationLocale.languageCode(context)
        val hidden = (snapshot?.privacyMode ?: WidgetItemRenderer.privacyMode(context)) ==
            PrivacyWidgetRedactor.HIDDEN
        val note = if (hidden) null else snapshot?.items?.firstOrNull()
        val labels = when (locale) {
            "en" -> listOf("Note", "Voice", "Photo", "Link", "Active", "Past", "No notes")
            else -> listOf("Not", "Ses", "Resim", "Link", "Aktif", "Geçmiş", "Not yok")
        }
        return RemoteViews(context.packageName, R.layout.widget_initial).apply {
            setViewVisibility(R.id.widget_recovery_controls, View.VISIBLE)
            val controls = intArrayOf(
                R.id.widget_action_note, R.id.widget_action_voice, R.id.widget_action_image,
                R.id.widget_action_link, R.id.widget_tab_active, R.id.widget_tab_past,
            )
            controls.forEachIndexed { index, id -> setTextViewText(id, labels[index]) }
            setTextColor(
                if (snapshot?.currentTab == "past") R.id.widget_tab_past else R.id.widget_tab_active,
                DEFAULT_ACTIVE_ACCENT,
            )
            bindQuickActions(context, this)
            bindTabs(context, this, widgetId, intArrayOf(widgetId))
            val prefs = context.getSharedPreferences(WidgetItemRenderer.PREFS_NAME, Context.MODE_PRIVATE)
            val grid = usesGrid(widgetOptions(AppWidgetManager.getInstance(context), widgetId), prefs, widgetId)
            bindLayoutToggle(context, this, widgetId, intArrayOf(widgetId), grid, locale, recovery = true)
            val title = note?.let { it.title.ifEmpty { it.contactName.ifEmpty { snapshot?.textUntitled.orEmpty() } } }
            val status = if (hidden) PrivacyWidgetRedactor.hiddenTitle(locale) else title ?: labels.last()
            setTextViewText(R.id.widget_initial_status, status)
            val textColor = note?.textColor ?: 0
            val titleColor = note?.titleColor ?: 0
            setTextColor(R.id.widget_initial_status, if (titleColor != 0) titleColor else DEFAULT_TITLE_COLOR)
            setTextColor(R.id.widget_recovery_preview, if (textColor != 0) textColor else DEFAULT_CONTENT_COLOR)
            val preview = note?.textPreview
            setTextViewText(R.id.widget_recovery_preview, preview.orEmpty())
            setViewVisibility(R.id.widget_recovery_preview, if (preview.isNullOrEmpty()) View.GONE else View.VISIBLE)
            setOnClickPendingIntent(
                R.id.widget_empty_view,
                buildActivityPendingIntent(
                    context = context,
                    requestCode = 900 + (widgetId and 0xFF),
                    uriString = if (note == null) "notecaller://open_app" else "notecaller://note/${note.id}",
                    extraNoteId = note?.id,
                ),
            )
        }
    }

    internal fun buildAdaptiveWidgetRemoteViews(
        context: Context,
        widgetId: Int,
        resolvedIds: IntArray,
        snapshot: WidgetItemRenderer.Snapshot,
        widgetData: SharedPreferences,
        displayFormatter: java.text.SimpleDateFormat,
        options: Bundle,
        grid: Boolean,
        narrow: Boolean = false,
    ): RemoteViews {
        val defaultPageSize = resolvePageSize(options, grid, snapshot.items.size)
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S || !useSizeMap(options)) {
            return buildWidgetRemoteViews(
                context = context,
                widgetId = widgetId,
                resolvedIds = resolvedIds,
                snapshot = snapshot,
                widgetData = widgetData,
                displayFormatter = displayFormatter,
                pageSize = defaultPageSize,
                useHostPageSize = true,
                // Size the common hierarchy for either tab, even on an empty last page.
                sharedRows = resolvePageSize(options, grid = false, itemCount = 0),
                grid = grid,
                narrow = narrow,
            )
        }
        val buckets = responsivePageSizes(options, grid, snapshot.items.size)
        if (buckets.size <= 1) {
            val singlePageSize = buckets.values.firstOrNull() ?: defaultPageSize
            return buildWidgetRemoteViews(
                context = context,
                widgetId = widgetId,
                resolvedIds = resolvedIds,
                snapshot = snapshot,
                widgetData = widgetData,
                displayFormatter = displayFormatter,
                pageSize = singlePageSize,
                grid = grid,
                narrow = narrow,
            )
        }
        val sized = LinkedHashMap<SizeF, RemoteViews>(buckets.size)
        buckets.forEach { (minHeightDp, pageSize) ->
            sized[SizeF(1f, minHeightDp)] = buildWidgetRemoteViews(
                context = context,
                widgetId = widgetId,
                resolvedIds = resolvedIds,
                snapshot = snapshot,
                widgetData = widgetData,
                displayFormatter = displayFormatter,
                pageSize = pageSize,
                grid = grid,
                narrow = narrow,
            )
        }
        return RemoteViews(sized)
    }

    internal fun buildWidgetRemoteViews(
        context: Context,
        widgetId: Int,
        resolvedIds: IntArray,
        snapshot: WidgetItemRenderer.Snapshot,
        widgetData: SharedPreferences,
        displayFormatter: java.text.SimpleDateFormat,
        pageSize: Int,
        grid: Boolean = false,
        narrow: Boolean = false,
        useHostPageSize: Boolean = false,
        sharedRows: Int = 0,
    ): RemoteViews {
        if (pageSize == 0) return buildFallbackRemoteViews(context, widgetId, snapshot)
        val currentTab = snapshot.currentTab
        val appLocale = snapshot.appLocale
        val items = snapshot.items
        val isEmpty = items.isEmpty()
        val titleOnly = snapshot.privacyMode == PrivacyWidgetRedactor.TITLE_ONLY
        val hidden = snapshot.privacyMode == PrivacyWidgetRedactor.HIDDEN

        // A single-size host can keep the same weighted row in both modes.
        // With the second cell GONE the first cell takes the full row.
        // Very tall list hosts still have the original 25 independent slots.
        val shared = sharedRows in 1 until GRID_ROW_IDS.size
        val twoCellRows = shared || grid
        val small = if (shared) sharedRows <= SMALL_SLOT_COUNT / 2
            else minOf(pageSize, items.size) <= SMALL_SLOT_COUNT
        val layout = when {
            small && twoCellRows -> R.layout.widget_layout_grid_small
            small -> R.layout.widget_layout_small
            twoCellRows -> R.layout.widget_layout_grid
            else -> R.layout.widget_layout
        }
        val slotCount = if (small) SMALL_SLOT_COUNT else SLOT_IDS.size
        val rowCount = (slotCount + 1) / 2
        return RemoteViews(context.packageName, layout).apply {
            // 1. Localized quick action labels & tab labels with live counts
            val activeBase = when (appLocale) {
                "en" -> "Active"
                else -> "Aktif"
            }
            val pastBase = when (appLocale) {
                "en" -> "Past"
                else -> "Geçmiş"
            }
            val activeLabel = if (snapshot.activeCount > 0) {
                "$activeBase (${snapshot.activeCount})"
            } else {
                activeBase
            }
            val pastLabel = if (snapshot.pastCount > 0) {
                "$pastBase (${snapshot.pastCount})"
            } else {
                pastBase
            }
            setTextViewText(R.id.widget_tab_active_text, activeLabel)
            setTextViewText(R.id.widget_tab_past_text, pastLabel)
            val iconVisibility = if (narrow) View.GONE else View.VISIBLE
            setViewVisibility(R.id.widget_tab_active_icon, iconVisibility)
            setViewVisibility(R.id.widget_tab_past_icon, iconVisibility)

            val actionLabels = when (appLocale) {
                "en" -> listOf("Note", "Voice", "Photo", "Link")
                else -> listOf("Not", "Ses", "Resim", "Link")
            }
            val actionIds = intArrayOf(
                R.id.widget_action_note, R.id.widget_action_voice,
                R.id.widget_action_image, R.id.widget_action_link,
            )
            actionLabels.forEachIndexed { index, label ->
                setContentDescription(actionIds[index], label)
            }

            // 2. Populate static pre-declared slots (zero addView / ListView / RemoteViewsService)
            if (isEmpty) {
                setViewVisibility(R.id.widget_items_wrapper, View.GONE)
                setViewVisibility(R.id.widget_empty_view, View.VISIBLE)

                val otherTabCount = if (currentTab == "active") {
                    snapshot.pastCount
                } else {
                    snapshot.activeCount
                }
                val emptyTitle = when {
                    hidden -> PrivacyWidgetRedactor.hiddenTitle(appLocale)
                    appLocale == "en" -> if (currentTab == "active") "No Active Notes" else "No Past Notes"
                    else -> if (currentTab == "active") "Aktif Not Yok" else "Geçmiş Not Yok"
                }
                val emptySub = if (hidden) {
                    PrivacyWidgetRedactor.hiddenSubtitle(appLocale)
                } else if (otherTabCount > 0) {
                    when (appLocale) {
                        "en" -> if (currentTab == "active") {
                            "$otherTabCount notes in Past tab"
                        } else {
                            "$otherTabCount notes in Active tab"
                        }
                        else -> if (currentTab == "active") {
                            "Geçmiş sekmesinde $otherTabCount not var"
                        } else {
                            "Aktif sekmesinde $otherTabCount not var"
                        }
                    }
                } else {
                    when (appLocale) {
                        "en" -> "Tap to open app & sync"
                        else -> "Uygulamayı açmak için dokunun"
                    }
                }
                setTextViewText(R.id.widget_text_empty, emptyTitle)
                setTextViewText(R.id.widget_text_empty_sub, emptySub)
                setOnClickPendingIntent(
                    R.id.widget_empty_view,
                    buildActivityPendingIntent(
                        context = context,
                        requestCode = 800 + (widgetId and 0xFF),
                        uriString = "notecaller://open_app",
                    ),
                )
            } else {
                val safePageSize = pageSize.coerceIn(1, SLOT_IDS.size)
                val totalPages = (items.size + safePageSize - 1) / safePageSize
                val rawPage = WidgetItemRenderer.getCurrentPage(widgetData, currentTab)
                val clampedPage = rawPage.coerceIn(0, (totalPages - 1).coerceAtLeast(0))
                val startIndex = clampedPage * safePageSize
                val endIndex = minOf(startIndex + safePageSize, items.size)
                val visibleCount = endIndex - startIndex
                if (twoCellRows) {
                    val columns = if (grid) 2 else 1
                    for (index in 0 until rowCount) {
                        setViewVisibility(GRID_ROW_IDS[index],
                            if (index * columns < visibleCount) View.VISIBLE else View.GONE)
                    }
                }

                for (slotIndex in 0 until slotCount) {
                    val slot = SLOT_IDS[slotIndex]
                    if (shared && !grid && slotIndex % 2 != 0) {
                        setViewVisibility(slot.root, View.GONE)
                        continue
                    }
                    val itemIndex = if (shared && !grid) slotIndex / 2 else slotIndex
                    if (itemIndex < visibleCount) {
                        val item = items[startIndex + itemIndex]
                        setViewVisibility(slot.root, View.VISIBLE)

                        val displayTitle = when {
                            item.title.isNotEmpty() && item.contactName.isNotEmpty() &&
                                !item.title.equals(item.contactName, ignoreCase = true) ->
                                "${item.title} • ${item.contactName}"
                            item.title.isNotEmpty() -> item.title
                            item.contactName.isNotEmpty() -> item.contactName
                            else -> snapshot.textUntitled
                        }
                        setTextViewText(slot.title, displayTitle)
                        val titleColor = if (item.titleColor != 0) item.titleColor else DEFAULT_TITLE_COLOR
                        setTextColor(slot.title, titleColor)

                        val displayContent = when {
                            titleOnly -> ""
                            item.textPreview.isEmpty() || item.textPreview == "null" -> snapshot.textMediaNote
                            else -> item.textPreview
                        }
                        setViewVisibility(slot.content, if (titleOnly) View.GONE else View.VISIBLE)
                        setTextViewText(slot.content, displayContent)
                        val contentColor = if (item.textColor != 0) {
                            item.textColor
                        } else {
                            DEFAULT_CONTENT_COLOR
                        }
                        setTextColor(slot.content, contentColor)
                        setViewVisibility(
                            slot.pin,
                            if (!titleOnly && item.isPinned) View.VISIBLE else View.GONE,
                        )

                        val activeAccent = if (item.hasCustomColor && item.accentColor != 0) {
                            item.accentColor
                        } else {
                            DEFAULT_ACTIVE_ACCENT
                        }
                        if (!titleOnly && item.alarmEpochMs > 0L) {
                            val formattedTime = displayFormatter.format(Date(item.alarmEpochMs))
                            if (currentTab == "past") {
                                setTextViewText(slot.date, if (grid) formattedTime else "${snapshot.textPassed} • $formattedTime")
                                setTextColor(slot.date, DEFAULT_PAST_ACCENT)
                            } else {
                                setTextViewText(slot.date, formattedTime)
                                setTextColor(slot.date, activeAccent)
                            }
                        } else {
                            setTextViewText(slot.date, "")
                        }

                        setImageViewResource(
                            slot.badges,
                            if (item.isNotification) {
                                R.drawable.widget_ic_notification
                            } else {
                                R.drawable.widget_ic_call
                            },
                        )
                        setContentDescription(
                            slot.badges,
                            when {
                                titleOnly -> ""
                                snapshot.appLocale == "en" -> if (item.isNotification) "Notification reminder" else "Call reminder"
                                else -> if (item.isNotification) "Bildirim hatırlatması" else "Arama hatırlatması"
                            },
                        )
                        setViewVisibility(slot.badges, if (titleOnly) View.GONE else View.VISIBLE)
                        setViewVisibility(slot.repeat, if (!titleOnly && item.isRepeating) View.VISIBLE else View.GONE)
                        val metaBadges = if (titleOnly) "" else buildItemBadges(item)
                        setTextViewText(slot.metaBadges, metaBadges)
                        setTextColor(slot.metaBadges, activeAccent)
                        setViewVisibility(
                            slot.metaBadges,
                            if (metaBadges.isEmpty()) View.GONE else View.VISIBLE,
                        )

                        val cardPendingIntent = buildActivityPendingIntent(
                            context = context,
                            requestCode = 10000 + ((widgetId and 0xFF) * SLOT_IDS.size) + slotIndex,
                            uriString = "notecaller://note/${item.id}",
                            extraNoteId = item.id,
                        )
                        setOnClickPendingIntent(slot.root, cardPendingIntent)
                    } else {
                        val gridPlaceholder = grid && slotIndex == visibleCount && visibleCount % 2 != 0
                        setViewVisibility(slot.root, if (gridPlaceholder) View.INVISIBLE else View.GONE)
                    }
                }

                setViewVisibility(R.id.widget_items_wrapper, View.VISIBLE)
                setViewVisibility(R.id.widget_empty_view, View.GONE)

                if (totalPages > 1) {
                    val pageSlotCode = widgetId * 32 + safePageSize
                    setViewVisibility(R.id.widget_pagination_bar, View.VISIBLE)
                    setTextViewText(
                        R.id.widget_page_indicator,
                        "${clampedPage + 1} / $totalPages",
                    )
                    setOnClickPendingIntent(
                        R.id.widget_page_prev,
                        buildCommandPendingIntent(
                            context = context,
                            requestCode = if (useHostPageSize) 4000 + widgetId else 40_000 + pageSlotCode,
                            actionName = ACTION_PAGE_PREV,
                            widgetId = widgetId,
                            widgetIds = resolvedIds,
                            pageSize = if (useHostPageSize) 0 else safePageSize,
                        ),
                    )
                    setOnClickPendingIntent(
                        R.id.widget_page_next,
                        buildCommandPendingIntent(
                            context = context,
                            requestCode = if (useHostPageSize) 5000 + widgetId else 50_000 + pageSlotCode,
                            actionName = ACTION_PAGE_NEXT,
                            widgetId = widgetId,
                            widgetIds = resolvedIds,
                            pageSize = if (useHostPageSize) 0 else safePageSize,
                        ),
                    )
                    setOnClickPendingIntent(
                        R.id.widget_page_indicator,
                        buildCommandPendingIntent(
                            context = context,
                            requestCode = 6000 + widgetId,
                            actionName = ACTION_REFRESH,
                            widgetId = widgetId,
                            widgetIds = resolvedIds,
                        ),
                    )
                } else {
                    setViewVisibility(R.id.widget_pagination_bar, View.GONE)
                }
            }

            // 3. Quick action buttons (explicit MainActivity, Android 14+ BAL creator opt-in)
            bindQuickActions(context, this)

            bindTabs(context, this, widgetId, resolvedIds)
            bindLayoutToggle(context, this, widgetId, resolvedIds, grid, appLocale)

            // Tab visual state
            if (currentTab == "active") {
                setImageViewResource(R.id.widget_tab_active_background, R.drawable.widget_tab_pressed)
                setImageViewResource(R.id.widget_tab_active_icon, R.drawable.ic_tab_active_orange)
                setTextColor(R.id.widget_tab_active_text, 0xFFF5A623.toInt())
                setImageViewResource(R.id.widget_tab_past_background, R.drawable.widget_tab_raised)
                setImageViewResource(R.id.widget_tab_past_icon, R.drawable.ic_tab_past_grey)
                setTextColor(R.id.widget_tab_past_text, 0xFF9E9E9E.toInt())
            } else {
                setImageViewResource(R.id.widget_tab_active_background, R.drawable.widget_tab_raised)
                setImageViewResource(R.id.widget_tab_active_icon, R.drawable.ic_tab_active_grey)
                setTextColor(R.id.widget_tab_active_text, 0xFF9E9E9E.toInt())
                setImageViewResource(R.id.widget_tab_past_background, R.drawable.widget_tab_pressed)
                setImageViewResource(R.id.widget_tab_past_icon, R.drawable.ic_tab_past_orange)
                setTextColor(R.id.widget_tab_past_text, 0xFFF5A623.toInt())
            }
        }
    }

    private fun bindLayoutToggle(
        context: Context,
        views: RemoteViews,
        widgetId: Int,
        resolvedIds: IntArray,
        grid: Boolean,
        locale: String,
        recovery: Boolean = false,
    ) {
        val label = when (locale) {
            "en" -> if (grid) "Show list" else "Show grid"
            else -> if (grid) "Listeyi göster" else "Izgarayı göster"
        }
        if (recovery) {
            views.setTextViewText(R.id.widget_layout_toggle, label)
        } else {
            views.setImageViewResource(
                R.id.widget_layout_toggle,
                if (grid) R.drawable.widget_ic_list else R.drawable.widget_ic_grid,
            )
            views.setContentDescription(R.id.widget_layout_toggle, label)
        }
        views.setOnClickPendingIntent(
            R.id.widget_layout_toggle,
            buildCommandPendingIntent(context, widgetId, ACTION_TOGGLE_LAYOUT, widgetId, resolvedIds),
        )
    }

    private fun bindTabs(context: Context, views: RemoteViews, widgetId: Int, resolvedIds: IntArray) {
        views.setOnClickPendingIntent(
            R.id.widget_tab_active,
            buildCommandPendingIntent(context, 2000 + widgetId, ACTION_TAB_ACTIVE, widgetId, resolvedIds),
        )
        views.setOnClickPendingIntent(
            R.id.widget_tab_past,
            buildCommandPendingIntent(context, 3000 + widgetId, ACTION_TAB_PAST, widgetId, resolvedIds),
        )
    }
}
