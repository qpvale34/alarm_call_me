import 'package:clock_analog/model/note_model.dart';
import 'package:clock_analog/utils/note_schedule_edit_policy.dart';
import 'package:clock_analog/utils/repeat_utils.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 12, 10, 12);
  final original = NoteModel(
      id: 'past',
      title: 'Imported',
      contactId: 'a',
      contactName: 'A',
      alarmTime: now.subtract(const Duration(days: 1)),
      alarmId: 1,
      isEnabled: false);

  test('content-only edits keep imported and paused future notes disabled', () {
    for (final note in [
      original,
      original.copyWith(alarmTime: now.add(const Duration(days: 1)))
    ]) {
      expect(shouldEnableEditedNote(note, alarmTime: note.alarmTime, now: now),
          isFalse);
    }
  });
  test('explicit future schedule reactivates a disabled note', () {
    expect(
        shouldEnableEditedNote(original,
            alarmTime: now.add(const Duration(hours: 1)), now: now),
        isTrue);
    expect(shouldEnableEditedNote(original, alarmTime: now, now: now), isFalse);
    expect(
        shouldEnableEditedNote(original,
            alarmTime: now.subtract(const Duration(hours: 1)), now: now),
        isFalse);
  });
  test('explicit repeat has a future occurrence; unchanged repeat stays paused',
      () {
    expect(
        shouldEnableEditedNote(original,
            alarmTime: original.alarmTime,
            repeatDays: [RepeatUtils.dailySentinel],
            now: now),
        isTrue);
    final recurring = original.copyWith(repeatDays: [3, 1]);
    expect(
        shouldEnableEditedNote(recurring,
            alarmTime: recurring.alarmTime, repeatDays: [1, 3, 1], now: now),
        isFalse);
  });
  test('legacy monthly fallback day does not reactivate on a content edit', () {
    final monthly =
        original.copyWith(repeatDays: [RepeatUtils.monthlySentinel]);
    expect(
        shouldEnableEditedNote(monthly,
            alarmTime: monthly.alarmTime,
            repeatDays: monthly.repeatDays,
            monthlyDay: monthly.alarmTime.day,
            now: now),
        isFalse);
  });
  test('active reminders stay active when edited', () {
    expect(
        shouldEnableEditedNote(original.copyWith(isEnabled: true),
            alarmTime: original.alarmTime, now: now),
        isTrue);
  });
}
