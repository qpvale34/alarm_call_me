package com.gdelataillade.alarm.alarm

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import com.gdelataillade.alarm.api.AlarmApiImpl
import com.gdelataillade.alarm.models.AlarmSettings
import com.gdelataillade.alarm.services.AlarmStorage
import com.gdelataillade.alarm.services.ReminderNotification
import kotlinx.serialization.json.Json

import io.flutter.Log

class AlarmReceiver : BroadcastReceiver() {
    companion object {
        const val ACTION_ALARM_STOP = "com.gdelataillade.alarm.ACTION_STOP"
        const val ACTION_ALARM_SILENCE = "com.gdelataillade.alarm.ACTION_SILENCE"
        const val EXTRA_ALARM_ACTION = "EXTRA_ALARM_ACTION"
    }

    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action

        if (action == ACTION_ALARM_SILENCE) {
            AlarmService.instance?.silenceRingingAlarm(intent.getIntExtra("id", 0))
            return
        }

        /// Stop alarm from notification stop button.
        if (action == ACTION_ALARM_STOP) {
            val id = intent.getIntExtra("id", 0) 
            Log.d("AlarmReceiver", "Received stop alarm command from notification")
            AlarmService.instance?.handleStopAlarmCommand(id)
            return
        }

        val owner = intent.getStringExtra("androidNoteId")
        if (!owner.isNullOrBlank()) {
            val pending = goAsync()
            AlarmApiImpl(context.applicationContext).advanceWindow(owner, intent.getIntExtra("id", 0)) { result ->
                result.onFailure { Log.e("AlarmReceiver", "Could not advance reminder schedule", it) }
                pending?.finish()
            }
        }

        if (intent.getBooleanExtra("notificationOnly", false)) {
            val settings = intent.getStringExtra("alarmSettings") ?: return
            val alarm = Json.decodeFromString<AlarmSettings>(settings)
            try {
                ReminderNotification.show(context, alarm)
            } catch (e: SecurityException) {
                Log.w("AlarmReceiver", "Reminder notification permission denied", e)
            } finally {
                AlarmStorage(context).unsaveAlarm(alarm.id)
                AlarmPlugin.alarmTriggerApi?.alarmStopped(alarm.id.toLong()) {}
            }
            return
        }

        // Start Alarm Service
        val serviceIntent = Intent(context, AlarmService::class.java)
        serviceIntent.putExtras(intent)

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            // Keep each delivery distinct. A shared request code lets two
            // alarms scheduled close together replace each other's extras,
            // which can suppress the notification/full-screen intent for the
            // alarm that actually fired.
            val alarmId = intent.getIntExtra("id", 0)
            val pendingIntent = PendingIntent.getForegroundService(
                context,
                alarmId,
                serviceIntent,
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
            )
            pendingIntent.send()
        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            context.startForegroundService(serviceIntent)
        } else {
            context.startService(serviceIntent)
        }
    }
}
