import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class QuickVoicePreferences {
  static const storageKey = 'quick_voice_daily_time_minutes';
  static const initialTime = TimeOfDay(hour: 22, minute: 0);
  static Future<TimeOfDay> load() async {
    try {
      final v = (await SharedPreferences.getInstance()).getInt(storageKey);
      if (v != null && v >= 0 && v < 1440) {
        return TimeOfDay(hour: v ~/ 60, minute: v % 60);
      }
    } catch (_) {}
    return initialTime;
  }

  static Future<bool> save(TimeOfDay time) async {
    try {
      return await (await SharedPreferences.getInstance())
          .setInt(storageKey, time.hour * 60 + time.minute);
    } catch (_) {
      return false;
    }
  }
}
