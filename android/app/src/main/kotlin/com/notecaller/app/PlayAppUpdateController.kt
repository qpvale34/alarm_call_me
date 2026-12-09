package com.notecaller.app

import android.app.Activity
import com.google.android.play.core.appupdate.AppUpdateInfo
import com.google.android.play.core.appupdate.AppUpdateManagerFactory
import com.google.android.play.core.install.InstallStateUpdatedListener
import com.google.android.play.core.install.model.AppUpdateType
import com.google.android.play.core.install.model.InstallStatus
import com.google.android.play.core.install.model.UpdateAvailability
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** Google Play owns package verification, download and installation. */
internal class PlayAppUpdateController(
    private val activity: Activity,
    messenger: BinaryMessenger,
) {
    companion object {
        const val REQUEST_CODE = 4210
    }

    private val manager = AppUpdateManagerFactory.create(activity.applicationContext)
    private val channel = MethodChannel(messenger, "com.notecaller.app/app_updates")
    private var disposed = false
    private var flowInProgress = false
    private var versionCode: Int? = null
    private var lastStatus = "current"
    private val listener = InstallStateUpdatedListener { state ->
        val status = when (state.installStatus()) {
            InstallStatus.DOWNLOADED -> "downloaded"
            InstallStatus.PENDING, InstallStatus.DOWNLOADING, InstallStatus.INSTALLING -> "downloading"
            InstallStatus.CANCELED -> "cancelled"
            InstallStatus.FAILED -> "unavailable"
            InstallStatus.INSTALLED -> "current"
            else -> null
        }
        if (status != null) publish(status)
    }

    init {
        manager.registerListener(listener)
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "check" -> query(result, start = false)
                "start" -> {
                    if (flowInProgress) result.success(snapshot())
                    else query(result, start = true)
                }
                "complete" -> {
                    // Recheck Play state: a stale Flutter view cannot request a restart.
                    manager.appUpdateInfo.addOnSuccessListener { info ->
                        if (disposed) return@addOnSuccessListener
                        if (info.installStatus() != InstallStatus.DOWNLOADED) {
                            result.success(false)
                        } else {
                            manager.completeUpdate()
                                .addOnSuccessListener { if (!disposed) result.success(true) }
                                .addOnFailureListener { if (!disposed) result.success(false) }
                        }
                    }.addOnFailureListener { if (!disposed) result.success(false) }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun snapshot() = mapOf("status" to lastStatus, "versionCode" to versionCode)

    private fun status(info: AppUpdateInfo): String = when (info.installStatus()) {
        InstallStatus.DOWNLOADED -> "downloaded"
        InstallStatus.PENDING, InstallStatus.DOWNLOADING, InstallStatus.INSTALLING -> "downloading"
        else -> when {
            info.updateAvailability() == UpdateAvailability.UPDATE_AVAILABLE ->
                if (info.isUpdateTypeAllowed(AppUpdateType.FLEXIBLE)) "available" else "unavailable"
            else -> "current"
        }
    }

    private fun query(result: MethodChannel.Result, start: Boolean) {
        manager.appUpdateInfo.addOnSuccessListener { info ->
            if (disposed) return@addOnSuccessListener
            versionCode = info.availableVersionCode()
            lastStatus = status(info)
            if (start && lastStatus == "available" && !flowInProgress) {
                try {
                    // FlutterActivity is not a ComponentActivity; use Play's Activity overload.
                    @Suppress("DEPRECATION")
                    val started = manager.startUpdateFlowForResult(
                        info, AppUpdateType.FLEXIBLE, activity, REQUEST_CODE,
                    )
                    flowInProgress = started
                    if (!started) lastStatus = "unavailable"
                } catch (_: Exception) {
                    lastStatus = "unavailable"
                    flowInProgress = false
                }
            }
            result.success(snapshot())
        }.addOnFailureListener {
            if (!disposed) result.success(mapOf("status" to "unavailable"))
        }
    }

    private fun publish(status: String) {
        if (disposed) return
        lastStatus = status
        channel.invokeMethod("statusChanged", snapshot())
    }

    fun onActivityResult(requestCode: Int, resultCode: Int) {
        if (requestCode != REQUEST_CODE) return
        flowInProgress = false
        when (resultCode) {
            Activity.RESULT_CANCELED -> publish("cancelled")
            Activity.RESULT_OK -> {
                // A small update may already be downloaded when the consent Activity returns.
                if (lastStatus != "downloaded") publish("downloading")
            }
            else -> publish("unavailable")
        }
    }

    fun dispose() {
        disposed = true
        manager.unregisterListener(listener)
        channel.setMethodCallHandler(null)
    }
}
