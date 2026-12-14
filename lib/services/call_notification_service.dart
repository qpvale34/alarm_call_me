import 'package:clock_analog/core/logger.dart';
import 'package:clock_analog/model/note_model.dart';
import 'package:clock_analog/utils/localization_utils.dart';
import 'package:flutter/services.dart';

class CallNotificationAction {
  final String action;
  final String noteId;
  final int alarmId;

  const CallNotificationAction({
    required this.action,
    required this.noteId,
    required this.alarmId,
  });

  bool get isAnswer => action == CallNotificationService.actionAnswer;
  bool get isDecline => action == CallNotificationService.actionDecline;
}

class CallNotificationService {
  static const String actionAnswer = 'answer';
  static const String actionDecline = 'decline';
  static const String actionOpen = 'open';
  static const MethodChannel _channel =
      MethodChannel('com.notecaller.app/call_notifications');

  /// Removes any notification left by the pre-single-owner implementation.
  ///
  /// The audible alarm foreground-service notification owns [alarmId] and
  /// must be removed by Alarm.stop rather than from this presentation channel.
  static Future<void> cleanupLegacyForAlarm(int alarmId) async {
    try {
      await _channel.invokeMethod<void>('cleanupLegacyIncomingCall', {
        'alarmId': alarmId,
      });
    } catch (e) {
      AppLogger.log('Native call notification cancel failed: $e');
    }
  }

  /// Quietly refreshes the same foreground notification ID after Flutter's
  /// full-screen call UI is visible. It does not create a second call card.
  static Future<void> markCallUiVisible({
    required NoteModel note,
    required int alarmId,
    required bool snoozed,
  }) async {
    try {
      await _channel.invokeMethod<void>('setCallUiVisible', {
        'noteId': note.id,
        'alarmId': alarmId,
        'callerName': snoozed
            ? '${note.contactName} ${trOrFallback('call.snoozedSuffix', '(Ertelendi)')}'
            : note.contactName,
        'body': note.title,
        'contactImagePath': note.callerNotificationImagePath,
        'snoozed': snoozed,
      });
    } catch (e) {
      AppLogger.log('Foreground call notification quiet-update failed: $e');
    }
  }

  static Future<bool> canUseFullScreenIntent() async {
    try {
      return await _channel.invokeMethod<bool>('canUseFullScreenIntent') ??
          true;
    } catch (e) {
      AppLogger.log('Full-screen intent check failed: $e');
      return true;
    }
  }

  static Future<void> openFullScreenIntentSettings() async {
    try {
      await _channel.invokeMethod<void>('openFullScreenIntentSettings');
    } catch (e) {
      AppLogger.log('Full-screen intent settings open failed: $e');
    }
  }

  static int notificationIdForAlarm(int alarmId) {
    return alarmId;
  }

  static CallNotificationAction? fromActionUri(Uri uri) {
    if (uri.scheme != 'notecaller' || uri.host != 'call') {
      return null;
    }

    final action = uri.pathSegments.isNotEmpty ? uri.pathSegments.first : '';
    if (action != actionOpen &&
        action != actionAnswer &&
        action != actionDecline) {
      return null;
    }

    final noteId = uri.queryParameters['noteId'];
    final alarmId = int.tryParse(uri.queryParameters['alarmId'] ?? '');
    if (noteId == null || noteId.isEmpty || alarmId == null) {
      return null;
    }

    return CallNotificationAction(
      action: action,
      noteId: noteId,
      alarmId: alarmId,
    );
  }

  static Uri buildActionUri({
    required String action,
    required String noteId,
    required int alarmId,
  }) {
    return Uri(
      scheme: 'notecaller',
      host: 'call',
      pathSegments: [action],
      queryParameters: {
        'noteId': noteId,
        'alarmId': alarmId.toString(),
      },
    );
  }
}
