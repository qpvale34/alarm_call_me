package com.gdelataillade.alarm.api

import com.gdelataillade.alarm.generated.AlarmApi
import com.gdelataillade.alarm.generated.AlarmSettingsWire
import com.gdelataillade.alarm.generated.AlarmTriggerApi
import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.Looper
import com.gdelataillade.alarm.alarm.AlarmPlugin
import com.gdelataillade.alarm.alarm.AlarmReceiver
import com.gdelataillade.alarm.alarm.AlarmService
import com.gdelataillade.alarm.models.AlarmSettings
import com.gdelataillade.alarm.services.AlarmStorage
import com.gdelataillade.alarm.services.alarmLaunchIntent
import com.gdelataillade.alarm.services.NotificationOnKillService
import io.flutter.Log
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json

class AlarmApiImpl(
    private val context: Context,
    private val triggerApi: AlarmTriggerApi? = null,
) : AlarmApi {
    companion object {
        private const val TAG = "AlarmApiImpl"
        // The activity and headless Flutter engines share the same native alarms.
        private val operations = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
        private val operationLock = Mutex()
        private val alarmIds = mutableSetOf<Int>()
        private val immediateAlarms = mutableMapOf<Int, Runnable>()
        private val mainHandler = Handler(Looper.getMainLooper())
    }

    private val alarmStorage = AlarmStorage(context)
    private var notificationOnKillTitle: String = "Your alarms may not ring"
    private var notificationOnKillBody: String =
        "You killed the app. Please reopen so your alarms can be rescheduled."

    override fun setAlarm(alarmSettings: AlarmSettingsWire, callback: (Result<Unit>) -> Unit) {
        runOperation(callback) { setAlarm(AlarmSettings.fromWire(alarmSettings)) }
    }

    override fun stopAlarm(alarmId: Long, callback: (Result<Unit>) -> Unit) {
        runOperation(callback) { stopAlarm(alarmId.toInt()) }
    }

    private suspend fun stopAlarm(id: Int) {
        immediateAlarms.remove(id)?.let { mainHandler.removeCallbacks(it) }
        val ringingService = AlarmService.instance
            ?.takeIf { AlarmService.ringingAlarmIds.contains(id) }
        ringingService?.stopAlarmForApi(id)

        // Intent to cancel the future alarm if it's set
        val alarmIntent = Intent(context, AlarmReceiver::class.java)
        val pendingIntent = PendingIntent.getBroadcast(
            context,
            id,
            alarmIntent,
            PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE
        )

        // Cancel the future alarm using AlarmManager
        if (pendingIntent != null) {
            val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            alarmManager.cancel(pendingIntent)
        }

        alarmIds.remove(id)
        updateWarningNotificationState(alarmStorage.removeScheduledAlarm(id))

        val callbackApi = if (ringingService == null) triggerApi else AlarmPlugin.alarmTriggerApi
        callbackApi?.alarmStopped(id.toLong()) {
            if (it.isSuccess) {
                Log.d(
                    TAG,
                    "Alarm stopped notification for $id was processed successfully by Flutter."
                )
            } else {
                Log.d(TAG, "Alarm stopped notification for $id encountered error in Flutter.")
            }
        }
    }

    override fun stopAll(callback: (Result<Unit>) -> Unit) {
        runOperation(callback) {
            val storedIds = alarmStorage.getSavedAlarms().map { it.id }
            for (id in storedIds + (alarmIds - storedIds.toSet())) stopAlarm(id)
        }
    }

    private fun runOperation(callback: (Result<Unit>) -> Unit, block: suspend () -> Unit) {
        operations.launch {
            operationLock.withLock { callback(runCatching { block() }) }
        }
    }

    override fun isRinging(alarmId: Long?): Boolean {
        val ringingAlarmIds = AlarmService.ringingAlarmIds
        if (alarmId == null) {
            return ringingAlarmIds.isNotEmpty()
        }
        return ringingAlarmIds.contains(alarmId.toInt())
    }

    override fun setWarningNotificationOnKill(title: String, body: String) {
        notificationOnKillTitle = title
        notificationOnKillBody = body
        turnOffWarningNotificationOnKill(context)
        updateWarningNotificationState(alarmStorage.hasWarningNotificationOnKill())
    }

    override fun disableWarningNotificationOnKill() {
        turnOffWarningNotificationOnKill(context)
    }

    internal fun restoreAlarms(callback: (Result<Unit>) -> Unit) {
        runOperation(callback) {
            val alarms = alarmStorage.getSavedAlarms()
            val warningRequired = alarms.any { it.requiresKillWarning }
            Log.i(TAG, "Rescheduling ${alarms.size} alarms")
            for (alarm in alarms) {
                try {
                    if (alarm.id in AlarmService.ringingAlarmIds) continue
                    if (alarm.dateTime.time < System.currentTimeMillis() - 120_000L) {
                        alarmStorage.removeScheduledAlarm(alarm.id)
                        continue
                    }
                    setAlarm(alarm, restoredWarning = warningRequired)
                } catch (e: Exception) {
                    Log.e(TAG, "Unable to restore alarm ${alarm.id}", e)
                }
            }
        }
    }

    private suspend fun setAlarm(alarm: AlarmSettings, restoredWarning: Boolean? = null) {
        val encoded = Json.encodeToString(alarm)
        // A matching PendingIntent replaces the schedule atomically. Never
        // stop a foreground call just because Flutter refreshed its cache.
        if (alarm.id in AlarmService.ringingAlarmIds) return
        immediateAlarms.remove(alarm.id)?.let { mainHandler.removeCallbacks(it) }

        val alarmIntent = createAlarmIntent(alarm, encoded)
        val warningRequired = restoredWarning ?: alarmStorage.saveScheduledAlarm(alarm, encoded)
        val delayInSeconds = (alarm.dateTime.time - System.currentTimeMillis()) / 1000

        if (restoredWarning == null && delayInSeconds <= 5 && alarm.notificationSettings.androidNoteId == null &&
            !alarm.notificationSettings.androidNotificationOnly) {
            handleImmediateAlarm(alarm.id, alarmIntent, delayInSeconds.toInt())
        } else {
            handleDelayedAlarm(
                alarmIntent,
                alarm.dateTime.time,
                alarm.id,
                warningRequired,
                !alarm.notificationSettings.androidNotificationOnly &&
                    !alarm.notificationSettings.androidNoteId.isNullOrBlank(),
            )
        }
        alarmIds.add(alarm.id)
    }

    private fun createAlarmIntent(alarm: AlarmSettings, encoded: String): Intent {
        val alarmIntent = Intent(context, AlarmReceiver::class.java)
        alarmIntent.putExtra("id", alarm.id)
        alarmIntent.putExtra("notificationOnly", alarm.notificationSettings.androidNotificationOnly)
        alarmIntent.putExtra("alarmSettings", encoded)
        return alarmIntent
    }

    private fun handleImmediateAlarm(id: Int, intent: Intent, delayInSeconds: Int) {
        val delivery = Runnable {
            immediateAlarms.remove(id)
            context.sendBroadcast(intent)
        }
        immediateAlarms[id] = delivery
        mainHandler.postDelayed(delivery, delayInSeconds * 1000L)
    }

    private fun handleDelayedAlarm(
        intent: Intent,
        triggerTime: Long,
        id: Int,
        warningRequired: Boolean,
        isCall: Boolean,
    ) {
        try {
            val pendingIntent = PendingIntent.getBroadcast(
                context,
                id,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )

            val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
                ?: throw IllegalStateException("AlarmManager not available")

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && !alarmManager.canScheduleExactAlarms()) {
                Log.w(TAG, "Exact alarm permission missing; scheduling inexact fallback for alarm $id")
                alarmManager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerTime, pendingIntent)
            } else if (isCall && Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
                // User-visible wakeups must not share the idle quota of ordinary reminders.
                val show = context.alarmLaunchIntent()?.let {
                    PendingIntent.getActivity(context, 0, it, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
                }
                alarmManager.setAlarmClock(AlarmManager.AlarmClockInfo(triggerTime, show), pendingIntent)
            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                alarmManager.setExactAndAllowWhileIdle(
                    AlarmManager.RTC_WAKEUP,
                    triggerTime,
                    pendingIntent
                )
            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.KITKAT) {
                alarmManager.setExact(AlarmManager.RTC_WAKEUP, triggerTime, pendingIntent)
            } else {
                alarmManager.set(AlarmManager.RTC_WAKEUP, triggerTime, pendingIntent)
            }

        } catch (e: Exception) {
            Log.e(TAG, "Could not register alarm $id", e)
            throw e
        }
        runCatching { updateWarningNotificationState(warningRequired) }
            .onFailure { Log.w(TAG, "Could not update optional warning", it) }
    }

    private fun updateWarningNotificationState(warningRequired: Boolean) {
        if (warningRequired) {
            turnOnWarningNotificationOnKill(context)
        } else {
            turnOffWarningNotificationOnKill(context)
        }
    }

    private fun turnOnWarningNotificationOnKill(context: Context) {
        if (NotificationOnKillService.isRunning) {
            Log.d(TAG, "Warning notification is already turned on.")
            return
        }

        val serviceIntent = Intent(context, NotificationOnKillService::class.java)
        serviceIntent.putExtra("title", notificationOnKillTitle)
        serviceIntent.putExtra("body", notificationOnKillBody)

        context.startService(serviceIntent)
        Log.d(TAG, "Warning notification turned on.")
    }

    private fun turnOffWarningNotificationOnKill(context: Context) {
        if (!NotificationOnKillService.isRunning) {
            Log.d(TAG, "Warning notification is already turned off.")
            return
        }

        val serviceIntent = Intent(context, NotificationOnKillService::class.java)
        context.stopService(serviceIntent)
        Log.d(TAG, "Warning notification turned off.")
    }
}
