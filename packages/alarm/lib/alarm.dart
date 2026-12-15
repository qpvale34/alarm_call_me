// Ignoring deperecated member use for backwards compatibility.
// ignore_for_file: deprecated_member_use_from_same_package

import 'dart:async';

import 'package:alarm/model/alarm_settings.dart';
import 'package:alarm/service/alarm_storage.dart';
import 'package:alarm/src/alarm_trigger_api_impl.dart';
import 'package:alarm/src/android_alarm.dart';
import 'package:alarm/src/generated/platform_bindings.g.dart';
import 'package:alarm/src/ios_alarm.dart';
import 'package:alarm/utils/alarm_exception.dart';
import 'package:alarm/utils/alarm_set.dart';
import 'package:flutter/foundation.dart';
import 'package:logging/logging.dart';
import 'package:rxdart/rxdart.dart';

export 'package:alarm/model/alarm_settings.dart';
export 'package:alarm/model/notification_settings.dart';
export 'package:alarm/model/volume_settings.dart';

/// Class that handles the alarm.
class Alarm {
  /// Whether it's iOS device.
  static bool get iOS => defaultTargetPlatform == TargetPlatform.iOS;

  /// Whether it's Android device.
  static bool get android => defaultTargetPlatform == TargetPlatform.android;

  static final _log = Logger('Alarm');

  static final _scheduled = BehaviorSubject<AlarmSet>.seeded(AlarmSet.empty());

  static final _ringing = BehaviorSubject<AlarmSet>.seeded(AlarmSet.empty());

  /// Stream of the scheduled alarms.
  static ValueStream<AlarmSet> get scheduled => _scheduled.stream;

  /// Stream of the ringing alarms.
  static ValueStream<AlarmSet> get ringing => _ringing.stream;

  /// Stream of the alarm updates.
  @Deprecated('Use [scheduled] and [ringing] streams instead.')
  static final updateStream = StreamController<int>();

  /// Stream of the ringing status.
  @Deprecated('Use [scheduled] and [ringing] streams instead.')
  static final ringStream = StreamController<AlarmSettings>();

  /// Initializes Alarm services.
  ///
  /// Also calls [checkAlarm] that will reschedule alarms that were set before
  /// app termination.
  static Future<void> init() async {
    await initializeStorageAndCallbacks();
    await checkAlarm();
  }

  /// Prepares saved alarm settings and native ring events for UI consumers.
  static Future<void> initializeStorageAndCallbacks() async {
    AlarmTriggerApiImpl.ensureInitialized(
      alarmRang: alarmRang,
      alarmStopped: _alarmStopped,
    );

    await AlarmStorage.init();
  }

  /// Checks if some alarms were set on previous session.
  /// If it's the case then reschedules them.
  static Future<void> checkAlarm() async {
    final alarms = await AlarmStorage.getSavedAlarms(forceReload: true);

    if (iOS) await stopAll();

    // Pass 1: restore any live native ringing alarms before rescheduling future
    // backlog, regardless of clock skew around due time.
    final liveRingingIds = <int>{};
    for (final alarm in alarms) {
      if (!alarm.notificationSettings.androidNotificationOnly &&
          await Alarm.isRinging(alarm.id)) {
        liveRingingIds.add(alarm.id);
        _ringing.add(_ringing.value.add(alarm));
        ringStream.add(alarm);
      }
    }

    // Pass 2: reschedule remaining future alarms and stop expired idle alarms.
    for (final alarm in alarms) {
      if (liveRingingIds.contains(alarm.id)) continue;
      final now = DateTime.now();
      final call = !iOS && !alarm.notificationSettings.androidNotificationOnly;
      if (call && !alarm.dateTime.isAfter(now)) {
        // Delivery may have started after pass 1, including while Android
        // is still bringing up the foreground service.
        if (await isRinging(alarm.id)) {
          if (!_ringing.value.containsId(alarm.id)) alarmRang(alarm);
          continue;
        }
        if (now.difference(alarm.dateTime) < const Duration(minutes: 2)) {
          continue;
        }
      }
      try {
        if (alarm.dateTime.isAfter(now)) {
          if (iOS) {
            await set(alarmSettings: alarm);
          } else {
            // AlarmManager replaces matching PendingIntents atomically.
            // Never send a stop command for a startup refresh.
            final current = await AlarmStorage.getSavedAlarm(alarm.id);
            if (current == null || current.dateTime != alarm.dateTime) continue;
            if (await AndroidAlarm().setAlarm(current) &&
                !_ringing.value.containsId(current.id)) {
              _scheduled.add(_scheduled.value.add(current));
            }
          }
        } else {
          await stop(alarm.id);
        }
      } catch (error, stack) {
        _log.severe('Could not refresh alarm ${alarm.id}', error, stack);
      }
    }
  }

