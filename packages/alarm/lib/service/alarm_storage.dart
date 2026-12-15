import 'dart:async';
import 'dart:convert';

import 'package:alarm/model/alarm_settings.dart';
import 'package:alarm/utils/extensions.dart';
import 'package:flutter_fgbg/flutter_fgbg.dart';
import 'package:logging/logging.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Class that handles the local storage of the alarm info.
class AlarmStorage {
  /// Prefix to be used in local storage to identify alarm info.
  static const prefix = '__alarm_id__';

  /// Key to be used in local storage to identify
  /// notification on app kill title.
  static const notificationOnAppKill = 'notificationOnAppKill';

  /// Key to be used in local storage to identify
  /// notification on app kill body.
  static const notificationOnAppKillTitle = 'notificationOnAppKillTitle';

  /// Key to be used in local storage to identify
  /// notification on app kill body.
  static const notificationOnAppKillBody = 'notificationOnAppKillBody';

  /// Shared preferences instance.
  static late SharedPreferences _prefs;

  /// Stream subscription to listen to foreground/background events.
  static late StreamSubscription<FGBGType> _fgbgSubscription;

  static bool _initialized = false;
  static final _log = Logger('AlarmStorage');
  static final _scheduleEntries = <String, _ScheduleEntry>{};

  /// Initializes shared preferences instance.
  static Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    _scheduleEntries.clear();

    /// Reloads the shared preferences instance in the case modifications
    /// were made in the native code, after a notification action.
    _fgbgSubscription = FGBGEvents.instance.stream.listen((event) async {
      await _prefs.reload();
      _scheduleEntries.removeWhere((key, entry) => !_prefs.containsKey(key));
    });

    _initialized = true;
  }

  /// Reloads shared preferences from the platform store so alarms saved by
  /// background isolates or native code become visible immediately.
  static Future<void> reload() async {
    await _waitUntilInitialized();
    await _prefs.reload();
    _scheduleEntries.clear();
  }

  static Future<void> _waitUntilInitialized() async {
    while (!_initialized) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }

  /// Persists the alarm for recovery and returns the slot it replaced.
  static Future<AlarmSettings?> saveAlarm(AlarmSettings alarmSettings) async {
    await _waitUntilInitialized();
    final key = '$prefix${alarmSettings.id}';
    final previous = _readAlarm(key);
    final value = json.encode(alarmSettings.toJson());
    _scheduleEntries[key] = _ScheduleEntry(value, alarmSettings);
    await _prefs.setString(key, value);
    return previous;
  }

  /// Removes alarm from local storage.
  static Future<void> unsaveAlarm(int id) async {
    await _waitUntilInitialized();
    final key = '$prefix$id';
    _scheduleEntries.remove(key);
    await _prefs.remove(key);
  }

  /// Removes all alarms from local storage.
  static Future<void> unsaveAll() async {
    await _waitUntilInitialized();

    final keys = _prefs.getKeys();
    for (final key in keys) {
      if (key.startsWith(prefix)) {
        _scheduleEntries.remove(key);
        await _prefs.remove(key);
      }
    }
  }

  /// Whether at least one alarm is set.
  static Future<bool> hasAlarm() async {
    await _waitUntilInitialized();

    final keys = _prefs.getKeys();

    for (final key in keys) {
      if (key.startsWith(prefix)) return true;
    }

    return false;
  }

  /// Returns all alarms info from local storage in the case app is terminated
  /// and we need to restore previously scheduled alarms.
  static Future<List<AlarmSettings>> getSavedAlarms({
    bool forceReload = false,
  }) async {
    if (forceReload) {
      await reload();
    } else {
      await _waitUntilInitialized();
    }

    final alarms = <AlarmSettings>[];
    final keys = _prefs.getKeys();

    for (final key in keys) {
      if (key.startsWith(prefix)) {
        final alarm = _readAlarm(key);
        if (alarm != null) alarms.add(alarm);
      }
    }

    return alarms;
  }

  /// Looks up replacements without rebuilding all saved settings for each set.
  static Future<List<int>> getConflictingAlarmIds(
      AlarmSettings settings) async {
    await _waitUntilInitialized();
    if (settings.notificationSettings.androidNotificationOnly) {
      final key = '$prefix${settings.id}';
      return _readAlarm(key) == null ? [] : [settings.id];
    }

    final conflicts = <int>[];
    for (final key in _prefs.getKeys()) {
      if (!key.startsWith(prefix)) continue;
      final entry = _readAlarm(key);
      if (entry == null) continue;
      if (entry.id == settings.id ||
          (!entry.notificationSettings.androidNotificationOnly &&
              entry.dateTime.isSameSecond(settings.dateTime))) {
        conflicts.add(entry.id);
      }
    }
    return conflicts;
  }

  // A damaged legacy record must not block lookup or repair of every other
  // alarm. Leave it on disk until that note is scheduled again.
  static AlarmSettings? _readAlarm(String key) {
    final value = _prefs.get(key);
    if (value is! String) return null;
    final cached = _scheduleEntries[key];
    if (cached != null && cached.value == value) return cached.settings;
    try {
      final alarm =
          AlarmSettings.fromJson(json.decode(value) as Map<String, dynamic>);
      if (key != '$prefix${alarm.id}') return null;
      _scheduleEntries[key] = _ScheduleEntry(value, alarm);
      return alarm;
    } on Object catch (error) {
      _log.warning('Skipping unreadable alarm ${error.runtimeType}');
      return null;
    }
  }

  /// Gets a single alarm by id.
  static Future<AlarmSettings?> getSavedAlarm(int id) async {
    await _waitUntilInitialized();
    final key = '$prefix$id';
    if (!_prefs.containsKey(key)) await reload();
    return _readAlarm(key);
  }

  /// Dispose the fgbg subscription to avoid memory leaks.
  static void dispose() {
    _fgbgSubscription.cancel();
  }
}

class _ScheduleEntry {
  const _ScheduleEntry(this.value, this.settings);
  final String value;
  final AlarmSettings settings;
}
