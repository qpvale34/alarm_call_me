package com.gdelataillade.alarm.alarm

import com.gdelataillade.alarm.services.AudioService
import com.gdelataillade.alarm.services.RingingVolumeMonitor
import com.gdelataillade.alarm.services.AlarmStorage
import com.gdelataillade.alarm.services.VibrationService
import com.gdelataillade.alarm.services.VolumeService

import android.app.Service
import android.app.PendingIntent
import android.app.ForegroundServiceStartNotAllowedException
import android.app.Notification
import android.content.Intent
import android.content.Context
import android.content.pm.ServiceInfo
import android.os.IBinder
import android.os.PowerManager
import android.os.Build
import com.gdelataillade.alarm.models.AlarmSettings
import com.gdelataillade.alarm.services.AlarmRingingLiveData
import com.gdelataillade.alarm.services.NotificationHandler
import com.gdelataillade.alarm.services.alarmLaunchIntent
import com.gdelataillade.alarm.services.NotificationOnKillService
import io.flutter.Log
import kotlinx.serialization.json.Json

class AlarmService : Service() {
    companion object {
        private const val TAG = "AlarmService"

        var instance: AlarmService? = null

        @JvmStatic
        var ringingAlarmIds: List<Int> = listOf()
    }

    private var alarmId: Int = 0
    private var audioService: AudioService? = null
    private var vibrationService: VibrationService? = null
    private var volumeService: VolumeService? = null
    private var alarmStorage: AlarmStorage? = null
    private var shouldStopAlarmOnTermination: Boolean = true
    private var showSystemVolumeUi = false
    private var audioFocusRequested = false
    private val vibratingAlarmIds = mutableSetOf<Int>()
    private lateinit var volumeMonitor: RingingVolumeMonitor

    override fun onCreate() {
        super.onCreate()

        instance = this
        volumeMonitor = RingingVolumeMonitor(this) { silenceRingingAlarm(it) }
        audioService = AudioService(this)
        vibrationService = VibrationService(this)
        volumeService = VolumeService(this)
        alarmStorage = AlarmStorage(this)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent == null) {
            stopSelf()
            return START_NOT_STICKY
        }

        val id = intent.getIntExtra("id", 0)
        val action = intent.getStringExtra(AlarmReceiver.EXTRA_ALARM_ACTION)

        if (action == "STOP_ALARM" && id != 0) {
            unsaveAlarm(id)
            return START_NOT_STICKY
        }

        // Build the notification
        val notificationHandler = NotificationHandler(this)
        val appIntent = applicationContext.alarmLaunchIntent()
        val pendingIntent = PendingIntent.getActivity(
            this,
            id,
            appIntent,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )

        val alarmSettingsJson = intent.getStringExtra("alarmSettings")
        if (alarmSettingsJson == null) {
            Log.e(TAG, "Intent is missing AlarmSettings.")
            stopSelf()
            return START_NOT_STICKY
        }

        val alarmSettings: AlarmSettings
        try {
            alarmSettings = Json.decodeFromString<AlarmSettings>(alarmSettingsJson)
        } catch (e: Exception) {
            Log.e(TAG, "Cannot parse AlarmSettings from Intent.")
            stopSelf()
            return START_NOT_STICKY
        }

        if (id in ringingAlarmIds) return START_STICKY

        val effectiveNoteId =
            alarmSettings.notificationSettings.androidNoteId?.takeIf { it.isNotBlank() }
        val isCallAlarm =
            effectiveNoteId != null &&
                !alarmSettings.notificationSettings.androidNotificationOnly
        if (!isCallAlarm && !alarmSettings.allowAlarmOverlap && ringingAlarmIds.isNotEmpty()) {
            unsaveAlarm(id)
            return START_NOT_STICKY
        }
        val effectivePendingIntent = if (isCallAlarm) {
            notificationHandler.buildCallOpenPendingIntent(effectiveNoteId!!, id)
        } else {
            pendingIntent
        }
        val effectiveNotificationSettings = if (isCallAlarm &&
            !alarmSettings.notificationSettings.androidUseCallStyle
        ) {
            alarmSettings.notificationSettings.copy(androidUseCallStyle = true)
        } else {
            alarmSettings.notificationSettings
        }
        val notification = notificationHandler.buildNotification(
            effectiveNotificationSettings,
            alarmSettings.androidFullScreenIntent,
            effectivePendingIntent,
            id
        )

