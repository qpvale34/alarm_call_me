import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:clock_analog/core/logger.dart';
import 'package:clock_analog/services/call_notification_service.dart';
import 'package:permission_handler/permission_handler.dart';

enum ReminderCallChannelStatus { notCreated, blocked, reduced, enabled }

/// Service to manage all required permissions for the app
class PermissionService {
  static const _settingsChannel =
      MethodChannel('com.notecaller.app/permission_settings');
  static final PermissionService _instance = PermissionService._internal();
  factory PermissionService() => _instance;
  PermissionService._internal();

  @visibleForTesting
  static bool? debugIsAndroidOverride;

  static bool get _isAndroid => debugIsAndroidOverride ?? Platform.isAndroid;

  /// Opens the system controls for granting or revoking a permission.
  Future<bool> openPermissionSettings(String permissionKey) async {
    if (!_isAndroid) return openAppSettings();
    return await _settingsChannel.invokeMethod<bool>(
          'openPermissionSettings',
          permissionKey,
        ) ??
        false;
  }

  Future<ReminderCallChannelStatus?> getReminderCallChannelStatus() async {
    if (!_isAndroid) return null;
    try {
      final status = await _settingsChannel.invokeMethod<String>(
        'getReminderCallChannelStatus',
      );
      return switch (status) {
        'notCreated' => ReminderCallChannelStatus.notCreated,
        'blocked' => ReminderCallChannelStatus.blocked,
        'reduced' => ReminderCallChannelStatus.reduced,
        'enabled' => ReminderCallChannelStatus.enabled,
        _ => null,
      };
    } on PlatformException catch (error) {
      AppLogger.log(
          'Could not read reminder call notification channel: $error');
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  /// Check if all critical permissions are granted
  Future<bool> areAllPermissionsGranted() async {
    final microphone = await Permission.microphone.isGranted;
    final notification = await Permission.notification.isGranted;
    final exactAlarm = await Permission.scheduleExactAlarm.isGranted;
    // Check Full Screen Intent logic
    final fullScreenIntent = await isFullScreenIntentGranted();
    final batteryOptimization = await isBatteryOptimizationDisabled();

    return microphone &&
        notification &&
        exactAlarm &&
        fullScreenIntent &&
        batteryOptimization;
  }

  /// Request microphone permission for voice notes
  Future<bool> requestMicrophonePermission() async {
    final status = await Permission.microphone.request();
    return status.isGranted;
  }

  /// Request notification permission
  Future<bool> requestNotificationPermission() async {
    final status = await Permission.notification.request();
    return status.isGranted;
  }

  /// Request exact alarm permission (Android 12+)
  Future<bool> requestExactAlarmPermission() async {
    final status = await Permission.scheduleExactAlarm.request();
    return status.isGranted;
  }

  /// Open Android battery optimization settings screen (no manifest permission).
  Future<bool> requestBatteryOptimizationExemption() async {
    if (!_isAndroid) return true;
    if (await isBatteryOptimizationDisabled()) return true;
    await openPermissionSettings('batteryOptimization');
    return isBatteryOptimizationDisabled();
  }

  /// Check battery optimization status via native PowerManager without REQUEST_IGNORE_BATTERY_OPTIMIZATIONS.
  Future<bool> isBatteryOptimizationDisabled() async {
    if (!_isAndroid) return true;
    try {
      return await _settingsChannel
              .invokeMethod<bool>('isBatteryOptimizationDisabled') ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// Open auto-start settings for OEM devices (Xiaomi, Samsung, Huawei, Oppo)
  /// This is required for full-screen alarm to work on these devices
  Future<void> openAutoStartSettings() async {
    if (Platform.isAndroid) {
      try {
        final opened = await openPermissionSettings('autostart');
        if (opened) {
          AppLogger.log('✅ [PermissionService] Auto-start settings opened');
          return;
        }
      } catch (e) {
        AppLogger.log('⚠️ [PermissionService] Auto-start settings failed: $e');
      }
      try {
        await openPermissionSettings('appDetails');
      } catch (e) {
        AppLogger.log('⚠️ [PermissionService] Auto-start not available: $e');
      }
    }
  }

  /// Request full screen intent permission (Android 14+)
  /// This is required for full-screen alarm/call display on Android 14+
  Future<void> requestFullScreenIntentPermission() async {
    if (!Platform.isAndroid) {
      return;
    }

    final granted = await isFullScreenIntentGranted();
    if (!granted) {
      await CallNotificationService.openFullScreenIntentSettings();
    }
  }

  /// Request storage permission for media
  Future<bool> requestStoragePermission() async {
    if (Platform.isAndroid) {
      final status = await Permission.storage.request();
      return status.isGranted;
    }
    return true;
  }

  /// Request camera permission (optional, for taking photos)
  Future<bool> requestCameraPermission() async {
    final status = await Permission.camera.request();
    return status.isGranted;
  }

  /// Get permission status map for UI display
  Future<Map<String, bool>> getPermissionStatuses() async {
    return {
      'microphone': await Permission.microphone.isGranted,
      'notification': await Permission.notification.isGranted,
      'exactAlarm': await Permission.scheduleExactAlarm.isGranted,
      'batteryOptimization': await isBatteryOptimizationDisabled(),
      'camera': await Permission.camera.isGranted,
      'fullScreenIntent': await isFullScreenIntentGranted(),
    };
  }

  /// Request all essential permissions at once
  Future<Map<String, bool>> requestAllPermissions() async {
    await requestNotificationPermission();
    await requestMicrophonePermission();
    await requestExactAlarmPermission();
    await requestBatteryOptimizationExemption();

    return await getPermissionStatuses();
  }

  /// Show permission rationale dialog
  static Future<bool> showPermissionRationale(
    BuildContext context, {
    required String title,
    required String message,
    required VoidCallback onGrantPressed,
  }) async {
    return await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (context) => AlertDialog(
            title: Text(title),
            content: Text(message),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Daha Sonra'),
              ),
              ElevatedButton(
                onPressed: () {
                  Navigator.pop(context, true);
                  onGrantPressed();
                },
                child: const Text('İzin Ver'),
              ),
            ],
          ),
        ) ??
        false;
  }

  /// Check if full screen intent permission is granted
  /// This requires checking Android version first, as the API exists only on newer Androids (14+)
  Future<bool> isFullScreenIntentGranted() async {
    if (!Platform.isAndroid) {
      return true;
    }
    return CallNotificationService.canUseFullScreenIntent();
  }
}
