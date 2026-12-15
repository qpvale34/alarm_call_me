package com.gdelataillade.alarm.services

import android.content.Context
import android.database.ContentObserver
import android.media.AudioManager
import android.os.Handler
import android.os.Looper
import android.provider.Settings

fun callSilenceKey(preferences: Map<String, *>): String {
    val saved = preferences["flutter.pref_call_silence_key"] as? String
        ?: return if (preferences["flutter.pref_call_volume_mute_enabled"] == false) "none" else "both"
    return when (saved) {
        "volumeUp", "volumeDown", "none" -> saved
        else -> "both"
    }
}

/** Other apps own their key events. Observe actual mixer changes only while a call alerts. */
internal class RingingVolumeMonitor(context: Context, private val silence: (Int) -> Unit) {
    private val audio = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private val handler = Handler(Looper.getMainLooper())
    private val assignments = mutableMapOf<Int, String>()
    private val resolver = context.contentResolver
    private val streams = intArrayOf(
        AudioManager.STREAM_MUSIC,
        AudioManager.STREAM_RING,
        AudioManager.STREAM_ALARM,
        AudioManager.STREAM_NOTIFICATION,
        AudioManager.STREAM_VOICE_CALL,
    )
    private fun levels() = IntArray(streams.size) { audio.getStreamVolume(streams[it]) }
    private var previous = IntArray(0)
    private var pendingAlarmLevel: Int? = null
    private var adjustmentDeadline = 0L
    private var observing = false
    private val volumeChanges = object : ContentObserver(handler) {
        override fun onChange(selfChange: Boolean) {
            if (assignments.isEmpty()) return
            handler.removeCallbacks(sample)
            sample.run()
        }
    }

    private val sample = object : Runnable {
        override fun run() {
            val current = levels()
            // Some mixers report our own setStreamVolume asynchronously.
            // Ignore only that exact change, never a physical key on another stream.
            val alarm = streams.indexOf(AudioManager.STREAM_ALARM)
            if (pendingAlarmLevel != null && current[alarm] != previous[alarm]) {
                if (android.os.SystemClock.elapsedRealtime() <= adjustmentDeadline &&
                    current[alarm] == pendingAlarmLevel) previous[alarm] = current[alarm]
                pendingAlarmLevel = null
            }
            val raised = current.indices.any { current[it] > previous[it] }
            val lowered = current.indices.any { current[it] < previous[it] }
            previous = current
            if (raised || lowered) {
                assignments.filterValues {
                    it == "both" || (raised && it == "volumeUp") || (lowered && it == "volumeDown")
                }.keys.toList().forEach(silence)
            }
            if (assignments.isNotEmpty()) handler.postDelayed(this, 200)
        }
    }

    fun start(id: Int, preferences: Map<String, *>, appliedLevel: Int? = null) {
        val key = callSilenceKey(preferences)
        if (key == "none") return
        assignments[id] = key
        // Capture after the service has applied its own ringtone volume.
        previous = levels()
        pendingAlarmLevel = appliedLevel?.takeUnless { it == previous[streams.indexOf(AudioManager.STREAM_ALARM)] }
        adjustmentDeadline = android.os.SystemClock.elapsedRealtime() + 1000L
        if (!observing) {
            // Some devices defer writing the volume setting. Keep sampling as
            // a fallback, comparing only audio stream levels on other changes.
            observing = runCatching {
                resolver.registerContentObserver(Settings.System.CONTENT_URI, true, volumeChanges)
            }.isSuccess
        }
        handler.removeCallbacks(sample)
        handler.postDelayed(sample, 200)
    }

    fun silenceActive(): Boolean {
        val ids = assignments.keys.toList()
        ids.forEach(silence)
        return ids.isNotEmpty()
    }

    fun remove(id: Int) {
        assignments.remove(id)
        if (assignments.isEmpty()) close()
    }

    fun close() {
        assignments.clear()
        handler.removeCallbacks(sample)
        if (observing) {
            resolver.unregisterContentObserver(volumeChanges)
            observing = false
        }
    }
}
