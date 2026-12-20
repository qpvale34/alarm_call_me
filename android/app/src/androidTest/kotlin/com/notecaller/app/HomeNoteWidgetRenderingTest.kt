package com.notecaller.app

import android.appwidget.AppWidgetProviderInfo
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.ContextWrapper
import android.content.Intent
import android.content.SharedPreferences
import android.graphics.Color
import android.os.Build
import android.os.Bundle
import android.os.Parcel
import android.view.View
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.RemoteViews
import android.widget.TextView
import kotlin.math.roundToInt
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.*
import org.junit.Test

class HomeNoteWidgetRenderingTest {
    @Test
    fun refreshReadsRestoredTabAndPageAfterEarlierNavigation() {
        val base = InstrumentationRegistry.getInstrumentation().targetContext
        val prefs = base.getSharedPreferences("widget_navigation_test", Context.MODE_PRIVATE)
        val context = object : ContextWrapper(base) {
            override fun getSharedPreferences(name: String, mode: Int): SharedPreferences = prefs
        }
        try {
            WidgetItemRenderer.setCurrentTab(context, "past")
            WidgetItemRenderer.setCurrentPage(context, "active", 2)
            assertEquals("past", WidgetItemRenderer.getCurrentTab(prefs))
            assertEquals(2, WidgetItemRenderer.getCurrentPage(prefs, "active"))
            assertTrue(prefs.edit()
                .putString(WidgetItemRenderer.KEY_WIDGET_TAB, "active")
                .putInt(WidgetItemRenderer.KEY_PAGE_ACTIVE, 1)
                .commit())
            assertEquals("active", WidgetItemRenderer.getCurrentTab(prefs))
            assertEquals(1, WidgetItemRenderer.getCurrentPage(prefs, "active"))
        } finally {
            prefs.edit().clear().commit()
        }
    }

