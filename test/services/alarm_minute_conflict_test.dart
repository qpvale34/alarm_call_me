import 'package:clock_analog/model/note_model.dart';
import 'package:clock_analog/services/alarm_minute_conflict.dart';
import 'package:clock_analog/utils/repeat_utils.dart';
import 'package:flutter_test/flutter_test.dart';

NoteModel _note({
  required String id,
  required DateTime alarmTime,
  bool isEnabled = true,
  NoteDeliveryMode deliveryMode = NoteDeliveryMode.call,
  List<int>? repeatDays,
  int? monthlyDay,
  DateTime? snoozeUntil,
}) {
  return NoteModel(
    id: id,
    title: 'Note $id',
    contactId: 'c1',
    contactName: 'Contact',
    alarmId: id.hashCode,
    alarmTime: alarmTime,
    isEnabled: isEnabled,
    deliveryMode: deliveryMode,
    repeatDays: repeatDays,
    monthlyDay: monthlyDay,
    snoozeUntil: snoozeUntil,
  );
}

void main() {
  final now = DateTime(2026, 4, 10, 8, 0);

  test(
      'repairs existing overlaps in creation order, without touching live calls',
      () {
    final time = now.add(const Duration(hours: 4));
    final first = _note(id: 'first', alarmTime: time.copyWith(second: 59))
        .copyWith(createdAt: now);
    final later = _note(id: 'later', alarmTime: time)
        .copyWith(createdAt: now.add(const Duration(seconds: 1)));
    final third = later.copyWith(id: 'third');
    final notes = [
      later,
      third,
      first,
      _note(id: 'tomorrow', alarmTime: time.add(const Duration(days: 1)))
    ];
    final repairs = existingAlarmFallbacks(notes, now: now);
    expect(repairs.map((n) => n.id), unorderedEquals(['later', 'third']));
    expect(
        repairs.every((n) => n.deliveryMode == NoteDeliveryMode.notification),
        isTrue);
    expect(existingAlarmFallbacks([first, ...repairs], now: now), isEmpty);
    expect(
        existingAlarmFallbacks([later, first],
            now: now, ringingNoteIds: {'later'}).single.id,
        'first');
  });

  test(
      'a snooze delivered as a notification does not reserve another call slot',
      () {
    final time = now.add(const Duration(minutes: 10));
    final other = _note(id: 'other', alarmTime: now, snoozeUntil: time)
        .copyWith(snoozeAsNotification: true);
    expect(
        hasAlarmMinuteConflict(_note(id: 'new', alarmTime: time), [other],
            now: now),
        isFalse);
  });

  group('hasAlarmMinuteConflict', () {
    test('detects same local date-hour-minute regardless of seconds', () {
      final candidate = _note(
        id: 'cand',
        alarmTime: DateTime(2026, 4, 15, 9, 30, 45),
      );
      final other = _note(
        id: 'other',
        alarmTime: DateTime(2026, 4, 15, 9, 30, 12),
      );

      expect(
        hasAlarmMinuteConflict(candidate, [other], now: now),
        isTrue,
      );
    });

    test('allows different minute or different date', () {
      final candidate = _note(
        id: 'cand',
        alarmTime: DateTime(2026, 4, 15, 9, 30),
      );
      final diffMinute = _note(
        id: 'm1',
        alarmTime: DateTime(2026, 4, 15, 9, 31),
      );
      final diffDate = _note(
        id: 'd1',
        alarmTime: DateTime(2026, 4, 16, 9, 30),
      );

      expect(
        hasAlarmMinuteConflict(candidate, [diffMinute, diffDate], now: now),
        isFalse,
      );
    });

    test('checks enabled call alarms only', () {
      final candidate = _note(
        id: 'cand',
        alarmTime: DateTime(2026, 4, 15, 9, 30),
      );
      final disabledOther = _note(
        id: 'dis',
        alarmTime: DateTime(2026, 4, 15, 9, 30),
        isEnabled: false,
      );
      final notificationOther = _note(
        id: 'notif',
        alarmTime: DateTime(2026, 4, 15, 9, 30),
        deliveryMode: NoteDeliveryMode.notification,
      );

      expect(
        hasAlarmMinuteConflict(
          candidate,
          [disabledOther, notificationOther],
          now: now,
        ),
        isFalse,
      );

      final disabledCandidate = _note(
        id: 'cand2',
        alarmTime: DateTime(2026, 4, 15, 9, 30),
        isEnabled: false,
      );
      final enabledOther = _note(
        id: 'en',
        alarmTime: DateTime(2026, 4, 15, 9, 30),
      );

      expect(
        hasAlarmMinuteConflict(disabledCandidate, [enabledOther], now: now),
        isFalse,
      );
    });

    test('excludes self id', () {
      final candidate = _note(
        id: 'same-id',
        alarmTime: DateTime(2026, 4, 15, 9, 30),
      );
      final sameIdOther = _note(
        id: 'same-id',
        alarmTime: DateTime(2026, 4, 15, 9, 30),
      );

      expect(
        hasAlarmMinuteConflict(candidate, [sameIdOther], now: now),
        isFalse,
      );
    });

    test('detects conflict with daily recurring alarm', () {
      final candidate = _note(
        id: 'cand',
        alarmTime: DateTime(2026, 4, 15, 7, 15),
      );
      final dailyOther = _note(
        id: 'daily',
        alarmTime: DateTime(2026, 4, 1, 7, 15),
        repeatDays: [-1],
      );

      expect(
        hasAlarmMinuteConflict(candidate, [dailyOther], now: now),
        isTrue,
      );
    });

    test('detects conflict with weekly recurring alarm on matching weekday',
        () {
      // 2026-04-13 is Monday (weekday 1 -> 0=Mon..6=Sun => 0)
      final mondayCandidate = _note(
        id: 'cand-mon',
        alarmTime: DateTime(2026, 4, 13, 10, 0),
      );
      // 2026-04-14 is Tuesday
      final tuesdayCandidate = _note(
        id: 'cand-tue',
        alarmTime: DateTime(2026, 4, 14, 10, 0),
      );
      final weeklyMonday = _note(
        id: 'weekly-mon',
        alarmTime: DateTime(2026, 4, 6, 10, 0),
        repeatDays: [0],
      );

      expect(
        hasAlarmMinuteConflict(mondayCandidate, [weeklyMonday], now: now),
        isTrue,
      );
      expect(
        hasAlarmMinuteConflict(tuesdayCandidate, [weeklyMonday], now: now),
        isFalse,
      );
    });

    test('detects conflict with monthly alarm including month end clamp', () {
      // April has 30 days; monthlyDay: 31 clamps to April 30
      final april30Candidate = _note(
        id: 'cand-apr30',
        alarmTime: DateTime(2026, 4, 30, 14, 45),
      );
      final monthly31 = _note(
        id: 'monthly-31',
        alarmTime: DateTime(2026, 3, 31, 14, 45),
        repeatDays: const [RepeatUtils.monthlySentinel],
        monthlyDay: 31,
      );

      expect(
        hasAlarmMinuteConflict(april30Candidate, [monthly31], now: now),
        isTrue,
      );
      final april29 = april30Candidate.copyWith(
        alarmTime: DateTime(2026, 4, 29, 14, 45),
      );
      expect(hasAlarmMinuteConflict(april29, [monthly31], now: now), isFalse);
    });

    test('detects conflict between existing snooze and new call', () {
      final candidate = _note(
        id: 'cand',
        alarmTime: DateTime(2026, 4, 10, 8, 15, 0),
      );
      final snoozedOther = _note(
        id: 'snoozed',
        alarmTime: DateTime(2026, 4, 10, 8, 0),
        snoozeUntil: DateTime(2026, 4, 10, 8, 15, 30),
      );

      expect(
        hasAlarmMinuteConflict(candidate, [snoozedOther], now: now),
        isTrue,
      );
    });

    test('snoozeOnly checks new snooze against regular call', () {
      final candidateWithSnooze = _note(
        id: 'cand',
        alarmTime: DateTime(2026, 4, 10, 8, 0),
        snoozeUntil: DateTime(2026, 4, 10, 8, 20, 40),
      );
      final regularOther = _note(
        id: 'reg',
        alarmTime: DateTime(2026, 4, 10, 8, 20, 5),
      );

      expect(
        hasAlarmMinuteConflict(
          candidateWithSnooze,
          [regularOther],
          now: now,
          snoozeOnly: true,
        ),
        isTrue,
      );

      final candidateNoSnooze = _note(
        id: 'cand-no-snooze',
        alarmTime: DateTime(2026, 4, 10, 8, 20),
      );

      expect(
        hasAlarmMinuteConflict(
          candidateNoSnooze,
          [regularOther],
          now: now,
          snoozeOnly: true,
        ),
        isFalse,
      );
    });
  });
}
