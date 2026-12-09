package com.notecaller.app

import android.app.Activity
import android.app.KeyguardManager
import android.content.Context
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricPrompt
import android.os.Build
import android.os.CancellationSignal
import android.view.WindowManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class PrivacyController(
    private val activity: Activity,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler {
    companion object {
        const val CHANNEL = "com.notecaller.app/privacy"
        private const val LOCK_ENABLED = "privacy_lock_enabled"
        private const val CREDENTIAL_REQUEST = 8365
    }

    private val prefs by lazy {
        activity.getSharedPreferences(WidgetItemRenderer.PREFS_NAME, Context.MODE_PRIVATE)
    }
    private val channel = MethodChannel(messenger, CHANNEL)
    private var pendingAuthentication: MethodChannel.Result? = null
    private var cancellation: CancellationSignal? = null
    private var awaitingCredential = false

    init {
        channel.setMethodCallHandler(this)
        updateSecureWindow(runCatching { lockEnabled() }.getOrDefault(true))
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        pendingAuthentication?.let { finish(it, false) }
    }

    fun onActivityResult(requestCode: Int, resultCode: Int): Boolean {
        if (requestCode != CREDENTIAL_REQUEST || !awaitingCredential) return false
        pendingAuthentication?.let { finish(it, resultCode == Activity.RESULT_OK) }
        return true
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "getEnabled" -> result.success(lockEnabled())
                "getWidgetPrivacyMode" -> result.success(PrivacyWidgetRedactor.mode(prefs))
                "availability" -> result.success(canAuthenticate())
                "authenticate" -> {
                    val reason = call.argument<String>("reason")
                    val cancel = call.argument<String>("cancel")
                    if (reason.isNullOrBlank() || cancel.isNullOrBlank()) {
                        result.success(false)
                    } else {
                        authenticate(reason, cancel, result)
                    }
                }
                "setLockEnabled" -> {
                    val enabled = call.argument<Boolean>("enabled")
                    val saved = enabled != null && prefs.edit()
                        .putBoolean(LOCK_ENABLED, enabled).commit()
                    if (saved) updateSecureWindow(enabled == true)
                    result.success(saved)
                }
                "setWidgetPrivacy" -> {
                    val mode = call.argument<String>("mode")
                    if (mode == null || mode !in PrivacyWidgetRedactor.modes) {
                        result.success(false)
                    } else {
                        HomeNoteWidgetProvider.setPrivacyMode(activity, mode, result::success)
                    }
                }
                else -> result.notImplemented()
            }
        } catch (_: Exception) {
            result.error("privacy_unavailable", null, null)
        }
    }

    private fun lockEnabled(): Boolean {
        val value = prefs.all[LOCK_ENABLED] ?: return false
        return value as? Boolean ?: true
    }

    private fun updateSecureWindow(enabled: Boolean) {
        if (enabled) {
            activity.window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        } else {
            activity.window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
        }
    }

    private fun canAuthenticate(): Boolean = hasDeviceCredential() || biometricAvailable()

    private fun hasDeviceCredential(): Boolean =
        activity.getSystemService(KeyguardManager::class.java)?.isDeviceSecure == true

    @Suppress("DEPRECATION")
    private fun biometricAvailable(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return false
        val manager = activity.getSystemService(BiometricManager::class.java) ?: return false
        val status = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            manager.canAuthenticate(BiometricManager.Authenticators.BIOMETRIC_STRONG)
        } else {
            manager.canAuthenticate()
        }
        return status == BiometricManager.BIOMETRIC_SUCCESS
    }

    @Suppress("DEPRECATION")
    private fun authenticate(reason: String, cancel: String, result: MethodChannel.Result) {
        if (pendingAuthentication != null || activity.isFinishing || activity.isDestroyed) {
            result.success(false)
            return
        }
        pendingAuthentication = result
        try {
            val credential = hasDeviceCredential()
            val biometric = biometricAvailable()
            when {
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.R && biometric -> {
                    val allowed = BiometricManager.Authenticators.BIOMETRIC_STRONG or
                        if (credential) BiometricManager.Authenticators.DEVICE_CREDENTIAL else 0
                    val builder = BiometricPrompt.Builder(activity).setTitle(reason)
                        .setAllowedAuthenticators(allowed)
                    showPrompt(builder, if (credential) null else cancel, result)
                }
                credential -> {
                    val keyguard = activity.getSystemService(KeyguardManager::class.java)
                    val intent = keyguard?.createConfirmDeviceCredentialIntent(reason, null)
                    if (intent == null) {
                        finish(result, false)
                    } else {
                        awaitingCredential = true
                        activity.startActivityForResult(intent, CREDENTIAL_REQUEST)
                    }
                }
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && biometric -> {
                    showPrompt(BiometricPrompt.Builder(activity).setTitle(reason), cancel, result)
                }
                else -> finish(result, false)
            }
        } catch (_: Exception) {
            finish(result, false)
        }
    }

    @androidx.annotation.RequiresApi(Build.VERSION_CODES.P)
    private fun showPrompt(
        builder: BiometricPrompt.Builder,
        cancel: String?,
        result: MethodChannel.Result,
    ) {
        val executor = activity.mainExecutor
        if (cancel != null) {
            builder.setNegativeButton(cancel, executor) { _, _ -> finish(result, false) }
        }
        val signal = CancellationSignal()
        cancellation = signal
        builder.build().authenticate(signal, executor, object : BiometricPrompt.AuthenticationCallback() {
            override fun onAuthenticationSucceeded(response: BiometricPrompt.AuthenticationResult) {
                finish(result, true)
            }

            override fun onAuthenticationError(code: Int, message: CharSequence) {
                finish(result, false)
            }
        })
    }

    private fun finish(result: MethodChannel.Result, success: Boolean) {
        if (pendingAuthentication !== result) return
        pendingAuthentication = null
        awaitingCredential = false
        val signal = cancellation
        cancellation = null
        signal?.cancel()
        result.success(success)
    }
}
