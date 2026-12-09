import 'package:flutter/foundation.dart';

/// App-wide logger utility
class AppLogger {
  /// Only prints when the app is in debug mode
  static void log(String message) {
    if (kDebugMode) {
      debugPrint(message);
    }
  }

  /// Logs errors
  static void error(String message, [dynamic error, StackTrace? stackTrace]) {
    if (kDebugMode) {
      debugPrint('❌ ERROR: $message');
      if (error != null) debugPrint(error.toString());
      if (stackTrace != null) debugPrint(stackTrace.toString());
    }
  }
}
