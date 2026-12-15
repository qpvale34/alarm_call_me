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
import kotlinx.coroutines.withContext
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
        // DataStore retains the full schedule. AlarmManager only needs the next
        // few occurrences per note, including any earlier snooze.
        private const val WINDOW_SIZE = 3
        private var legacyTrimmed = false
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

    private fun cancelRegistration(id: Int) {
        val pending = PendingIntent.getBroadcast(
            context, id, Intent(context, AlarmReceiver::class.java),
            PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE
        )
        if (pending != null) {
            (context.getSystemService(Context.ALARM_SERVICE) as AlarmManager).cancel(pending)
            pending.cancel()
        }
        alarmIds.remove(id)
    }

    private suspend fun stopAlarm(id: Int, refill: Boolean = true) {
        immediateAlarms.remove(id)?.let { mainHandler.removeCallbacks(it) }
        val ringingService = AlarmService.instance
            ?.takeIf { AlarmService.ringingAlarmIds.contains(id) }
        ringingService?.stopAlarmForApi(id)

        val saved = if (refill) alarmStorage.getSavedAlarms() else emptyList()
        val owner = saved.firstOrNull { it.id == id }?.notificationSettings?.androidNoteId
        cancelRegistration(id)
        val warningRequired = alarmStorage.removeScheduledAlarm(id)
        updateWarningNotificationState(warningRequired)
        if (!owner.isNullOrBlank()) {
            reconcileWindow(saved, owner, warningRequired, excludeId = id)
        }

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
            for (id in storedIds + (alarmIds - storedIds.toSet())) stopAlarm(id, refill = false)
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

    private fun futureForNote(
        alarms: List<AlarmSettings>, noteId: String, now: Long, excludeId: Int? = null,
    ) = alarms.filter {
        it.notificationSettings.androidNoteId == noteId && it.dateTime.time > now &&
            it.id != excludeId && it.id !in AlarmService.ringingAlarmIds
    }.sortedWith(compareBy<AlarmSettings> { it.dateTime.time }.thenBy { it.id })

    // Upgrade older installations that booked the full 30-day horizon. Free
    // excess slots before attempting a new registration, even for a new note.
    private suspend fun trimLegacyRegistrations(saved: List<AlarmSettings>) {
        if (legacyTrimmed) return
        val now = System.currentTimeMillis()
        val overflow = saved.groupBy { it.notificationSettings.androidNoteId }
            .flatMap { (owner, alarms) ->
                if (owner.isNullOrBlank()) emptyList()
                else futureForNote(alarms, owner, now).drop(WINDOW_SIZE)
            }
        withContext(Dispatchers.IO) {
            for (alarm in overflow) cancelRegistration(alarm.id)
        }
        legacyTrimmed = true
    }

    private fun reconcileWindow(
        saved: List<AlarmSettings>, owner: String, warningRequired: Boolean,
        forceId: Int? = null, excludeId: Int? = null,
        now: Long = System.currentTimeMillis(),
    ) {
        val future = futureForNote(saved, owner, now, excludeId)
        for (later in future.drop(WINDOW_SIZE)) {
            if (later.id in alarmIds) cancelRegistration(later.id)
        }
        for (alarm in future.take(WINDOW_SIZE)) {
            if (alarm.id == forceId || alarm.id !in alarmIds) {
                register(alarm, warningRequired)
            }
        }
    }

    // Called by the receiver even when Flutter is not running. Never delete
    // persisted future occurrences or issue a synthetic alarmStopped callback.
    internal fun advanceWindow(noteId: String, firedId: Int, callback: (Result<Unit>) -> Unit) {
        runOperation(callback) {
            val saved = alarmStorage.getSavedAlarms()
            alarmIds.remove(firedId)
            reconcileWindow(saved, noteId, saved.any { it.requiresKillWarning }, excludeId = firedId)
        }
    }

    internal fun restoreAlarms(callback: (Result<Unit>) -> Unit) {
        runOperation(callback) {
            val alarms = alarmStorage.getSavedAlarms()
            trimLegacyRegistrations(alarms)
            val warningRequired = alarms.any { it.requiresKillWarning }
            val now = System.currentTimeMillis()
            val counts = mutableMapOf<String, Int>()
            alarmIds.clear()
            for (alarm in alarms.sortedBy { it.dateTime.time }) {
                try {
                    if (alarm.id in AlarmService.ringingAlarmIds) continue
                    if (alarm.dateTime.time < now - 120_000L) {
                        alarmStorage.removeScheduledAlarm(alarm.id)
                        continue
                    }
                    val owner = alarm.notificationSettings.androidNoteId
                    if (!owner.isNullOrBlank() && alarm.dateTime.time > now) {
                        if (counts.getOrDefault(owner, 0) >= WINDOW_SIZE) continue
                        counts[owner] = counts.getOrDefault(owner, 0) + 1
                    }
                    register(alarm, warningRequired)
                } catch (e: Exception) {
                    Log.e(TAG, "Unable to restore alarm ${alarm.id}", e)
                }
            }
        }
    }

    private suspend fun setAlarm(alarm: AlarmSettings) {
        if (alarm.id in AlarmService.ringingAlarmIds) return
        val saved = alarmStorage.saveScheduledAlarm(alarm, Json.encodeToString(alarm))
        trimLegacyRegistrations(saved)
        val warningRequired = saved.any { it.requiresKillWarning }
        val owner = alarm.notificationSettings.androidNoteId
        val now = System.currentTimeMillis()
        if (!owner.isNullOrBlank() && alarm.dateTime.time > now) {
            reconcileWindow(saved, owner, warningRequired, forceId = alarm.id, now = now)
        } else {
            register(alarm, warningRequired, allowImmediate = true)
        }
    }

    private fun register(alarm: AlarmSettings, warningRequired: Boolean, allowImmediate: Boolean = false) {
        if (alarm.id in AlarmService.ringingAlarmIds) return
        immediateAlarms.remove(alarm.id)?.let { mainHandler.removeCallbacks(it) }
        val alarmIntent = createAlarmIntent(alarm, Json.encodeToString(alarm))
        val delayInSeconds = (alarm.dateTime.time - System.currentTimeMillis()) / 1000

        if (allowImmediate && delayInSeconds <= 5 && alarm.notificationSettings.androidNoteId == null &&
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
        alarmIntent.putExtra("androidNoteId", alarm.notificationSettings.androidNoteId)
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
