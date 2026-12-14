package com.notecaller.app

import android.content.Context
import android.view.KeyEvent
import com.gdelataillade.alarm.alarm.AlarmService
import com.gdelataillade.alarm.services.callSilenceKey
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

internal class CallSilenceKeyController(
    context: Context,
    messenger: BinaryMessenger,
    private val silenceActiveCall: () -> Boolean = {
        AlarmService.instance?.silenceActiveCalls() == true
    },
) {
    private val preferences = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
    private val channel = MethodChannel(messenger, "com.notecaller.app/call_silence_keys")
    private val consumedKeys = mutableSetOf<Int>()
    private var listening = false

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "silenceRingingAlarm" -> {
                    val id = call.arguments as? Int
                    result.success(id != null && AlarmService.instance?.silenceRingingAlarm(id) == true)
                }
                "setListening" -> {
                    listening = call.arguments == true
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    fun dispatchKeyEvent(event: KeyEvent): Boolean {
        val key = when (event.keyCode) {
            KeyEvent.KEYCODE_VOLUME_UP -> "volumeUp"
            KeyEvent.KEYCODE_VOLUME_DOWN -> "volumeDown"
            KeyEvent.KEYCODE_VOLUME_MUTE -> "volumeMute"
            else -> return false
        }

        if (event.action == KeyEvent.ACTION_UP) return consumedKeys.remove(event.keyCode)
        if (event.action != KeyEvent.ACTION_DOWN) return false
        if (event.repeatCount > 0) return event.keyCode in consumedKeys

        consumedKeys.remove(event.keyCode)
        if (!isAssigned(key)) return false
        // The lock-screen activity can receive keys before Flutter has a route
        // or has registered its method channel listener.
        val silenced = silenceActiveCall()
        if (!silenced && !listening) return false
        consumedKeys.add(event.keyCode)
        if (silenced) {
            listening = false
        } else {
            channel.invokeMethod("key", key)
        }
        return true
    }

    private fun isAssigned(key: String): Boolean {
        val assignment = callSilenceKey(preferences.all)
        return assignment == "both" || assignment == key
    }

    fun dispose() {
        listening = false
        consumedKeys.clear()
        channel.setMethodCallHandler(null)
    }
}
