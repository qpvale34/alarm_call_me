import 'dart:async';
import 'dart:convert';

import 'package:alarm/model/alarm_settings.dart';
import 'package:alarm/utils/extensions.dart';
import 'package:flutter_fgbg/flutter_fgbg.dart';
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

  /// Saves alarm info in local storage so we can restore it later
  /// in the case app is terminated.
  static Future<void> saveAlarm(AlarmSettings alarmSettings) async {
    await _waitUntilInitialized();
    final key = '$prefix${alarmSettings.id}';
    final value = json.encode(alarmSettings.toJson());
    _scheduleEntries[key] = _ScheduleEntry(value, alarmSettings);
    await _prefs.setString(key, value);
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
        final raw = _prefs.getString(key);
        if (raw != null) {
          alarms.add(_decodeAlarm(key, raw));
        }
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
      final value = _prefs.getString(key);
      return value != null && _scheduleEntry(key, value).id == settings.id
          ? [settings.id]
          : [];
    }

    final conflicts = <int>[];
    for (final key in _prefs.getKeys()) {
      if (!key.startsWith(prefix)) continue;
      final entry = _scheduleEntry(key, _prefs.getString(key)!);
      if (entry.id == settings.id ||
          (!entry.notificationOnly &&
              entry.dateTime.isSameSecond(settings.dateTime))) {
        conflicts.add(entry.id);
      }
    }
    return conflicts;
  }

  static _ScheduleEntry _scheduleEntry(String key, String value) {
    final cached = _scheduleEntries[key];
    if (cached != null && cached.value == value) return cached;
    _decodeAlarm(key, value);
    return _scheduleEntries[key]!;
  }

  static AlarmSettings _decodeAlarm(String key, String value) {
    final alarm =
        AlarmSettings.fromJson(json.decode(value) as Map<String, dynamic>);
    if (_scheduleEntries[key]?.value != value) {
      _scheduleEntries[key] = _ScheduleEntry(value, alarm);
    }
    return alarm;
  }

  /// Reads the single settings record used by a native ring or call action.
  static Future<AlarmSettings?> getSavedAlarm(int id) async {
    await _waitUntilInitialized();
    final key = '$prefix$id';
    var value = _prefs.getString(key);
    if (value == null) {
      await reload();
      value = _prefs.getString(key);
    }
    if (value == null) return null;
    final alarm = _decodeAlarm(key, value);
    return alarm.id == id ? alarm : null;
  }

  /// Dispose the fgbg subscription to avoid memory leaks.
  static void dispose() {
    _fgbgSubscription.cancel();
  }
}

class _ScheduleEntry {
  _ScheduleEntry(this.value, AlarmSettings settings)
      : id = settings.id,
        dateTime = settings.dateTime,
        notificationOnly =
            settings.notificationSettings.androidNotificationOnly;

  final String value;
  final int id;
  final DateTime dateTime;
  final bool notificationOnly;
}
