package com.gdelataillade.alarm.alarm

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log
import com.gdelataillade.alarm.api.AlarmApiImpl

class BootReceiver : BroadcastReceiver() {
    companion object {
        private const val TAG = "BootReceiver"
    }

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == Intent.ACTION_BOOT_COMPLETED) {
            Log.d(TAG, "Device rebooted, rescheduling alarms")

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
