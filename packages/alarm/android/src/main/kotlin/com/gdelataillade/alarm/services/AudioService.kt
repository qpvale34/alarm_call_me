package com.gdelataillade.alarm.services

import android.content.Context
import android.media.AudioAttributes
import android.media.MediaPlayer
import android.media.RingtoneManager
import com.gdelataillade.alarm.models.VolumeFadeStep
import java.util.concurrent.ConcurrentHashMap
import java.util.Timer
import java.util.TimerTask
import io.flutter.Log
import kotlin.time.Duration
import kotlin.time.Duration.Companion.milliseconds

class AudioService(private val context: Context) {
    companion object {
        private const val TAG = "AudioService"
    }

    private val mediaPlayers = ConcurrentHashMap<Int, MediaPlayer>()
    private val timers = ConcurrentHashMap<Int, Timer>()

    fun getPlayingMediaPlayersIds(): List<Int> {
        return mediaPlayers.filter { (_, player) -> runCatching { player.isPlaying }.getOrDefault(false) }.keys.toList()
    }

    fun playAudio(
        id: Int,
        filePath: String?,
        loopAudio: Boolean,
        fadeDuration: Duration?,
        fadeSteps: List<VolumeFadeStep>,
        onAudioComplete: () -> Unit,
    ) {
        stopAudio(id)
        val sources = listOf(filePath, "assets/audio/tune.mp3", null).distinct()
        fun playFrom(index: Int) {
            if (index == sources.size) {
                Log.e(TAG, "All ringtone sources failed for alarm $id")
                onAudioComplete()
                return
            }
            val player = MediaPlayer()
            try {
                player.setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_ALARM)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                        .build()
                )
                val source = sources[index]
                when {
                    source == null -> player.setDataSource(
                        context, RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
                    )
                    source.startsWith("content://") || source.startsWith("file://") ->
                        player.setDataSource(context, android.net.Uri.parse(source))
                    source.startsWith("assets/") ->
                        context.assets.openFd("flutter_assets/$source").use { fd ->
                            player.setDataSource(fd.fileDescriptor, fd.startOffset, fd.length)
                        }
                    source.startsWith("/") -> player.setDataSource(source)
                    else -> player.setDataSource("${context.filesDir.parent}/app_flutter/$source")
                }
                player.prepare()
                player.isLooping = loopAudio
                player.setOnErrorListener { failed, _, _ ->
                    // An asynchronous decoder error must never restart a silenced call.
                    if (mediaPlayers[id] === failed) {
                        stopAudio(id)
                        playFrom(index + 1)
                    }
                    true
                }
                player.setOnCompletionListener { finished ->
                    if (!loopAudio && mediaPlayers[id] === finished) {
                        stopAudio(id)
                        onAudioComplete()
                    }
                }
                player.start()
                mediaPlayers[id] = player
                if (fadeSteps.isNotEmpty() || fadeDuration != null) {
                    val timer = Timer(true)
                    timers[id] = timer
                    if (fadeSteps.isNotEmpty()) startStaircaseFadeIn(player, fadeSteps, timer)
                    else if (fadeDuration != null) startFadeIn(player, fadeDuration, timer)
                }
            } catch (error: Exception) {
                Log.w(TAG, "Ringtone source $index unavailable for alarm $id", error)
                if (mediaPlayers[id] === player) stopAudio(id) else player.release()
                playFrom(index + 1)
            }
        }
        playFrom(0)
    }

    fun stopAudio(id: Int) {
        timers.remove(id)?.cancel()
        val player = mediaPlayers.remove(id) ?: return
        synchronized(player) { player.release() }
    }

    private fun startFadeIn(mediaPlayer: MediaPlayer, duration: Duration, timer: Timer) {
        val maxVolume = 1.0f
        val fadeDuration = duration.inWholeMilliseconds
        val fadeInterval = 100L
        val numberOfSteps = (fadeDuration / fadeInterval).coerceAtLeast(1)
        val deltaVolume = maxVolume / numberOfSteps
        var volume = 0.0f

        timer.schedule(object : TimerTask() {
            override fun run() = synchronized(mediaPlayer) {
                if (!mediaPlayers.containsValue(mediaPlayer) || !mediaPlayer.isPlaying) {
                    cancel()
                    return@synchronized
                }

                mediaPlayer.setVolume(volume, volume)
                volume += deltaVolume

                if (volume >= maxVolume) {
                    mediaPlayer.setVolume(maxVolume, maxVolume)
                    cancel()
                }
                Unit
            }
        }, 0, fadeInterval)
    }

    private fun startStaircaseFadeIn(
        mediaPlayer: MediaPlayer,
        steps: List<VolumeFadeStep>,
        timer: Timer
    ) {
        val fadeIntervalMillis = 100L
        var currentStep = 0

        timer.schedule(object : TimerTask() {
            override fun run() = synchronized(mediaPlayer) {
                if (!mediaPlayers.containsValue(mediaPlayer) || !mediaPlayer.isPlaying) {
                    cancel()
                    return@synchronized
                }

                val currentTime = (currentStep * fadeIntervalMillis).milliseconds
                val nextIndex = steps.indexOfFirst { it.time >= currentTime }

                if (nextIndex < 0) {
                    cancel()
                    return@synchronized
                }

                val nextVolume = steps[nextIndex].volume
                var currentVolume = nextVolume

                if (nextIndex > 0) {
                    val prevTime = steps[nextIndex - 1].time
                    val nextTime = steps[nextIndex].time
                    val nextRatio = (currentTime - prevTime) / (nextTime - prevTime)

                    val prevVolume = steps[nextIndex - 1].volume
                    currentVolume = nextVolume * nextRatio + prevVolume * (1 - nextRatio)
                }

                mediaPlayer.setVolume(currentVolume.toFloat(), currentVolume.toFloat())
                currentStep++
                Unit
            }
        }, 0, fadeIntervalMillis)
    }

    fun cleanUp() {
        timers.values.forEach(Timer::cancel)
        timers.clear()

        mediaPlayers.keys.toList().forEach(::stopAudio)
    }
}
