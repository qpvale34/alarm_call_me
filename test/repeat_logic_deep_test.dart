import 'package:clock_analog/utils/repeat_utils.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Repeat Logic Deep Verification', () {
    test('Daily repeat today is passed -> next is tomorrow', () {
      final alarmTime = DateTime(2026, 1, 1, 10, 0); // 10:00 morning
      final now = DateTime(2026, 4, 8, 10, 30); // 10:30 morning today

      final next = RepeatUtils.nextDailyOccurrence(alarmTime, now: now);
      expect(next, DateTime(2026, 4, 9, 10, 0));
    });

    test('Daily repeat today is in the future -> next is today', () {
      final alarmTime = DateTime(2026, 1, 1, 10, 0);
      final now = DateTime(2026, 4, 8, 9, 59);

      final next = RepeatUtils.nextDailyOccurrence(alarmTime, now: now);
      expect(next, DateTime(2026, 4, 8, 10, 0));
    });

    test(
        'Weekly repeat - today is Wednesday (2), repeat is Wed, passed -> next is next Wed',
        () {
      final alarmTime = DateTime(2026, 1, 1, 10, 0);
      final now = DateTime(2026, 4, 8, 10, 30); // Wednesday
      expect(now.weekday, 3); // Dart weekday: 1=Mon, 3=Wed

      final next =
          RepeatUtils.nextOccurrence(alarmTime, [2], now: now); // Index 2 = Wed
      expect(next, DateTime(2026, 4, 15, 10, 0));
    });

    test('Weekly repeat - today is Wed, repeat is Fri (4) -> next is this Fri',
        () {
      final alarmTime = DateTime(2026, 1, 1, 10, 0);
      final now = DateTime(2026, 4, 8, 10, 30); // Wednesday

      final next =
          RepeatUtils.nextOccurrence(alarmTime, [4], now: now); // Index 4 = Fri
      expect(next, DateTime(2026, 4, 10, 10, 0));
    });

    test('Weekly repeat - multiple days (Tue, Thu) -> picks earliest next', () {
      final alarmTime = DateTime(2026, 1, 1, 10, 0);
      final now = DateTime(2026, 4, 8, 10, 30); // Wednesday

      final next =
          RepeatUtils.nextOccurrence(alarmTime, [1, 3], now: now); // Tue, Thu
      expect(next, DateTime(2026, 4, 9, 10, 0)); // Thursday
    });

    test('Month-end and leap-year rollover preserves exact wall-clock hour',
        () {
      final alarmTime = DateTime(2028, 1, 1, 23, 59);
      // 2028 is a leap year (Feb has 29 days)
      final feb28AfterSlot = DateTime(2028, 2, 28, 23, 59, 30);
      final nextLeapDay = RepeatUtils.nextDailyOccurrence(
        alarmTime,
        now: feb28AfterSlot,
      );
      expect(nextLeapDay, DateTime(2028, 2, 29, 23, 59));

      final feb29AfterSlot = DateTime(2028, 2, 29, 23, 59, 30);
      final nextMarch1 = RepeatUtils.nextDailyOccurrence(
        alarmTime,
        now: feb29AfterSlot,
      );
      expect(nextMarch1, DateTime(2028, 3, 1, 23, 59));
    });

    test('Midnight boundary 00:00 schedules next calendar day when at 00:00',
        () {
      final alarmTime = DateTime(2026, 1, 1, 0, 0);
      final exactMidnight = DateTime(2026, 6, 15, 0, 0);
      final next = RepeatUtils.nextDailyOccurrence(
        alarmTime,
        now: exactMidnight,
      );
      expect(next, DateTime(2026, 6, 16, 0, 0));
    });

    test('Non-repeating future alarm returns alarmTime; past returns null', () {
      final now = DateTime(2026, 6, 15, 12, 0);
      final future = DateTime(2026, 6, 15, 12, 30);
      final past = DateTime(2026, 6, 15, 11, 30);

      expect(RepeatUtils.nextOccurrence(future, null, now: now), future);
      expect(RepeatUtils.nextOccurrence(future, const [], now: now), future);
      expect(RepeatUtils.nextOccurrence(past, null, now: now), isNull);
    });

    test('repeatType and predicates classify daily, weekly, and none', () {
      expect(RepeatUtils.isRepeating(null), isFalse);
      expect(RepeatUtils.isRepeating(const []), isFalse);
      expect(RepeatUtils.isDaily(const [-1]), isTrue);
      expect(RepeatUtils.isWeekly(const [-1]), isFalse);
      expect(RepeatUtils.isWeekly(const [0, 4]), isTrue);
      expect(RepeatUtils.repeatType(null), 'none');
      expect(RepeatUtils.repeatType(const [-1]), 'daily');
      expect(RepeatUtils.repeatType(const [0, 4]), 'weekly');
    });
  });
}
