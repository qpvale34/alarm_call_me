package com.notecaller.app

import android.appwidget.AppWidgetManager
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.drawable.NinePatchDrawable
import android.os.Build
import android.os.ParcelFileDescriptor
import android.view.LayoutInflater
import android.view.View
import android.view.ViewGroup
import android.widget.ImageView
import android.widget.ProgressBar
import android.widget.RemoteViews
import android.widget.TextView
import androidx.test.platform.app.InstrumentationRegistry
import java.util.Locale
import kotlin.math.roundToInt
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class WidgetPreviewLayoutTest {
    @Test
    fun deliveryIconsAreFlatAndMatchThePinAcrossLayouts() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val layouts = listOf(
            R.layout.widget_layout to R.id.widget_slot_0_badges,
            R.layout.widget_layout_grid to R.id.widget_slot_0_badges,
            R.layout.widget_layout_small to R.id.widget_slot_0_badges,
            R.layout.widget_layout_grid_small to R.id.widget_slot_0_badges,
            R.layout.widget_list_item to R.id.widget_icon_delivery,
        )
        for ((layout, badgeId) in layouts) {
            val root = RemoteViews(context.packageName, layout).apply(context, null)
            val badge = root.findViewById<ImageView>(badgeId)
            assertNull(badge.background)
            assertNull(badge.imageTintList)
            if (layout != R.layout.widget_list_item) {
                assertTrue(root.findViewById<View>(R.id.widget_slot_0).background is NinePatchDrawable)
            }
        }
        val pink = context.getColor(R.color.widget_indicator_pin)
        for (icon in listOf(R.drawable.widget_indicator_pin, R.drawable.widget_ic_call,
            R.drawable.widget_ic_notification)) {
            val bitmap = Bitmap.createBitmap(48, 48, Bitmap.Config.ARGB_8888)
            val drawable = requireNotNull(context.getDrawable(icon))
            drawable.setBounds(0, 0, 48, 48)
            drawable.draw(Canvas(bitmap))
            val pixels = IntArray(48 * 48)
            bitmap.getPixels(pixels, 0, 48, 0, 0, 48, 48)
            bitmap.recycle()
            assertTrue("Icon $icon must use the pin color", pixels.contains(pink))
        }
    }

    // Opt-in CI rendering uses the actual XML with sample strings only.
    @Test
    fun renderPickerImages() {
        if (InstrumentationRegistry.getArguments().getString("renderPreviews") != "true") return
        check(Build.VERSION.SDK_INT >= 31)
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val context = instrumentation.targetContext
        for (language in listOf("en", "tr")) {
            val config = Configuration(context.resources.configuration).apply {
                setLocale(Locale.forLanguageTag(language))
                fontScale = 1f
                densityDpi = 480
            }
            val bitmap = Bitmap.createBitmap(1050, 840, Bitmap.Config.ARGB_8888)
            // Nine-patch corners scale with the target canvas density.
            bitmap.density = config.densityDpi
            instrumentation.runOnMainSync {
                val localized = context.createConfigurationContext(config)
                val root = LayoutInflater.from(localized).inflate(R.layout.widget_preview, null)
                root.measure(
                    View.MeasureSpec.makeMeasureSpec(bitmap.width, View.MeasureSpec.EXACTLY),
                    View.MeasureSpec.makeMeasureSpec(bitmap.height, View.MeasureSpec.EXACTLY),
                )
                root.layout(0, 0, bitmap.width, bitmap.height)
                root.draw(Canvas(bitmap))
            }
            val pipes = instrumentation.uiAutomation.executeShellCommandRw(
                "dd of=/data/local/tmp/widget_$language.png",
            )
            ParcelFileDescriptor.AutoCloseInputStream(pipes[0]).use { input ->
                ParcelFileDescriptor.AutoCloseOutputStream(pipes[1]).use { output ->
                    check(bitmap.compress(Bitmap.CompressFormat.PNG, 100, output))
                }
                input.readBytes()
            }
            bitmap.recycle()
        }
    }

    @Test
    fun previewLayoutInflatesWithoutSpinnerOrPrivateData() {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val context = instrumentation.targetContext
        val providerInfo = AppWidgetManager.getInstance(context).installedProviders.single {
            it.provider.className == HomeNoteWidgetProvider::class.java.name
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            assertEquals(R.layout.widget_preview, providerInfo.previewLayout)
        }
        assertEquals(R.drawable.widget_preview_image, providerInfo.previewImage)
        val preview = context.getDrawable(providerInfo.previewImage)!!
        assertTrue(preview.intrinsicWidth > 0 && preview.intrinsicHeight > 0)

        instrumentation.runOnMainSync {
            val root = RemoteViews(context.packageName, R.layout.widget_preview).apply(context, null)
            val density = context.resources.displayMetrics.density
            val width = View.MeasureSpec.makeMeasureSpec((320 * density).roundToInt(), View.MeasureSpec.EXACTLY)
            val height = View.MeasureSpec.makeMeasureSpec((280 * density).roundToInt(), View.MeasureSpec.EXACTLY)
            root.measure(width, height)
            root.layout(0, 0, root.measuredWidth, root.measuredHeight)

            assertNotNull(root.background)
            assertFalse("Preview layout must not contain a spinner", containsProgressBar(root))

            assertEquals(View.VISIBLE, root.findViewById<View>(R.id.widget_preview_card_1).visibility)
            assertEquals(View.VISIBLE, root.findViewById<View>(R.id.widget_preview_card_2).visibility)

            val title1 = root.findViewById<TextView>(R.id.widget_preview_item_1_title).text.toString()
            val content1 = root.findViewById<TextView>(R.id.widget_preview_item_1_content).text.toString()
            val title2 = root.findViewById<TextView>(R.id.widget_preview_item_2_title).text.toString()
            val content2 = root.findViewById<TextView>(R.id.widget_preview_item_2_content).text.toString()

            assertEquals(context.getString(R.string.widget_preview_item_1_title), title1)
            assertEquals(context.getString(R.string.widget_preview_item_1_content), content1)
            assertEquals(context.getString(R.string.widget_preview_item_2_title), title2)
            assertEquals(context.getString(R.string.widget_preview_item_2_content), content2)
            assertTrue(title1.isNotBlank() && content1.isNotBlank())
            assertTrue(title2.isNotBlank() && content2.isNotBlank())
        }
    }

    private fun containsProgressBar(view: View): Boolean {
        if (view is ProgressBar) return true
        if (view is ViewGroup) {
            for (i in 0 until view.childCount) {
                if (containsProgressBar(view.getChildAt(i))) return true
            }
        }
        return false
    }
}