  /// Schedules an alarm with given [alarmSettings] with its notification.
  ///
  /// Only replace the requested ID. Never cancel a different note's alarm.
  static Future<bool> set({required AlarmSettings alarmSettings}) async {
    alarmSettingsValidation(alarmSettings);

    if (iOS && await AlarmStorage.getSavedAlarm(alarmSettings.id) != null) {
      await Alarm.stop(alarmSettings.id);
    }

    final previous = await AlarmStorage.saveAlarm(alarmSettings);
    final sameSlot = previous != null &&
        previous.dateTime.millisecondsSinceEpoch ==
            alarmSettings.dateTime.millisecondsSinceEpoch &&
        previous.notificationSettings.androidNoteId ==
            alarmSettings.notificationSettings.androidNoteId &&
        previous.notificationSettings.androidNotificationOnly ==
            alarmSettings.notificationSettings.androidNotificationOnly;

    final success = iOS
        ? await IOSAlarm().setAlarm(alarmSettings)
        : await AndroidAlarm().setAlarm(
            alarmSettings,
            preserveOnFailure: sameSlot,
          );

    if (success) {
      _scheduled.add(_scheduled.value.add(alarmSettings));
      _ringing.add(_ringing.value.remove(alarmSettings));
      updateStream.add(alarmSettings.id);
    }

    return success;
  }

  /// Validates [alarmSettings] fields.
  static void alarmSettingsValidation(AlarmSettings alarmSettings) {
    if (alarmSettings.id == 0 || alarmSettings.id == -1) {
      throw AlarmException(
        AlarmErrorCode.invalidArguments,
        message: 'Alarm id cannot be 0 or -1. Provided: ${alarmSettings.id}',
      );
    }
    if (alarmSettings.id > 2147483647) {
      throw AlarmException(
        AlarmErrorCode.invalidArguments,
        message:
            'Alarm id cannot be set larger than Int max value (2147483647). '
            'Provided: ${alarmSettings.id}',
      );
    }
    if (alarmSettings.id < -2147483648) {
      throw AlarmException(
        AlarmErrorCode.invalidArguments,
        message:
            'Alarm id cannot be set smaller than Int min value (-2147483648). '
            'Provided: ${alarmSettings.id}',
      );
    }
  }

  /// When the app is killed, all the processes are terminated
  /// so the alarm may never ring. By default, to warn the user, a notification
  /// is shown at the moment he kills the app.
  /// This methods allows you to customize this notification content.
  ///
  /// [title] default value is `Your alarm may not ring`
  ///
  /// [body] default value is `You killed the app.
  /// Please reopen so your alarm can ring.`
  static Future<void> setWarningNotificationOnKill(
    String title,
    String body,
  ) async {
    if (iOS) await IOSAlarm().setWarningNotificationOnKill(title, body);
    if (android) await AndroidAlarm().setWarningNotificationOnKill(title, body);
  }

  /// Stops alarm.
  static Future<bool> stop(int id) async {
    await AlarmStorage.unsaveAlarm(id);
    updateStream.add(id);

    final success = iOS
        ? await IOSAlarm().stopAlarm(id)
        : await AndroidAlarm().stopAlarm(id);

    if (success) {
      _scheduled.add(_scheduled.value.removeById(id));
      _ringing.add(_ringing.value.removeById(id));
    }

    return success;
  }

  /// Stops all the alarms.
  static Future<void> stopAll() async {
    final alarms = await getAlarms();

    iOS ? await IOSAlarm().stopAll() : await AndroidAlarm().stopAll();

    await AlarmStorage.unsaveAll();

    for (final alarm in alarms) {
      updateStream.add(alarm.id);
    }

    _scheduled.add(AlarmSet.empty());
    _ringing.add(AlarmSet.empty());
  }

  /// Whether the alarm is ringing.
  ///
  /// If no `id` is provided, it checks if any alarm is ringing.
  /// If an `id` is provided, it checks if the specific alarm with that `id`
  /// is ringing.
  static Future<bool> isRinging([int? id]) async {
    final isRinging = iOS
        ? await IOSAlarm().isRinging(id)
        : await AndroidAlarm().isRinging(id);

    // Defensive programming: check if the stream status matches the platform
    // reported status.
    if (id != null) {
      final alarm = await getAlarm(id);
      if (alarm == null) {
        if (_scheduled.value.containsId(id)) {
          _log.severe('Alarm with id $id was not found but was '
              'ringing=$isRinging and marked as scheduled.');
        }
        if (_ringing.value.containsId(id)) {
          _log.severe('Alarm with id $id was not found but was '
              'ringing=$isRinging and marked as ringing.');
        }
      } else {
        if (isRinging != _ringing.value.contains(alarm)) {
          _log.severe('Alarm with id $id is ringing=$isRinging but was '
              'not marked as such.');
        }
      }
    }

    return isRinging;
  }

  /// Whether an alarm is set.
  static Future<bool> hasAlarm() => AlarmStorage.hasAlarm();

  /// Returns alarm by given id. Returns null if not found.
  static Future<AlarmSettings?> getAlarm(int id) async {
    final alarm = await AlarmStorage.getSavedAlarm(id);
    if (alarm == null) _log.warning('Alarm with id $id not found.');
    return alarm;
  }

  /// Returns all the alarms.
  static Future<List<AlarmSettings>> getAlarms() =>
      AlarmStorage.getSavedAlarms();

  /// PRIVATE: Called by the native platform when the alarm rings.
  static void alarmRang(AlarmSettings alarm) {
    _scheduled.add(_scheduled.value.remove(alarm));
    _ringing.add(_ringing.value.add(alarm));
    ringStream.add(alarm);
  }

  static Future<void> _alarmStopped(int alarmId) async {
    // Incase the alarm was stopped via the platform (e.g. notification action),
    // we need to make sure it is deleted from storage.
    await AlarmStorage.unsaveAlarm(alarmId);

    _scheduled.add(_scheduled.value.removeById(alarmId));
    _ringing.add(_ringing.value.removeById(alarmId));

    updateStream.add(alarmId);
  }
}
