package com.notecaller.app

import android.view.View
import android.widget.LinearLayout
import android.widget.RemoteViews
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.*
import org.junit.Test

class WideWidgetLayoutTest {
    @Test
    fun gridKeepsCardsAndQuickActions() {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val context = instrumentation.targetContext
        instrumentation.runOnMainSync {
            val root = RemoteViews(context.packageName, R.layout.widget_layout_grid).apply(context, null)
            val first = root.findViewById<View>(R.id.widget_slot_0)
            val second = root.findViewById<View>(R.id.widget_slot_1)
            assertSame(first.parent, second.parent)
            assertEquals(LinearLayout.HORIZONTAL, (first.parent as LinearLayout).orientation)
            for (id in intArrayOf(R.id.widget_action_note, R.id.widget_action_voice,
                R.id.widget_action_image, R.id.widget_action_link, R.id.widget_tab_active,
                R.id.widget_tab_past, R.id.widget_slot_4_content)) {
                assertNotNull(root.findViewById<View>(id))
            }
        }
    }
}
