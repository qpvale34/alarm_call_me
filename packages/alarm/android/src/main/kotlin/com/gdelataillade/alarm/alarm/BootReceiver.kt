package com.gdelataillade.alarm.alarm

import android.content.BroadcastReceiver
import android.app.AlarmManager
import android.content.Context
import android.content.Intent
import android.util.Log
import com.gdelataillade.alarm.api.AlarmApiImpl

class BootReceiver : BroadcastReceiver() {
    companion object {
        private const val TAG = "BootReceiver"
    }

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == Intent.ACTION_BOOT_COMPLETED ||
            intent.action == Intent.ACTION_MY_PACKAGE_REPLACED ||
            intent.action == AlarmManager.ACTION_SCHEDULE_EXACT_ALARM_PERMISSION_STATE_CHANGED) {
            Log.d(TAG, "Restoring alarms after ${intent.action}")

            val pending = goAsync()
            AlarmApiImpl(context.applicationContext).restoreAlarms { result ->
                try {
                    result.exceptionOrNull()?.let { Log.e(TAG, "Unable to restore alarms", it) }
                } finally {
                    pending.finish()
                }
            }
        }
    }
}
