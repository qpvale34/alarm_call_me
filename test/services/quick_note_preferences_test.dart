import 'package:clock_analog/services/quick_note_preferences.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('preset times persist and reload independently', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});

    expect(
        await QuickNotePreferences.saveMorning(
            const TimeOfDay(hour: 9, minute: 15)),
        isTrue);
    expect(
        await QuickNotePreferences.saveEvening(
            const TimeOfDay(hour: 21, minute: 45)),
        isTrue);

    // Re-fetches the SharedPreferences instance, matching a settings page reopen.
    final morning = await QuickNotePreferences.loadMorning();
    final evening = await QuickNotePreferences.loadEvening();
    expect(morning, const TimeOfDay(hour: 9, minute: 15));
    expect(evening, const TimeOfDay(hour: 21, minute: 45));
  });
}
