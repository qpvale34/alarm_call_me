import 'package:clock_analog/services/quick_voice_preferences.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test('defaults to 22:00', () async {
    expect(
        await QuickVoicePreferences.load(), QuickVoicePreferences.initialTime);
    expect(QuickVoicePreferences.initialTime,
        const TimeOfDay(hour: 22, minute: 0));
  });
  test('persists selected time', () async {
    const time = TimeOfDay(hour: 7, minute: 45);
    expect(await QuickVoicePreferences.save(time), isTrue);
    expect(await QuickVoicePreferences.load(), time);
  });
}
