package com.notecaller.app

import android.app.KeyguardManager
import android.app.NotificationManager
import android.app.Activity
import android.content.ActivityNotFoundException
import android.net.Uri
import android.provider.Settings
import android.provider.CalendarContract
import android.speech.tts.TextToSpeech
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import android.util.Log
import android.view.KeyEvent
import android.view.WindowManager
import com.gdelataillade.alarm.services.NotificationHandler
import com.gdelataillade.alarm.services.NotificationOnKillService
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.ArrayDeque

class MainActivity : FlutterActivity() {

    companion object {
        private const val CHANNEL = "com.notecaller.app/widget"
        private const val CALL_NOTIFICATION_CHANNEL = "com.notecaller.app/call_notifications"
        private const val CALENDAR_INSERT_CHANNEL = "com.notecaller.app/calendar_insert"
        private const val TTS_SETTINGS_CHANNEL = "com.notecaller.app/tts_settings"
        private const val PERMISSION_SETTINGS_CHANNEL = "com.notecaller.app/permission_settings"
        private const val CALENDAR_INSERT_REQUEST = 4207
        private const val TAG = "MainActivity"
    }

    private var methodChannel: MethodChannel? = null
    private var callNotificationManager: NativeCallNotificationManager? = null
    private var pendingCalendarResult: MethodChannel.Result? = null
    private var appUpdateController: PlayAppUpdateController? = null
    private var privacyController: PrivacyController? = null
    private var callSilenceKeyController: CallSilenceKeyController? = null
    private var notificationSettingsController: NotificationSettingsController? = null

    private val pendingNavigationUris = ArrayDeque<String>()
    private var navigationReady = false
    private var pendingQuickNote: String? = null
    private var speechResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        NotificationOnKillService.clearPostedWarning(this)
        appUpdateController?.dispose()
        appUpdateController = PlayAppUpdateController(
            this, flutterEngine.dartExecutor.binaryMessenger,
        )
        privacyController?.dispose()
        privacyController = PrivacyController(this, flutterEngine.dartExecutor.binaryMessenger)
        callSilenceKeyController?.dispose()
        callSilenceKeyController = CallSilenceKeyController(
            this, flutterEngine.dartExecutor.binaryMessenger,
        )
        notificationSettingsController?.dispose()
        notificationSettingsController = NotificationSettingsController(
            this, flutterEngine.dartExecutor.binaryMessenger,
        )

        methodChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            CHANNEL
        )
        callNotificationManager = NativeCallNotificationManager(applicationContext)

        // Flutter tarafı "getInitialUri" veya "refreshWidgets" çağrısı yaptığında cevap ver
        methodChannel!!.setMethodCallHandler { call, result ->
            when (call.method) {
                "dictate" -> {
                    if (speechResult != null) {
                        result.error("busy", "Recognition in progress", null)
                    } else {
                        val speech = Intent(android.speech.RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                            putExtra(android.speech.RecognizerIntent.EXTRA_LANGUAGE_MODEL,
                                android.speech.RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                            putExtra(android.speech.RecognizerIntent.EXTRA_LANGUAGE,
                                if (call.arguments == "tr") "tr-TR" else "en-US")
                        }
                        speechResult = result
                        try {
                            startActivityForResult(speech, 4093)
                        } catch (e: Exception) {
                            speechResult = null
                            result.error("unavailable", "Speech recognizer unavailable", null)
                        }
                    }
                }
                "getInitialUri" -> {
                    navigationReady = true
                    result.success(pendingNavigationUris.pollFirst())
                    while (pendingNavigationUris.isNotEmpty()) {
                        methodChannel?.invokeMethod("onWidgetClicked", pendingNavigationUris.removeFirst())
                    }
                }
                "takeQuickNote" -> {
                    // The event and the resumed lifecycle may race. Only one wins.
                    val requested = pendingQuickNote
                    pendingQuickNote = null
                    result.success(requested)
                }
                "syncAppLanguage" -> {
                    val language = call.arguments as? String
                    if (language != "tr" && language != "en") {
                        result.error("bad_args", "Unsupported language", null)
                    } else {
                        HomeNoteWidgetProvider.syncLanguage(this, language)
                        result.success(null)
                    }
                }
                "refreshWidgets" -> {
                    HomeNoteWidgetProvider.refreshAllAsync(applicationContext)
                    result.success(true)
                }
                "syncWidgetSnapshot" -> {
                    @Suppress("UNCHECKED_CAST")
                    val payload = call.arguments as? Map<String, Any?>
                    if (payload == null) {
                        result.error("bad_args", "syncWidgetSnapshot expects a map", null)
                    } else {
                        HomeNoteWidgetProvider.saveSnapshotAndRefresh(applicationContext, payload) { ok ->
                            result.success(ok)
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            CALL_NOTIFICATION_CHANNEL
        ).setMethodCallHandler { call, result ->
            val manager = callNotificationManager
                ?: NativeCallNotificationManager(applicationContext).also {
                    callNotificationManager = it
                }
            when (call.method) {
                "cleanupLegacyIncomingCall" -> {
                    @Suppress("UNCHECKED_CAST")
                    val args = call.arguments as? Map<*, *>
                    val alarmId = (args?.get("alarmId") as? Number)?.toInt()
                    if (alarmId == null) {
                        result.error("bad_args", "cleanupLegacyIncomingCall expects alarmId", null)
                    } else {
                        manager.cleanupLegacyIncomingCall(alarmId)
                        result.success(null)
                    }
                }
                "setCallUiVisible" -> {
                    @Suppress("UNCHECKED_CAST")
                    val args = call.arguments as? Map<*, *>
                    if (args == null) {
                        result.error("bad_args", "setCallUiVisible expects a map", null)
                    } else {
                        if (hasWindowFocus()) manager.setCallUiVisible(args)
                        result.success(null)
                    }
                }
                "canUseFullScreenIntent" -> {
                    result.success(manager.canUseFullScreenIntent())
                }
                "openFullScreenIntentSettings" -> {
                    manager.openFullScreenIntentSettings()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            CALENDAR_INSERT_CHANNEL
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "openCalendarInsert" -> {
                    @Suppress("UNCHECKED_CAST")
                    val args = call.arguments as? Map<*, *>
                    val title = args?.get("title") as? String ?: "Not Asistanı Hatırlatması"
                    val description = args?.get("description") as? String ?: ""
                    val beginMillis = (args?.get("beginMillis") as? Number)?.toLong()
                    val endMillis = (args?.get("endMillis") as? Number)?.toLong()
                    if (beginMillis == null || endMillis == null) {
                        result.error("bad_args", "beginMillis and endMillis are required", null)
                    } else {
                        openCalendarInsert(title, description, beginMillis, endMillis, result)
                    }
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            TTS_SETTINGS_CHANNEL
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "openTtsSettings" -> {
                    result.success(openNativeTtsIntent("com.android.settings.TTS_SETTINGS"))
                }
                "installTtsData" -> {
                    val engine = runCatching {
                        Settings.Secure.getString(contentResolver, "tts_default_synth")
                    }.getOrNull()
                    result.success(
                        when {
                            openNativeTtsIntent(TextToSpeech.Engine.ACTION_INSTALL_TTS_DATA, engine) ->
                                "installScreen"
                            openNativeTtsIntent("com.android.settings.TTS_SETTINGS") -> "settings"
                            else -> "unavailable"
                        }
                    )
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            PERMISSION_SETTINGS_CHANNEL
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "openPermissionSettings" ->
                    result.success(openPermissionSettings(call.arguments as? String))
                "isBatteryOptimizationDisabled" -> {
                    val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager
                    result.success(pm?.isIgnoringBatteryOptimizations(packageName) == true)
                }
                "getReminderCallChannelStatus" -> result.success(getReminderCallChannelStatus())
                else -> result.notImplemented()
            }
        }
    }

    private fun getReminderCallChannelStatus(): String? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return null
        val manager = getSystemService(NotificationManager::class.java) ?: return null
        val channel = manager.getNotificationChannel(NotificationHandler.CHANNEL_ID)
            ?: return "notCreated"
        return when {
            channel.importance == NotificationManager.IMPORTANCE_NONE -> "blocked"
            channel.importance < NotificationManager.IMPORTANCE_HIGH -> "reduced"
            else -> "enabled"
        }
    }

    private fun openPermissionSettings(permission: String?): Boolean {
        val appUri = Uri.fromParts("package", packageName, null)
        val appDetails = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, appUri)
        val permissionIntent = when (permission) {
            "microphone", "camera", "appDetails" -> appDetails
            "notification" -> if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                    .putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
            } else appDetails
            "reminderCallChannel" -> if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val channelSettings = Intent(Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS)
                    .putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                    .putExtra(Settings.EXTRA_CHANNEL_ID, NotificationHandler.CHANNEL_ID)
                return startPermissionSettings(channelSettings) || openPermissionSettings("notification")
            } else return false
            "exactAlarm" -> if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM, appUri)
            } else return false
            "batteryOptimization" -> return tryStart(
                appDetails,
                Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)
            )
            "autostart" -> {
                if (!isXiaomiDevice()) return false
                return tryStart(
                    Intent().setComponent(
                        ComponentName(
                            "com.miui.securitycenter",
                            "com.miui.permcenter.autostart.AutoStartManagementActivity"
                        )
                    ).putExtra("extra_pkgname", packageName),
                    Intent().setComponent(
                        ComponentName(
                            "com.miui.securitycenter",
                            "com.miui.permcenter.autostart.AutoStartManagementActivity"
                        )
                    )
                )
            }
            "miuiOtherPermissions" -> return tryStart(
                Intent("miui.intent.action.APP_PERM_EDITOR")
                    .setClassName(
                        "com.miui.securitycenter",
                        "com.miui.permcenter.permissions.PermissionsEditorActivity"
                    )
                    .putExtra("extra_pkgname", packageName),
                Intent("miui.intent.action.APP_PERM_EDITOR")
                    .setClassName(
                        "com.miui.securitycenter",
                        "com.miui.permcenter.permissions.AppPermissionsEditorActivity"
                    )
                    .putExtra("extra_pkgname", packageName),
                Intent("miui.intent.action.APP_PERM_EDITOR")
                    .putExtra("extra_pkgname", packageName),
                appDetails
            )
            "xiaomiBattery" -> {
                if (!isXiaomiDevice()) {
                    return tryStart(
                        Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS),
                        appDetails
                    )
                }
                val appLabel = runCatching {
                    applicationInfo.loadLabel(packageManager).toString()
                }.getOrDefault(packageName)
                return tryStart(
                    Intent().setComponent(
                        ComponentName(
                            "com.miui.powerkeeper",
                            "com.miui.powerkeeper.ui.HiddenAppsConfigActivity"
                        )
                    )
                        .putExtra("package_name", packageName)
                        .putExtra("package_label", appLabel),
                    Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS),
                    appDetails
                )
            }
            "fullScreenIntent" -> if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                Intent(Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT, appUri)
            } else return false
            else -> return false
        }

        return startPermissionSettings(permissionIntent) ||
            (permissionIntent !== appDetails && startPermissionSettings(appDetails))
    }

    private fun isXiaomiDevice(): Boolean {
        val manufacturer = Build.MANUFACTURER?.lowercase() ?: ""
        val brand = Build.BRAND?.lowercase() ?: ""
        return manufacturer.contains("xiaomi") ||
            manufacturer.contains("redmi") ||
            manufacturer.contains("poco") ||
            brand.contains("xiaomi") ||
            brand.contains("redmi") ||
            brand.contains("poco")
    }

    private fun tryStart(vararg intents: Intent): Boolean {
        for (intent in intents) {
            if (startPermissionSettings(intent)) return true
        }
        return false
    }

    private fun startPermissionSettings(intent: Intent): Boolean {
        return try {
            startActivity(intent)
            true
        } catch (e: ActivityNotFoundException) {
            Log.w(TAG, "Settings activity unavailable for ${intent.action}", e)
            false
        } catch (e: SecurityException) {
            Log.w(TAG, "Settings activity inaccessible for ${intent.action}", e)
            false
        }
    }

    private fun openNativeTtsIntent(action: String, engine: String? = null): Boolean {
        return try {
            val intent = Intent(action).apply {
                if (!engine.isNullOrBlank()) setPackage(engine)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            if (intent.resolveActivity(packageManager) != null) {
                startActivity(intent)
                true
            } else {
                false
            }
        } catch (e: Exception) {
            Log.e(TAG, "Failed to open TTS intent $action: ${e.message}")
            false
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        val consumedUri = consumeNavigationUri(intent)
        consumedUri?.let { pendingNavigationUris.addLast(it) }
        super.onCreate(savedInstanceState)
        configureLockScreenFlags()
        // Flutter publishes a fresh snapshot on startup, resume and pause.
        // Do not race it with three extra publications of the old snapshot.
        Log.d(TAG, "onCreate deepLinkPresent=${consumedUri != null}")
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        return callSilenceKeyController?.dispatchKeyEvent(event) == true || super.dispatchKeyEvent(event)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)

        if (intent.data?.scheme == "notecaller" && intent.data?.host == "call") {
            configureLockScreenFlags()
        }
        val uri = consumeNavigationUri(intent) ?: return
        if (navigationReady && (uri == "notecaller://natural_note" || uri == "notecaller://quick_voice")) {
            // A warm engine may not yet be listening when Android resumes it.
            pendingQuickNote = uri
            methodChannel?.invokeMethod("quickNotePending", null)
        } else if (navigationReady && methodChannel != null) {
            methodChannel?.invokeMethod("onWidgetClicked", uri)
        } else {
            pendingNavigationUris.addLast(uri)
        }
    }

    private fun openCalendarInsert(
        title: String,
        description: String,
        beginMillis: Long,
        endMillis: Long,
        result: MethodChannel.Result
    ) {
        val intent = Intent(Intent.ACTION_INSERT).apply {
            data = CalendarContract.Events.CONTENT_URI
            putExtra(CalendarContract.Events.TITLE, title)
            putExtra(CalendarContract.Events.DESCRIPTION, description)
            putExtra(CalendarContract.EXTRA_EVENT_BEGIN_TIME, beginMillis)
            putExtra(CalendarContract.EXTRA_EVENT_END_TIME, endMillis)
        }
        if (intent.resolveActivity(packageManager) == null) {
            result.error("calendar_unavailable", "Takvim uygulaması bulunamadı.", null)
            return
        }
        pendingCalendarResult?.success(mapOf("opened" to true, "saved" to false))
        pendingCalendarResult = result
        startActivityForResult(intent, CALENDAR_INSERT_REQUEST)
    }

    @Deprecated("Deprecated in Android API, used for broad calendar app compatibility.")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == 4093) {
            val text = if (resultCode == Activity.RESULT_OK)
                data?.getStringArrayListExtra(android.speech.RecognizerIntent.EXTRA_RESULTS)?.firstOrNull() else null
            speechResult?.success(text)
            speechResult = null
            return
        }
        appUpdateController?.onActivityResult(requestCode, resultCode)
        privacyController?.onActivityResult(requestCode, resultCode)
        notificationSettingsController?.onActivityResult(requestCode, resultCode, data)
        if (requestCode == CALENDAR_INSERT_REQUEST) {
            val saved = resultCode == Activity.RESULT_OK
            pendingCalendarResult?.success(
                mapOf(
                    "opened" to true,
                    "saved" to saved,
                    "message" to if (saved) "Takvime kaydedildi." else "Takvim ekranından dönüldü."
                )
            )
            pendingCalendarResult = null
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        speechResult?.success(null)
        speechResult = null
        navigationReady = false
        methodChannel?.setMethodCallHandler(null)
        methodChannel = null
        appUpdateController?.dispose()
        appUpdateController = null
        privacyController?.dispose()
        privacyController = null
        callSilenceKeyController?.dispose()
        callSilenceKeyController = null
        notificationSettingsController?.dispose()
        notificationSettingsController = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    /** Intent'ten notecaller:// URI'ı çıkar */
    private fun extractWidgetUri(intent: Intent?): String? {
        if (intent == null) return null
        val data = intent.data
        if (data != null && data.scheme == "notecaller") {
            return data.toString()
        }
        val fallbackNoteId = intent.getStringExtra("note_id")?.trim()
        if (!fallbackNoteId.isNullOrEmpty()) {
            return "notecaller://note/$fallbackNoteId"
        }
        return null
    }

    private fun consumeNavigationUri(source: Intent?): String? {
        if (source?.getBooleanExtra(NaturalNoteWidgetProvider.EXTRA_QUICK_NOTE, false) == true) {
            source.removeExtra(NaturalNoteWidgetProvider.EXTRA_QUICK_NOTE)
            source.data = null
            return "notecaller://natural_note"
        }
        val uri = extractWidgetUri(source) ?: return null
        val target = source?.data ?: return uri
        if (target.host == "call") {
            source.data = null
            return uri
        }
        if (target.host == "quick_voice") {
            source.data = null
            return uri
        }
        if (target.host != "natural_note") return uri
        val text = source.getStringExtra(TextCaptureActivity.EXTRA_CAPTURE_TEXT) ?: return uri
        source.removeExtra(TextCaptureActivity.EXTRA_CAPTURE_TEXT)
        source.data = null
        return target.buildUpon().appendQueryParameter("text", text).build().toString()
    }

    override fun onStop() {
        super.onStop()
        HomeNoteWidgetProvider.flushIfDirtyOnAppBackground(applicationContext)
    }

    override fun onAttachedToWindow() {
        super.onAttachedToWindow()
        configureLockScreenFlags()
    }

    private fun configureLockScreenFlags() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
            val keyguardManager =
                getSystemService(Context.KEYGUARD_SERVICE) as KeyguardManager
            keyguardManager.requestDismissKeyguard(this, null)
        } else {
            @Suppress("DEPRECATION")
            window.addFlags(
                WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                        WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON or
                        WindowManager.LayoutParams.FLAG_DISMISS_KEYGUARD or
                        WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
            )
        }
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        window.addFlags(WindowManager.LayoutParams.FLAG_ALLOW_LOCK_WHILE_SCREEN_ON)
    }
}
