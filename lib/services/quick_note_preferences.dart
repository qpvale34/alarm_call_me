import 'package:clock_analog/utils/chrono_turkish_parser.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class QuickNotePreferences {
  static const storageKey = 'quick_note_default_time_minutes';
  static const morningStorageKey = 'quick_note_morning_time_minutes';
  static const eveningStorageKey = 'quick_note_evening_time_minutes';

  static const morningInitialTime = TimeOfDay(hour: 10, minute: 0);
  static const eveningInitialTime = TimeOfDay(hour: 22, minute: 0);

  static final initialTime = TimeOfDay(
    hour: ChronoTurkishParser.initialDefaultTime.$1,
    minute: ChronoTurkishParser.initialDefaultTime.$2,
  );

  static Future<TimeOfDay> load() => _load(storageKey, initialTime);

  static Future<bool> save(TimeOfDay time) => _save(storageKey, time);

  static Future<TimeOfDay> loadMorning() =>
      _load(morningStorageKey, morningInitialTime);

  static Future<TimeOfDay> loadEvening() =>
      _load(eveningStorageKey, eveningInitialTime);

  static Future<bool> saveMorning(TimeOfDay time) =>
      _save(morningStorageKey, time);

  static Future<bool> saveEvening(TimeOfDay time) =>
      _save(eveningStorageKey, time);

  static Future<TimeOfDay> _load(String key, TimeOfDay fallback) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final value = prefs.getInt(key);
      if (value != null && value >= 0 && value < 24 * 60) {
        return TimeOfDay(hour: value ~/ 60, minute: value % 60);
      }
    } catch (_) {
      // Keep the built-in preset when storage fails.
    }
    return fallback;
  }

  static Future<bool> _save(String key, TimeOfDay time) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return await prefs.setInt(key, time.hour * 60 + time.minute);
    } catch (_) {
      return false;
    }
  }
}
