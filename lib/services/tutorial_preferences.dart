import 'package:shared_preferences/shared_preferences.dart';

/// Persists completed tutorial lesson IDs locally in [SharedPreferences].
class TutorialPreferences {
  static const String _completedKey = 'tutorial_completed_lessons_v1';

  final Future<SharedPreferences> Function() _prefsProvider;

  TutorialPreferences({Future<SharedPreferences> Function()? prefsProvider})
      : _prefsProvider = prefsProvider ?? SharedPreferences.getInstance;

  Future<Set<String>> loadCompletedLessons() async {
    final prefs = await _prefsProvider();
    final list = prefs.getStringList(_completedKey) ?? const <String>[];
    return list.toSet();
  }

  Future<void> markCompleted(String lessonId) => setCompleted(lessonId, true);

  Future<void> setCompleted(String lessonId, bool done) async {
    final prefs = await _prefsProvider();
    final current =
        (prefs.getStringList(_completedKey) ?? const <String>[]).toSet();
    if (done) {
      current.add(lessonId);
    } else {
      current.remove(lessonId);
    }
    final sorted = current.toList()..sort();
    await prefs.setStringList(_completedKey, sorted);
  }

  Future<void> resetProgress() async {
    final prefs = await _prefsProvider();
    await prefs.remove(_completedKey);
  }
}