        // Start the service in the foreground
        val previousAlarmId = alarmId
        val previousRingingAlarmIds = ringingAlarmIds
        // Ringing is independent of playback, including silent and vibration-only calls.
        alarmId = id
        ringingAlarmIds = (ringingAlarmIds + id).distinct()

        if (alarmSettings.androidFullScreenIntent) {
            AlarmRingingLiveData.instance.update(true)
        }
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                try {
                    startAlarmService(id, notification)
                } catch (e: ForegroundServiceStartNotAllowedException) {
                    Log.e(TAG, "Foreground service start not allowed", e)
                    alarmId = previousAlarmId
                    ringingAlarmIds = previousRingingAlarmIds
                    if (ringingAlarmIds.isEmpty()) {
                        AlarmRingingLiveData.instance.update(false)
                    }
                    stopSelf()
                    return START_NOT_STICKY
                }
            } else {
                startAlarmService(id, notification)
            }
        } catch (e: Exception) {
            Log.e(TAG, "Exception while starting foreground service: ${e.message}", e)
            alarmId = previousAlarmId
            ringingAlarmIds = previousRingingAlarmIds
            if (ringingAlarmIds.isEmpty()) {
                AlarmRingingLiveData.instance.update(false)
            }
            stopSelf()
            return START_NOT_STICKY
        }

        // An unanswered or silenced call still has an actionable notification.
        // Retire it only after the next call has successfully entered foreground.
        if (isCallAlarm && !alarmSettings.allowAlarmOverlap) {
            previousRingingAlarmIds.forEach { previous ->
                unsaveAlarm(previous)
                getSystemService(android.app.NotificationManager::class.java).cancel(previous)
            }
        }

        // Notify the plugin about the alarm ringing
        AlarmPlugin.alarmTriggerApi?.alarmRang(id.toLong()) {
            if (it.isSuccess) {
                Log.d(TAG, "Alarm rang notification for $id was processed successfully by Flutter.")
            } else {
                Log.d(TAG, "Alarm rang notification for $id encountered error in Flutter.")
            }
        }

        // Read preferences when the alarm fires so scheduled alarms use the latest sound settings.
        val preferences = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE).all
        val ringtoneVolume = (preferences["flutter.pref_sound_ringtone_volume"] as? String)
            ?.toDoubleOrNull()
            ?.takeIf { it in 0.0..1.0 }
        val silent = preferences["flutter.pref_sound_silent_mode"] == true
        val vibrate = alarmSettings.vibrate && preferences["flutter.pref_sound_vibration_enabled"] != false
        val volumeSettings = alarmSettings.volumeSettings
        val volume = ringtoneVolume ?: volumeSettings.volume

        if (vibrate) {
            vibratingAlarmIds.add(id)
            vibrationService?.startVibrating(longArrayOf(0, 500, 500), 1)
        } else {
            stopVibration(id)
        }

        if (silent || volume == 0.0) {
            audioService?.stopAudio(id)
        } else {
            if (volume == null) {
                volumeService?.restorePreviousVolume(showSystemVolumeUi)
            } else {
                showSystemVolumeUi = ringtoneVolume == null && volumeSettings.showSystemUI
                volumeService?.setVolume(
                    volume,
                    volumeEnforced = ringtoneVolume == null && volumeSettings.volumeEnforced,
                    showSystemUI = showSystemVolumeUi,
                )
            }
            if (!audioFocusRequested) {
                volumeService?.requestAudioFocus()
                audioFocusRequested = true
            }
            audioService?.playAudio(
                id,
                alarmSettings.assetAudioPath,
                alarmSettings.loopAudio,
                volumeSettings.fadeDuration,
                volumeSettings.fadeSteps
            ) {
                volumeMonitor.remove(id)
                stopVibration(id)
                releaseIdleAudio()
            }
        }
        releaseIdleAudio()

        // Restored calls may predate androidNoteId. Track the occurrence even
        // when MediaPlayer has not yet reported isPlaying on the first frame.
        if (!alarmSettings.notificationSettings.androidNotificationOnly &&
            (vibrate || (!silent && volume != 0.0))) {
            volumeMonitor.start(id, preferences,
                if (!silent && volume != null && volume > 0.0) volumeService?.targetVolume else null)
        }

        // Reminder calls remain actionable after the user removes the app task.
        shouldStopAlarmOnTermination =
            alarmSettings.androidStopAlarmOnTermination && !isCallAlarm

        // Acquire a wake lock to wake up the device
        val wakeLock = (getSystemService(Context.POWER_SERVICE) as PowerManager)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "app:AlarmWakelockTag")
        wakeLock.acquire(5 * 60 * 1000L) // Acquire for 5 minutes

        // If there are no other alarms scheduled, turn off the warning notification.
        val storage = alarmStorage
        if (storage != null) {
            if (!storage.hasOtherScheduledAlarms(id)) {
                val serviceIntent = Intent(this, NotificationOnKillService::class.java)
                // If the service isn't running this call will be ignored.
                this.stopService(serviceIntent)
                Log.d(TAG, "Turning off the warning notification.")
            } else {
                Log.d(TAG, "Keeping the warning notification on because there are other pending alarms.")
            }
        }

        return START_STICKY
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        Log.d(TAG, "App closed, checking if alarm should be stopped.")

        if (shouldStopAlarmOnTermination) {
            Log.d(TAG, "Stopping alarm as androidStopAlarmOnTermination is true.")
            unsaveAlarm(alarmId)
            stopSelf()
        } else {
            Log.d(TAG, "Keeping alarm running as androidStopAlarmOnTermination is false.")
        }
        
        super.onTaskRemoved(rootIntent)
    }

    private fun startAlarmService(id: Int, notification: Notification) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                id,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK
            )
        } else {
            startForeground(id, notification)
        }
    }

    fun handleStopAlarmCommand(alarmId: Int) {
        if (alarmId == 0) return
        unsaveAlarm(alarmId)
    }

    internal fun stopAlarmForApi(alarmId: Int) = stopAlarm(alarmId)

    private fun unsaveAlarm(id: Int) {
        stopAlarm(id)
        alarmStorage?.unsaveAlarm(id)
        // Notify the plugin about the alarm being stopped.
        AlarmPlugin.alarmTriggerApi?.alarmStopped(id.toLong()) {
            if (it.isSuccess) {
                Log.d(TAG, "Alarm stopped notification for $id was processed successfully by Flutter.")
            } else {
                Log.d(TAG, "Alarm stopped notification for $id encountered error in Flutter.")
            }
        }
    }

    fun silenceActiveCalls(): Boolean = volumeMonitor.silenceActive()

    fun silenceRingingAlarm(id: Int): Boolean {
        if (id !in ringingAlarmIds) return false
        volumeMonitor.remove(id)
        audioService?.stopAudio(id)
        stopVibration(id)
        releaseIdleAudio()
        return true
    }

    private fun stopAlarm(id: Int) {
        volumeMonitor.remove(id)
        try {
            audioService?.stopAudio(id)
            ringingAlarmIds = ringingAlarmIds - id
            stopVibration(id)
            releaseIdleAudio()

            if (ringingAlarmIds.isEmpty()) {
                AlarmRingingLiveData.instance.update(false)
                stopForeground(true)
                stopSelf()
            }
        } catch (e: IllegalStateException) {
            Log.e(TAG, "Illegal State: ${e.message}", e)
        } catch (e: Exception) {
            Log.e(TAG, "Error in stopping alarm: ${e.message}", e)
        }
    }

    private fun stopVibration(id: Int) {
        if (vibratingAlarmIds.remove(id) && vibratingAlarmIds.isEmpty()) {
            vibrationService?.stopVibrating()
        }
    }

    private fun releaseIdleAudio() {
        if (audioService?.getPlayingMediaPlayersIds().isNullOrEmpty()) {
            volumeService?.restorePreviousVolume(showSystemVolumeUi)
            if (audioFocusRequested) {
                volumeService?.abandonAudioFocus()
                audioFocusRequested = false
            }
        }
    }

    override fun onDestroy() {
        volumeMonitor.close()
        ringingAlarmIds = listOf()
        vibratingAlarmIds.clear()

        audioService?.cleanUp()
        vibrationService?.stopVibrating()
        releaseIdleAudio()

        AlarmRingingLiveData.instance.update(false)

        stopForeground(true)
        instance = null

        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null
}
