package com.gdelataillade.alarm.services

import android.content.Context
import android.media.AudioManager
import android.os.Handler
import android.os.Looper

/** Other apps own their key events. Observe actual mixer changes only while a call alerts. */
internal class RingingVolumeMonitor(context: Context, private val silence: (Int) -> Unit) {
    private val audio = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private val handler = Handler(Looper.getMainLooper())
    private val assignments = mutableMapOf<Int, String>()
    private val streams = intArrayOf(AudioManager.STREAM_MUSIC, AudioManager.STREAM_RING, AudioManager.STREAM_ALARM)
    private fun levels() = IntArray(streams.size) { audio.getStreamVolume(streams[it]) }
    private var previous = IntArray(0)

    private val sample = object : Runnable {
        override fun run() {
            val current = levels()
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

    fun start(id: Int, preferences: Map<String, *>) {
        val key = preferences["flutter.pref_call_silence_key"] as? String
            ?: if (preferences["flutter.pref_call_volume_mute_enabled"] == false) "none" else "both"
        if (key == "none") return
        assignments[id] = key
        // Capture after the service has applied its own ringtone volume.
        previous = levels()
        handler.removeCallbacks(sample)
        handler.postDelayed(sample, 200)
    }

    fun remove(id: Int) {
        assignments.remove(id)
        if (assignments.isEmpty()) handler.removeCallbacks(sample)
    }

    fun close() {
        assignments.clear()
        handler.removeCallbacks(sample)
    }
}
