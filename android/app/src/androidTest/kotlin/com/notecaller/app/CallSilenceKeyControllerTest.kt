package com.notecaller.app

import android.content.Context
import android.content.ContextWrapper
import android.content.SharedPreferences
import android.view.KeyEvent
import androidx.test.platform.app.InstrumentationRegistry
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.StandardMethodCodec
import java.nio.ByteBuffer
import java.util.UUID
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class CallSilenceKeyControllerTest {
    @Test
    fun volumeDownMutesBeforeFlutterListensAndDoesNotConsumeLaterPresses() {
        var ringing = true
        withController(silenceActiveCall = {
            val wasRinging = ringing
            ringing = false
            wasRinging
        }) { controller, messenger, prefs ->
            prefs.edit().putString("flutter.pref_call_silence_key", "volumeDown").commit()
            val down = KeyEvent(KeyEvent.ACTION_DOWN, KeyEvent.KEYCODE_VOLUME_DOWN)
            assertFalse(controller.dispatchKeyEvent(KeyEvent(KeyEvent.ACTION_DOWN, KeyEvent.KEYCODE_VOLUME_UP)))
            assertTrue(ringing)
            assertTrue(controller.dispatchKeyEvent(down))
            assertFalse(ringing)
            assertTrue(controller.dispatchKeyEvent(KeyEvent(KeyEvent.ACTION_UP, KeyEvent.KEYCODE_VOLUME_DOWN)))
            assertFalse(controller.dispatchKeyEvent(down))
            assertTrue(messenger.keys.isEmpty())
        }
    }

    @Test
    fun assignedPressDispatchesOnceAndConsumesReleaseAfterListeningStops() = withController { controller, messenger, prefs ->
        prefs.edit().putString("flutter.pref_call_silence_key", "volumeDown").commit()
        val down = KeyEvent(KeyEvent.ACTION_DOWN, KeyEvent.KEYCODE_VOLUME_DOWN)
        assertFalse(controller.dispatchKeyEvent(down))

        messenger.setListening(true)
        assertFalse(controller.dispatchKeyEvent(KeyEvent(KeyEvent.ACTION_DOWN, KeyEvent.KEYCODE_VOLUME_UP)))
        assertFalse(controller.dispatchKeyEvent(KeyEvent(KeyEvent.ACTION_DOWN, KeyEvent.KEYCODE_POWER)))
        assertTrue(controller.dispatchKeyEvent(down))
        assertTrue(controller.dispatchKeyEvent(KeyEvent.changeTimeRepeat(down, down.eventTime, 1)))
        messenger.setListening(false)

        assertTrue(controller.dispatchKeyEvent(KeyEvent(KeyEvent.ACTION_UP, KeyEvent.KEYCODE_VOLUME_DOWN)))
        assertFalse(controller.dispatchKeyEvent(down))
        assertEquals(listOf("volumeDown"), messenger.keys)
    }

    @Test
    fun explicitAssignmentOverridesLegacySettingAndBothIncludesMute() = withController { controller, messenger, prefs ->
        prefs.edit().putBoolean("flutter.pref_call_volume_mute_enabled", false).commit()
        val mute = KeyEvent(KeyEvent.ACTION_DOWN, KeyEvent.KEYCODE_VOLUME_MUTE)
        messenger.setListening(true)
        assertFalse(controller.dispatchKeyEvent(mute))

        prefs.edit().putString("flutter.pref_call_silence_key", "invalid").commit()
        assertTrue(controller.dispatchKeyEvent(mute))
        assertTrue(controller.dispatchKeyEvent(KeyEvent(KeyEvent.ACTION_UP, KeyEvent.KEYCODE_VOLUME_MUTE)))
        prefs.edit().putString("flutter.pref_call_silence_key", "both").commit()
        assertTrue(controller.dispatchKeyEvent(mute))
        prefs.edit().putString("flutter.pref_call_silence_key", "none").commit()
        assertFalse(controller.dispatchKeyEvent(KeyEvent(KeyEvent.ACTION_DOWN, KeyEvent.KEYCODE_VOLUME_UP)))
        assertEquals(listOf("volumeMute", "volumeMute"), messenger.keys)
    }

    private fun withController(
        silenceActiveCall: () -> Boolean = { false },
        block: (CallSilenceKeyController, TestMessenger, SharedPreferences) -> Unit,
    ) {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val appContext = instrumentation.targetContext
        val prefs = appContext.getSharedPreferences("call_silence_test_${UUID.randomUUID()}", Context.MODE_PRIVATE)
        val isolatedContext = object : ContextWrapper(appContext) {
            override fun getSharedPreferences(name: String, mode: Int) = prefs
        }
        instrumentation.runOnMainSync {
            val messenger = TestMessenger()
            val controller = CallSilenceKeyController(isolatedContext, messenger, silenceActiveCall)
            try {
                block(controller, messenger, prefs)
            } finally {
                controller.dispose()
                prefs.edit().clear().commit()
            }
        }
    }

    private class TestMessenger : BinaryMessenger {
        private val codec = StandardMethodCodec.INSTANCE
        private var handler: BinaryMessenger.BinaryMessageHandler? = null
        val keys = mutableListOf<String>()

        override fun setMessageHandler(channel: String, handler: BinaryMessenger.BinaryMessageHandler?) {
            assertEquals("com.notecaller.app/call_silence_keys", channel)
            this.handler = handler
        }

        override fun send(channel: String, message: ByteBuffer?) = send(channel, message, null)

        override fun send(channel: String, message: ByteBuffer?, callback: BinaryMessenger.BinaryReply?) {
            assertEquals("com.notecaller.app/call_silence_keys", channel)
            val wire = checkNotNull(message).duplicate().apply { flip() }
            val call = codec.decodeMethodCall(wire)
            assertEquals("key", call.method)
            keys.add(call.arguments as String)
        }

        fun setListening(listening: Boolean) {
            val wire = codec.encodeMethodCall(MethodCall("setListening", listening)).apply { flip() }
            checkNotNull(handler).onMessage(wire) { reply ->
                codec.decodeEnvelope(checkNotNull(reply).apply { flip() })
            }
        }
    }
}
