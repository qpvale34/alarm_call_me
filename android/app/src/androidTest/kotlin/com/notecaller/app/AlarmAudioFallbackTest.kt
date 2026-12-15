package com.notecaller.app

import androidx.test.platform.app.InstrumentationRegistry
import com.gdelataillade.alarm.services.AudioService
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.time.Duration.Companion.seconds

class AlarmAudioFallbackTest {
    @Test
    fun missingRingtoneFallsBackAndStopsDuringFade() {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val audio = AudioService(instrumentation.targetContext)
        instrumentation.runOnMainSync {
            try {
                audio.playAudio(931, "/missing/no-ringtone.mp3", true, 3.seconds, emptyList()) {}
                assertTrue(931 in audio.getPlayingMediaPlayersIds())
                audio.stopAudio(931)
                assertTrue(audio.getPlayingMediaPlayersIds().isEmpty())
            } finally {
                audio.cleanUp()
            }
        }
    }
}
