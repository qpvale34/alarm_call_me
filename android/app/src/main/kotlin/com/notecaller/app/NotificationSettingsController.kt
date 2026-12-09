package com.notecaller.app

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.os.Parcelable
import android.provider.Settings
import android.util.Log
import com.gdelataillade.alarm.services.ReminderNotification
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

internal class NotificationSettingsController(
    private val activity: Activity,
    messenger: BinaryMessenger,
) {
    companion object {
        private const val CHANNEL = "com.notecaller.app/notification_settings"
        private const val PICK_SOUND_REQUEST = 4211
        private const val TAG = "NotificationSettings"

        @Suppress("DEPRECATION")
        internal fun pickerResult(context: Context, resultCode: Int, data: Intent?): Map<String, Any?> {
            if (resultCode != Activity.RESULT_OK) return cancelledPickerResult()
            val uri = data?.getParcelableExtra<Parcelable>(RingtoneManager.EXTRA_RINGTONE_PICKED_URI) as? Uri
                ?: return cancelledPickerResult()
            if (uri == Settings.System.DEFAULT_NOTIFICATION_URI) {
                return mapOf("cancelled" to false, "uri" to null, "name" to null)
            }
            val name = runCatching {
                RingtoneManager.getRingtone(context, uri)?.let { ringtone ->
                    try {
                        ringtone.getTitle(context)
                    } finally {
                        ringtone.stop()
                    }
                }
            }.getOrNull()
            return mapOf("cancelled" to false, "uri" to uri.toString(), "name" to name)
        }

        private fun cancelledPickerResult(): Map<String, Any?> =
            mapOf("cancelled" to true, "uri" to null, "name" to null)
    }

    private val channel = MethodChannel(messenger, CHANNEL)
    private var pendingPickerResult: MethodChannel.Result? = null

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "pickSound" -> pickSound(call.argument<String>("uri"), result)
                "preview" -> {
                    val title = call.argument<String>("title")
                    val body = call.argument<String>("body")
                    if (title == null || body == null) {
                        result.error("bad_args", "preview expects title and body", null)
                    } else {
                        result.success(preview(title, body))
                    }
                }
                "openSystemSettings" -> result.success(openSystemSettings())
                else -> result.notImplemented()
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun pickSound(existingUri: String?, result: MethodChannel.Result) {
        if (pendingPickerResult != null) {
            result.error("sound_picker_busy", "Notification sound picker is already open", null)
            return
        }
        val intent = Intent(RingtoneManager.ACTION_RINGTONE_PICKER)
            .putExtra(RingtoneManager.EXTRA_RINGTONE_TYPE, RingtoneManager.TYPE_NOTIFICATION)
            .putExtra(RingtoneManager.EXTRA_RINGTONE_SHOW_DEFAULT, true)
            .putExtra(RingtoneManager.EXTRA_RINGTONE_SHOW_SILENT, false)
            .putExtra(RingtoneManager.EXTRA_RINGTONE_DEFAULT_URI, Settings.System.DEFAULT_NOTIFICATION_URI)
            .putExtra(RingtoneManager.EXTRA_RINGTONE_EXISTING_URI, ReminderNotification.resolveSoundUri(activity, existingUri))
        pendingPickerResult = result
        try {
            activity.startActivityForResult(intent, PICK_SOUND_REQUEST)
        } catch (_: ActivityNotFoundException) {
            finishUnavailablePicker(result)
        } catch (_: SecurityException) {
            finishUnavailablePicker(result)
        }
    }

    private fun finishUnavailablePicker(result: MethodChannel.Result) {
        pendingPickerResult = null
        result.error("sound_picker_unavailable", "Notification sound picker unavailable", null)
    }

    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != PICK_SOUND_REQUEST) return
        val result = pendingPickerResult ?: return
        pendingPickerResult = null
        result.success(pickerResult(activity, resultCode, data))
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        pendingPickerResult?.success(cancelledPickerResult())
        pendingPickerResult = null
    }

    private fun preview(title: String, body: String): Boolean = try {
        ReminderNotification.preview(activity, title, body)
    } catch (exception: SecurityException) {
        Log.w(TAG, "Cannot post reminder preview", exception)
        false
    }

    private fun openSystemSettings(): Boolean {
        val appSettings = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channelId = try {
                ReminderNotification.ensureCurrentChannel(activity)
            } catch (exception: SecurityException) {
                Log.w(TAG, "Cannot create reminder notification channel", exception)
                null
            }
            if (channelId != null) {
                val channelSettings = Intent(Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS)
                    .putExtra(Settings.EXTRA_APP_PACKAGE, activity.packageName)
                    .putExtra(Settings.EXTRA_CHANNEL_ID, channelId)
                if (startSettings(channelSettings)) return true
            }
            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                .putExtra(Settings.EXTRA_APP_PACKAGE, activity.packageName)
        } else {
            Intent("android.settings.APP_NOTIFICATION_SETTINGS")
                .putExtra("app_package", activity.packageName)
                .putExtra("app_uid", activity.applicationInfo.uid)
        }

        val details = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", activity.packageName, null))
        return startSettings(appSettings) || startSettings(details)
    }

    private fun startSettings(intent: Intent): Boolean = try {
        activity.startActivity(intent)
        true
    } catch (_: ActivityNotFoundException) {
        false
    } catch (_: SecurityException) {
        false
    }
}