    @Test
    fun declaredInitialLayoutInflatesAndGridCanRenderAtUnknownWidth() {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val context = instrumentation.targetContext
        val providerInfo = AppWidgetManager.getInstance(context).installedProviders.single {
            it.provider.className == HomeNoteWidgetProvider::class.java.name
        }
        val prefs = context.getSharedPreferences("widget_grid_rendering_test", Context.MODE_PRIVATE)
        try {
            val widgetId = 42
            val options = Bundle().apply {
                putInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 300)
            }
            assertFalse(HomeNoteWidgetProvider.usesGrid(options, prefs, widgetId))
            prefs.edit().putBoolean("widget_grid_$widgetId", true).commit()
            val grid = HomeNoteWidgetProvider.usesGrid(options, prefs, widgetId)
            assertTrue(grid)
            assertFalse(HomeNoteWidgetProvider.usesGrid(options, prefs, widgetId + 1))
            val pageSize = HomeNoteWidgetProvider.resolvePageSize(options, grid)
            assertEquals(2, pageSize)
            val snapshot = WidgetItemRenderer.loadSnapshot(context).copy(
                appLocale = "en",
                currentTab = "active",
                activeCount = 3,
                items = (1..3).map { index ->
                    WidgetItemRenderer.WidgetNoteItem(
                        id = "$index", title = "Note $index", contactName = "",
                        textPreview = "Preview $index", alarmTimeIso = "", alarmEpochMs = 0L,
                        isEnabled = true, isRepeating = false, isPinned = false,
                        hasText = true, hasVoice = false, hasAudio = false, hasImage = false,
                        hasVideo = false, hasLink = false, hasRingtone = false,
                    )
                },
            )
            val views = HomeNoteWidgetProvider().buildWidgetRemoteViews(
                context, widgetId, intArrayOf(widgetId), snapshot, prefs,
                WidgetItemRenderer.newDisplayFormatter("en"), pageSize, grid,
            )
            instrumentation.runOnMainSync {
                for (layout in intArrayOf(providerInfo.initialLayout, providerInfo.initialKeyguardLayout)) {
                    val initial = RemoteViews(context.packageName, layout).apply(context, null)
                    assertNotNull(initial.background)
                    assertEquals(context.getString(R.string.widget_initial_status),
                        initial.findViewById<TextView>(R.id.widget_initial_status).text.toString())
                }
                val root = views.apply(context, null)
                val density = context.resources.displayMetrics.density
                val width = View.MeasureSpec.makeMeasureSpec((180 * density).roundToInt(), View.MeasureSpec.EXACTLY)
                val height = View.MeasureSpec.makeMeasureSpec((300 * density).roundToInt(), View.MeasureSpec.EXACTLY)
                root.measure(width, height)
                root.layout(0, 0, root.measuredWidth, root.measuredHeight)
                assertNotNull(root.background)
                val items = root.findViewById<View>(R.id.widget_items_container)
                assertNull("Off-page rows should not inflate", root.findViewById<View>(R.id.widget_slot_6))
                val row = root.findViewById<View>(R.id.widget_grid_row_0)
                assertTrue("First card row must fit above pagination", row.bottom <= items.height)
                val content = root.findViewById<View>(R.id.widget_slot_0_content)
                val footer = root.findViewById<View>(R.id.widget_slot_0_date).parent as View
                for (id in intArrayOf(R.id.widget_slot_0_pin, R.id.widget_slot_0_badges,
                    R.id.widget_slot_0_repeat, R.id.widget_slot_0_meta_badges)) {
                    assertSame(footer, root.findViewById<View>(id).parent)
                }
                assertTrue(footer.top >= content.bottom)
                assertTrue(footer.bottom <= root.findViewById<View>(R.id.widget_slot_0).height)
                val toggle = root.findViewById<View>(R.id.widget_layout_toggle)
                val actions = root.findViewById<View>(R.id.widget_action_note).parent as android.view.ViewGroup
                assertEquals(5, actions.childCount)
                assertSame(actions.getChildAt(4), toggle.parent)
                assertTrue(actions.bottom <= root.findViewById<View>(R.id.tab_container).top)
                for (i in 0..3) {
                    val shortcut = actions.getChildAt(i) as android.view.ViewGroup
                    assertEquals(1, shortcut.childCount)
                    assertTrue(!shortcut.contentDescription.isNullOrBlank())
                }
                assertEquals("Note 1", root.findViewById<TextView>(R.id.widget_slot_0_title).text.toString())
                assertEquals("Note 2", root.findViewById<TextView>(R.id.widget_slot_1_title).text.toString())
                assertEquals(View.GONE, root.findViewById<View>(R.id.widget_grid_row_1).visibility)
                assertEquals("1 / 2", root.findViewById<TextView>(R.id.widget_page_indicator).text.toString())
                for (id in intArrayOf(R.id.widget_layout_toggle, R.id.widget_page_next,
                    R.id.widget_tab_active, R.id.widget_tab_past,
                    R.id.widget_action_note, R.id.widget_action_voice,
                    R.id.widget_action_image, R.id.widget_action_link,
                    R.id.widget_slot_1)) {
                    assertTrue("Missing grid click listener: $id", root.findViewById<View>(id).hasOnClickListeners())
                }
                for (id in intArrayOf(R.id.widget_layout_touch_area,
                    R.id.widget_tab_active_icon, R.id.widget_tab_active_text,
                    R.id.widget_tab_past_icon, R.id.widget_tab_past_text,
                    R.id.widget_action_note_icon, R.id.widget_action_voice_icon,
                    R.id.widget_action_image_icon, R.id.widget_action_link_icon,
                    R.id.widget_slot_1_title, R.id.widget_slot_1_content)) {
                    assertFalse("Only the containing control should handle the tap: $id",
                        root.findViewById<View>(id).hasOnClickListeners())
                }
            }
        } finally {
            prefs.edit().clear().commit()
        }
    }

    @Test
    fun resizeFitsMoreThanFiveCardsAndClampsThePage() {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val context = instrumentation.targetContext
        val prefs = context.getSharedPreferences("widget_resize_rendering_test", Context.MODE_PRIVATE)
        val widgetId = 42
        val provider = HomeNoteWidgetProvider()
        val options = Bundle().apply {
            putInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 360)
            putInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 660)
        }
        assertTrue(HomeNoteWidgetProvider.usesGrid(options, prefs, widgetId))
        assertEquals(6, HomeNoteWidgetProvider.resolvePageSize(options, grid = false))
        assertEquals(12, HomeNoteWidgetProvider.resolvePageSize(options, grid = true))
        val snapshot = WidgetItemRenderer.loadSnapshot(context).copy(
            appLocale = "en",
            currentTab = "active",
            activeCount = 9,
            items = (1..9).map { index ->
                WidgetItemRenderer.WidgetNoteItem(
                    id = "$index", title = "Note $index", contactName = "",
                    textPreview = "Preview $index", alarmTimeIso = "", alarmEpochMs = 0L,
                    isEnabled = true, isRepeating = index == 6, isPinned = index == 6,
                    hasText = true, hasVoice = index == 6, hasAudio = false, hasImage = false,
                    hasVideo = false, hasLink = false, hasRingtone = false,
                )
            },
        )
        val formatter = WidgetItemRenderer.newDisplayFormatter("en")
        try {
            prefs.edit().putInt(WidgetItemRenderer.KEY_PAGE_ACTIVE, 0).commit()
            val list = provider.buildWidgetRemoteViews(
                context, widgetId, intArrayOf(widgetId), snapshot, prefs, formatter, pageSize = 6,
            )
            prefs.edit().putInt(WidgetItemRenderer.KEY_PAGE_ACTIVE, 1).commit()
            val secondPage = provider.buildWidgetRemoteViews(
                context, widgetId, intArrayOf(widgetId), snapshot, prefs, formatter, pageSize = 6,
            )
            val resized = provider.buildWidgetRemoteViews(
                context, widgetId, intArrayOf(widgetId), snapshot, prefs, formatter,
                pageSize = HomeNoteWidgetProvider.resolvePageSize(options, grid = true), grid = true,
            )
            options.putInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 90)
            val short = provider.buildWidgetRemoteViews(
                context, widgetId, intArrayOf(widgetId), snapshot, prefs, formatter,
                pageSize = HomeNoteWidgetProvider.resolvePageSize(options, grid = true), grid = true,
            )
            instrumentation.runOnMainSync {
                val listRoot = list.apply(context, null)
                assertNull(listRoot.findViewById<View>(R.id.widget_slot_6))
                assertEquals("Note 6", listRoot.findViewById<TextView>(R.id.widget_slot_5_title).text.toString())
                assertTrue(listRoot.findViewById<View>(R.id.widget_slot_5).hasOnClickListeners())
                val repeat = listRoot.findViewById<ImageView>(R.id.widget_slot_5_repeat)
                assertEquals(View.VISIBLE, repeat.visibility)
                assertNotNull(repeat.drawable)
                assertNull(repeat.background)
                assertTrue(listRoot.findViewById<TextView>(R.id.widget_slot_5_meta_badges).text.contains("🎤"))

                secondPage.reapply(context, listRoot)
                assertEquals("Note 7", listRoot.findViewById<TextView>(R.id.widget_slot_0_title).text.toString())
                assertEquals("2 / 2", listRoot.findViewById<TextView>(R.id.widget_page_indicator).text.toString())
                assertEquals(View.GONE, listRoot.findViewById<View>(R.id.widget_slot_5).visibility)

                val gridRoot = resized.apply(context, null)
                assertEquals("Note 1", gridRoot.findViewById<TextView>(R.id.widget_slot_0_title).text.toString())
                assertEquals("Note 3", gridRoot.findViewById<TextView>(R.id.widget_slot_2_title).text.toString())
                assertEquals(View.VISIBLE, gridRoot.findViewById<View>(R.id.widget_grid_row_1).visibility)
                assertEquals(View.VISIBLE, gridRoot.findViewById<View>(R.id.widget_grid_row_2).visibility)
                assertEquals(View.GONE, gridRoot.findViewById<View>(R.id.widget_pagination_bar).visibility)

                val shortRoot = short.apply(context, null)
                assertEquals("Note 1", shortRoot.findViewById<TextView>(R.id.widget_initial_status).text.toString())
                assertTrue(shortRoot.findViewById<View>(R.id.widget_empty_view).hasOnClickListeners())
            }
        } finally {
            prefs.edit().clear().commit()
        }
    }

    @Test
    fun gridPageUsesAvailableRowsWithAnInvisibleCellForAnOddLastCard() {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val context = instrumentation.targetContext
        val prefs = context.getSharedPreferences("widget_full_grid_test", Context.MODE_PRIVATE)
        val widgetId = 42
        val snapshot = WidgetItemRenderer.loadSnapshot(context).copy(
            appLocale = "en",
            currentTab = "active",
            activeCount = 13,
            items = (1..13).map { index ->
                WidgetItemRenderer.WidgetNoteItem(
                    id = "$index", title = "Note $index", contactName = "",
                    textPreview = "Preview $index", alarmTimeIso = "", alarmEpochMs = 0L,
                    isEnabled = true, isRepeating = false, isPinned = false,
                    hasText = true, hasVoice = false, hasAudio = false, hasImage = false,
                    hasVideo = false, hasLink = false, hasRingtone = false,
                )
            },
        )
        val options = Bundle().apply {
            putInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 2500)
        }
        val pageSize = HomeNoteWidgetProvider.resolvePageSize(options, grid = true)
        assertEquals(25, pageSize)
        val provider = HomeNoteWidgetProvider()
        val formatter = WidgetItemRenderer.newDisplayFormatter("en")
        try {
            prefs.edit().putInt(WidgetItemRenderer.KEY_PAGE_ACTIVE, 0).commit()
            val first = provider.buildWidgetRemoteViews(
                context, widgetId, intArrayOf(widgetId), snapshot, prefs, formatter, pageSize, grid = true,
            )
            instrumentation.runOnMainSync {
                val root = first.apply(context, null)
                val lastRow = root.findViewById<LinearLayout>(R.id.widget_grid_row_6)
                assertEquals(View.VISIBLE, lastRow.visibility)
                assertEquals(View.GONE, root.findViewById<View>(R.id.widget_grid_row_7).visibility)
                val lastCard = root.findViewById<View>(R.id.widget_slot_12)
                val spacer = root.findViewById<View>(R.id.widget_slot_13)
                assertEquals("Note 13", lastCard.findViewById<TextView>(R.id.widget_slot_12_title).text.toString())
                assertTrue(lastCard.hasOnClickListeners())
                assertEquals(View.INVISIBLE, spacer.visibility)
                assertEquals(
                    (lastCard.layoutParams as LinearLayout.LayoutParams).weight,
                    (spacer.layoutParams as LinearLayout.LayoutParams).weight,
                    0f,
                )
                assertEquals(View.GONE, root.findViewById<View>(R.id.widget_pagination_bar).visibility)
            }
        } finally {
            prefs.edit().clear().commit()
        }
    }

    @Test
    fun paginationDoesNotDisplaceCardsThatFitOnOnePage() {
        val options = Bundle().apply {
            putInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 300)
        }
        assertEquals(4, HomeNoteWidgetProvider.resolvePageSize(options, grid = true, itemCount = 4))
        assertEquals(2, HomeNoteWidgetProvider.resolvePageSize(options, grid = true, itemCount = 5))
        assertEquals(2, HomeNoteWidgetProvider.resolvePageSize(options, grid = false, itemCount = 2))
        assertEquals(1, HomeNoteWidgetProvider.resolvePageSize(options, grid = false, itemCount = 3))
    }

    @Test
    fun stalePreferenceTypesStillRenderNotesAndQuickActions() {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val context = object : ContextWrapper(instrumentation.targetContext) {
            override fun getSharedPreferences(name: String, mode: Int): SharedPreferences =
                super.getSharedPreferences("widget_rendering_regression_test", mode)
        }
        val prefs = context.getSharedPreferences(WidgetItemRenderer.PREFS_NAME, Context.MODE_PRIVATE)
        try {
            prefs.edit().clear()
                .putInt("app_locale", 7)
                .putString("flutter.locale", "tr")
                .putLong("text_untitled", 4L)
                .putInt(WidgetItemRenderer.KEY_WIDGET_TAB, 1)
                .putLong(WidgetItemRenderer.KEY_PAGE_ACTIVE, 0L)
                .putString(WidgetItemRenderer.KEY_SNAPSHOT_V2,
                    """{"active":[{"id":"regression-note","title":"Regression note","alarmTime":"2099-01-01T12:00:00","isEnabled":1,"deliveryMode":"notification","hasCustomColor":0,"textColor":4279312947,"titleColor":4282668390}],"past":[]}""")
                .commit()
            val snapshot = WidgetItemRenderer.loadSnapshot(context)
            assertEquals("tr", snapshot.appLocale)
            assertEquals(1, snapshot.items.size)
            assertTrue(snapshot.items.single().isNotification)
            assertFalse(snapshot.items.single().hasCustomColor)
            val views = HomeNoteWidgetProvider().buildWidgetRemoteViews(context, 42, intArrayOf(42),
                snapshot, prefs, WidgetItemRenderer.newDisplayFormatter(snapshot.appLocale), 3)
            val parcel = Parcel.obtain()
            val launcherViews = try {
                views.writeToParcel(parcel, 0)
                parcel.setDataPosition(0)
                RemoteViews.CREATOR.createFromParcel(parcel)
            } finally {
                parcel.recycle()
            }
            instrumentation.runOnMainSync {
                val root = launcherViews.apply(context, null)
                assertEquals(View.VISIBLE, root.findViewById<View>(R.id.widget_slot_0).visibility)
                assertEquals("Regression note", root.findViewById<TextView>(R.id.widget_slot_0_title).text.toString())
                assertEquals(4282668390L.toInt(), root.findViewById<TextView>(R.id.widget_slot_0_title).currentTextColor)
                assertEquals(4279312947L.toInt(), root.findViewById<TextView>(R.id.widget_slot_0_content).currentTextColor)
                assertNotNull(root.findViewById<ImageView>(R.id.widget_slot_0_badges).drawable)
                assertNotNull(root.findViewById<ImageView>(R.id.widget_layout_toggle).drawable)
                assertEquals(View.GONE, root.findViewById<View>(R.id.widget_empty_view).visibility)
                for (id in intArrayOf(R.id.widget_action_note, R.id.widget_action_voice,
                    R.id.widget_action_image, R.id.widget_action_link, R.id.widget_tab_active,
                    R.id.widget_tab_past, R.id.widget_slot_0)) {
                    assertTrue("Missing widget click listener: $id", root.findViewById<View>(id).hasOnClickListeners())
                }

                val pastSnapshot = snapshot.copy(
                    currentTab = "past",
                    items = listOf(snapshot.items.single().copy(title = "Past note")),
                    pastCount = 1,
                )
                val pastViews = HomeNoteWidgetProvider().buildWidgetRemoteViews(
                    context, 42, intArrayOf(42), pastSnapshot, prefs,
                    WidgetItemRenderer.newDisplayFormatter(pastSnapshot.appLocale), 3,
                )
                pastViews.reapply(context, root)
                assertEquals("Past note", root.findViewById<TextView>(R.id.widget_slot_0_title).text.toString())
                assertEquals(Color.parseColor("#8C5E1A"),
                    root.findViewById<TextView>(R.id.widget_tab_past_text).currentTextColor)

                val fallback = HomeNoteWidgetProvider().buildFallbackRemoteViews(context, 42)
                    .apply(context, null)
                assertEquals("Regression note",
                    fallback.findViewById<TextView>(R.id.widget_initial_status).text.toString())
                assertEquals(4279312947L.toInt(),
                    fallback.findViewById<TextView>(R.id.widget_recovery_preview).currentTextColor)
                assertEquals(View.VISIBLE,
                    fallback.findViewById<View>(R.id.widget_recovery_controls).visibility)
                for (id in intArrayOf(R.id.widget_action_note, R.id.widget_action_voice,
                    R.id.widget_action_image, R.id.widget_action_link, R.id.widget_empty_view,
                    R.id.widget_tab_active, R.id.widget_tab_past, R.id.widget_layout_toggle)) {
                    assertTrue("Missing recovery click listener: $id", fallback.findViewById<View>(id).hasOnClickListeners())
                }
            }
        } finally {
            prefs.edit().clear().commit()
        }
    }

    @Test
    fun premiumLockKeepsTheSmallWidgetReadableAndHidesNotes() {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val context = object : ContextWrapper(instrumentation.targetContext) {
            override fun getSharedPreferences(name: String, mode: Int): SharedPreferences =
                super.getSharedPreferences("widget_premium_rendering_test", mode)
        }
        val prefs = context.getSharedPreferences(WidgetItemRenderer.PREFS_NAME, Context.MODE_PRIVATE)
        try {
            prefs.edit().clear().commit()
            assertFalse(WidgetPremiumGate.isUnlocked(context))
            prefs.edit().putString("premium_unlocked", "true").commit()
            assertFalse(WidgetPremiumGate.isUnlocked(context))
            val now = System.currentTimeMillis()
            prefs.edit().putString("premium_reward_expires_at", (now + 60_000).toString()).commit()
            assertTrue(WidgetPremiumGate.isUnlocked(context))
            prefs.edit().putString("premium_reward_expires_at", now.toString()).commit()
            assertFalse(WidgetPremiumGate.isUnlocked(context))
            prefs.edit().putBoolean("premium_unlocked", true).commit()
            assertTrue(WidgetPremiumGate.isUnlocked(context))
            prefs.edit().putBoolean("premium_unlocked", false).commit()
            assertEquals(0, WidgetRemoteViewsFactory(context).apply { onCreate() }.getCount())
            instrumentation.runOnMainSync {
                val root = WidgetPremiumGate.lockedViews(context, compact = true).apply(context, null)
                assertEquals(View.VISIBLE, root.findViewById<View>(R.id.widget_premium_compact).visibility)
                assertEquals(View.GONE, root.findViewById<View>(R.id.widget_premium_message).visibility)
                assertTrue(root.findViewById<View>(R.id.widget_premium_locked).hasOnClickListeners())
                assertNull(root.findViewById<View>(R.id.widget_slot_0))
            }
        } finally {
            prefs.edit().clear().commit()
        }
    }

    @Test
    fun widgetAllowsBothResizeAxesAndFramesFillTheHostWidth() {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val context = instrumentation.targetContext
        val info = AppWidgetManager.getInstance(context).installedProviders.single {
            it.provider.className == HomeNoteWidgetProvider::class.java.name
        }
        assertTrue(info.resizeMode and AppWidgetProviderInfo.RESIZE_HORIZONTAL != 0)
        assertTrue(info.resizeMode and AppWidgetProviderInfo.RESIZE_VERTICAL != 0)
        if (android.os.Build.VERSION.SDK_INT >= 31) {
            assertEquals(5, info.targetCellWidth)
            assertEquals(4, info.targetCellHeight)
        }
        val capacityOptions = Bundle().apply {
            putInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 360)
            putInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 660)
        }
        assertEquals(12, HomeNoteWidgetProvider.resolvePageSize(capacityOptions, grid = true))
        instrumentation.runOnMainSync {
            val density = context.resources.displayMetrics.density
            for (layout in intArrayOf(R.layout.widget_layout, R.layout.widget_layout_grid,
                R.layout.widget_initial, R.layout.locked_widget_layout)) {
                val root = RemoteViews(context.packageName, layout).apply(context, null)
                for (widthDp in intArrayOf(110, 180, 360)) {
                    val width = (widthDp * density).roundToInt()
                    val height = (110 * density).roundToInt()
                    root.measure(
                        View.MeasureSpec.makeMeasureSpec(width, View.MeasureSpec.EXACTLY),
                        View.MeasureSpec.makeMeasureSpec(height, View.MeasureSpec.EXACTLY),
                    )
                    root.layout(0, 0, width, height)
                    assertEquals(width, root.width)
                    assertEquals(height, root.height)
                    val bitmap = android.graphics.Bitmap.createBitmap(width, height,
                        android.graphics.Bitmap.Config.ARGB_8888)
                    try {
                        root.draw(android.graphics.Canvas(bitmap))
                        assertEquals(android.graphics.Rect(0, 0, width, height), root.background.bounds)
                    } finally {
                        bitmap.recycle()
                    }
                    val expectedPadding = when (layout) {
                        R.layout.widget_initial -> 8
                        R.layout.locked_widget_layout -> 3
                        else -> 10
                    }
                    assertEquals((expectedPadding * density).roundToInt(), root.paddingTop)
                    assertEquals(root.paddingTop, root.paddingBottom)
                }
            }
        }
    }

    @Test
    fun naturalNoteWidgetFitsSquareArtworkWithoutStretching() {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val context = instrumentation.targetContext
        instrumentation.runOnMainSync {
            val view = RemoteViews(context.packageName, R.layout.natural_note_widget_layout)
                .apply(context, null)
            assertTrue(view.findViewById<View>(R.id.natural_note_widget_button) is android.widget.FrameLayout)
            val icon = view.findViewById<ImageView>(R.id.natural_note_widget_icon)
            assertEquals(ImageView.ScaleType.FIT_CENTER, icon.scaleType)
            assertEquals(icon.drawable.intrinsicWidth, icon.drawable.intrinsicHeight)
            assertEquals(1f, icon.scaleX, 0f)
            assertEquals(1f, icon.scaleY, 0f)
            assertTrue(icon.adjustViewBounds)
            val density = context.resources.displayMetrics.density
            for ((widthDp, heightDp) in listOf(60 to 100, 100 to 60, 60 to 60)) {
                val width = (widthDp * density).roundToInt()
                val height = (heightDp * density).roundToInt()
                view.measure(
                    View.MeasureSpec.makeMeasureSpec(width, View.MeasureSpec.EXACTLY),
                    View.MeasureSpec.makeMeasureSpec(height, View.MeasureSpec.EXACTLY),
                )
                view.layout(0, 0, width, height)
                val bounds = android.graphics.RectF(icon.drawable.bounds)
                icon.imageMatrix.mapRect(bounds)
                assertEquals("Artwork must start at the cell top", 0f, icon.top + bounds.top, 1f)
                assertEquals("Artwork must remain horizontally centered", width / 2f,
                    icon.left + bounds.centerX(), 1f)
                assertEquals("Square artwork must retain its proportions", bounds.width(), bounds.height(), 1f)
                assertTrue("Artwork must fit inside the cell", icon.top + bounds.bottom <= height + 1f)
            }
        }
    }

    @Test
    fun singleSizeAndXiaomiHostsUseOneLayout() {
        val options = Bundle()
        assertFalse(HomeNoteWidgetProvider.useSizeMap(options, "Google", "google"))
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            options.putParcelableArrayList(AppWidgetManager.OPTION_APPWIDGET_SIZES,
                arrayListOf(android.util.SizeF(345f, 400f), android.util.SizeF(345f, 317f)))
            assertFalse(HomeNoteWidgetProvider.useSizeMap(options, "Xiaomi", "Redmi"))
            assertFalse(HomeNoteWidgetProvider.useSizeMap(options, "other", "POCO"))
            assertTrue(HomeNoteWidgetProvider.useSizeMap(options, "Google", "google"))
        }
    }

    @Test
    fun commandPendingIntentUsesBroadcastWithoutPopupActivity() {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val context = instrumentation.targetContext
        val pendingIntent = HomeNoteWidgetProvider.buildCommandPendingIntent(
            context = context,
            requestCode = 50_100,
            actionName = HomeNoteWidgetProvider.ACTION_PAGE_NEXT,
            widgetId = 7,
            widgetIds = intArrayOf(7),
            pageSize = 4,
        )
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            assertTrue("Widget controls must dispatch broadcasts directly", pendingIntent.isBroadcast)
            assertFalse("Widget controls must not launch a popup Activity", pendingIntent.isActivity)
        }
        val missingActivity = runCatching {
            context.packageManager.getActivityInfo(
                ComponentName(context.packageName, "com.notecaller.app.WidgetCommandActivity"),
                0,
            )
        }.isFailure
        assertTrue("WidgetCommandActivity must not be declared in AndroidManifest", missingActivity)
    }

    @Test
    fun legacyLayoutsFitAndObsoletePageActionsDoNotFilterTheGrid() {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val base = instrumentation.targetContext
        val prefs = base.getSharedPreferences("widget_adaptive_test", Context.MODE_PRIVATE)
        val context = object : ContextWrapper(base) {
            override fun getApplicationContext(): Context = this
            override fun getSharedPreferences(name: String, mode: Int): SharedPreferences =
                if (name == WidgetItemRenderer.PREFS_NAME) prefs else super.getSharedPreferences(name, mode)
        }
        val options400 = Bundle().apply {
            putInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 355)
            putInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 400)
        }
        assertEquals(
            linkedMapOf(1f to 2, 307f to 4, 359f to 6),
            HomeNoteWidgetProvider.responsivePageSizes(options400, grid = true, itemCount = 6),
        )
        assertEquals(
            linkedMapOf(1f to 2, 307f to 4, 389f to 6, 471f to 8),
            HomeNoteWidgetProvider.responsivePageSizes(options400, grid = true, itemCount = 25),
        )
        assertEquals(
            linkedMapOf(1f to 1, 307f to 2, 389f to 3, 471f to 4),
            HomeNoteWidgetProvider.responsivePageSizes(options400, grid = false, itemCount = 6),
        )

        val items = (1..6).map { index ->
            WidgetItemRenderer.WidgetNoteItem(
                id = "$index", title = "Note $index", contactName = "",
                textPreview = "Preview $index", alarmTimeIso = "", alarmEpochMs = 0L,
                isEnabled = true, isRepeating = false, isPinned = false,
                hasText = true, hasVoice = false, hasAudio = false, hasImage = false,
                hasVideo = false, hasLink = false, hasRingtone = false,
            )
        }
        val snapshot = WidgetItemRenderer.loadSnapshot(context).copy(
            appLocale = "tr", currentTab = "active", activeCount = 6, items = items,
        )
        val provider = HomeNoteWidgetProvider()
        val formatter = WidgetItemRenderer.newDisplayFormatter("tr")
        val density = context.resources.displayMetrics.density

        val futureBaseMs = System.currentTimeMillis() + 86_400_000L
        try {
            prefs.edit().clear()
                .putBoolean("premium_unlocked", true)
                .putString(PrivacyWidgetRedactor.KEY_MODE, PrivacyWidgetRedactor.FULL)
                .putString(
                    WidgetItemRenderer.KEY_SNAPSHOT_V2,
                    """{"active":${items.joinToString(",", "[", "]") { """{"id":"${it.id}","title":"${it.title}","alarmEpochMs":${futureBaseMs + it.id.toLong() * 60_000L}}""" }},"past":[]}""",
                )
                .putString(WidgetItemRenderer.KEY_WIDGET_TAB, "active")
                .putInt(WidgetItemRenderer.KEY_PAGE_ACTIVE, 0)
                .commit()

            instrumentation.runOnMainSync {
                fun measureAt(heightDp: Int, pageSize: Int): View {
                    val rv = provider.buildWidgetRemoteViews(
                        context = context, widgetId = 42, resolvedIds = intArrayOf(42),
                        snapshot = snapshot, widgetData = prefs, displayFormatter = formatter,
                        pageSize = pageSize, grid = true,
                    )
                    val root = rv.apply(context, null)
                    val w = (355 * density).roundToInt()
                    val h = (heightDp * density).roundToInt()
                    root.measure(
                        View.MeasureSpec.makeMeasureSpec(w, View.MeasureSpec.EXACTLY),
                        View.MeasureSpec.makeMeasureSpec(h, View.MeasureSpec.EXACTLY),
                    )
                    root.layout(0, 0, w, h)
                    return root
                }

                fun bottomRelativeTo(root: View, child: View): Int {
                    var bottom = child.bottom
                    var cur = child.parent
                    while (cur is View && cur !== root) {
                        bottom += cur.top
                        cur = cur.parent
                    }
                    return bottom
                }

                val at317 = measureAt(317, 4)
                val row1 = at317.findViewById<View>(R.id.widget_grid_row_1)
                val row2 = at317.findViewById<View>(R.id.widget_grid_row_2)
                val pager317 = at317.findViewById<View>(R.id.widget_pagination_bar)
                assertEquals(View.VISIBLE, row1.visibility)
                assertEquals(View.GONE, row2.visibility)
                assertEquals(View.VISIBLE, pager317.visibility)
                assertEquals("1 / 2", at317.findViewById<TextView>(R.id.widget_page_indicator).text.toString())
                assertTrue(
                    "Row 2 must fit above pagination bar at 317dp",
                    bottomRelativeTo(at317, row1) <= bottomRelativeTo(at317, pager317) - pager317.height,
                )
                assertTrue(
                    "Pagination bar must not clip at 317dp",
                    bottomRelativeTo(at317, pager317) <= at317.height - at317.paddingBottom,
                )

                val at240 = measureAt(240, 2)
                val row0 = at240.findViewById<View>(R.id.widget_grid_row_0)
                val hiddenRow1 = at240.findViewById<View>(R.id.widget_grid_row_1)
                val pager240 = at240.findViewById<View>(R.id.widget_pagination_bar)
                assertEquals(View.VISIBLE, row0.visibility)
                assertEquals(View.GONE, hiddenRow1.visibility)
                assertEquals(View.VISIBLE, pager240.visibility)
                assertEquals("1 / 3", at240.findViewById<TextView>(R.id.widget_page_indicator).text.toString())
                assertTrue(
                    "Pagination bar must not clip at 240dp",
                    bottomRelativeTo(at240, pager240) <= at240.height - at240.paddingBottom,
                )
            }

            // A stale page action from a pre-upgrade launcher must keep all six cards visible.
            val nextIntent = Intent(context, HomeNoteWidgetProvider::class.java).apply {
                action = HomeNoteWidgetProvider.ACTION_PAGE_NEXT
                putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, 42)
                putExtra(HomeNoteWidgetProvider.EXTRA_PAGE_SIZE, 4)
            }
            provider.handleWidgetIntent(context, nextIntent)
            assertEquals(0, WidgetItemRenderer.getCurrentPage(prefs, "active"))
            assertEquals(6, WidgetItemRenderer.loadSnapshot(context, combined = true).items.size)
        } finally {
            prefs.edit().clear().commit()
        }
    }
}
