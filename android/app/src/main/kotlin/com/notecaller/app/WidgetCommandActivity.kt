package com.notecaller.app

import android.app.Activity
import android.os.Bundle

/** A user tap gets the same foreground publication path as widget placement.
 * No window, Flutter engine, task reuse or command replay on recreation.
 */
class WidgetCommandActivity : Activity() {
    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        try {
            if (state == null) {
                HomeNoteWidgetProvider().handleWidgetIntent(applicationContext, intent)
            }
        } finally {
            finish()
        }
    }
}
