import 'package:flutter/foundation.dart';
import 'package:clock_analog/core/logger.dart';
import 'package:safe_device/safe_device.dart';

/// Security guard for runtime device integrity checks.
/// Uses safe_device package for root/jailbreak and emulator detection.
class SecurityGuard {
  /// Performs comprehensive device security check.
  /// Returns [SecurityCheckResult] with detected threats.
  /// Skips checks in debug mode for development convenience.
  static Future<SecurityCheckResult> checkDeviceSecurity() async {
    // Skip security checks in debug mode
    if (kDebugMode) {
      return SecurityCheckResult.safe();
    }

    try {
      final isJailBroken = await SafeDevice.isJailBroken;
      final isRealDevice = await SafeDevice.isRealDevice;
      final isOnExternalStorage = await SafeDevice.isOnExternalStorage;
      final isDevelopmentModeEnable = await SafeDevice.isDevelopmentModeEnable;

      return SecurityCheckResult(
        isRooted: isJailBroken,
        isEmulator: !isRealDevice,
        isOnExternalStorage: isOnExternalStorage,
        isDevelopmentMode: isDevelopmentModeEnable,
      );
    } catch (e) {
      // If security check fails, assume safe to avoid blocking legitimate users
      AppLogger.error('SecurityGuard check failed: $e');
      return SecurityCheckResult.safe();
    }
  }

  /// Quick check if device is safe for sensitive operations.
  static Future<bool> isDeviceSafe() async {
    final result = await checkDeviceSecurity();
    return result.isSafe;
  }
}

/// Result of security check containing detected threats.
class SecurityCheckResult {
  final bool isRooted;
  final bool isEmulator;
  final bool isOnExternalStorage;
  final bool isDevelopmentMode;

  const SecurityCheckResult({
    this.isRooted = false,
    this.isEmulator = false,
    this.isOnExternalStorage = false,
    this.isDevelopmentMode = false,
  });

  /// Safe result indicating no threats detected.
  factory SecurityCheckResult.safe() => const SecurityCheckResult();

  /// Returns true if device passes all critical security checks.
  /// Note: Emulator detection is not considered a critical threat
  /// as many developers use emulators for testing.
  bool get isSafe => !isRooted;

  /// Returns true if any security threat is detected.
  bool get hasThreat => !isSafe;

  /// Returns list of detected threat descriptions.
  List<String> get threats {
    final list = <String>[];
    if (isRooted) list.add('Cihaz rootlu veya jailbreakli');
    if (isOnExternalStorage) list.add('Uygulama harici depolamada');
    if (isEmulator) list.add('Emulator tespit edildi');
    if (isDevelopmentMode) list.add('Gelistirici modu acik');
    return list;
  }

  /// Returns threat level: 0 = safe, 1 = warning, 2+ = critical
  int get threatLevel {
    int level = 0;
    if (isEmulator) level += 1;
    if (isDevelopmentMode) level += 1;
    if (isRooted) level += 3;
    if (isOnExternalStorage) level += 1;
    return level;
  }

  @override
  String toString() =>
      'SecurityCheckResult(isSafe: $isSafe, threats: $threats)';
}
