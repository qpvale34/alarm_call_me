import 'package:clock_analog/utils/repeat_utils.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

void main() {
  setUpAll(tzdata.initializeTimeZones);

  const transitions = [
    ('America/New_York', 3, 10, -5, -4),
    ('America/New_York', 11, 3, -4, -5),
    ('Europe/Berlin', 3, 31, 1, 2),
    ('Europe/Berlin', 10, 27, 2, 1),
  ];

  for (final (zone, month, day, beforeOffset, afterOffset) in transitions) {
    group('$zone 2024-$month-$day', () {
      late DateTimeBuilder calendarDate;
      late DateTime before;
      late DateTime after;

      setUp(() {
        final location = tz.getLocation(zone);
        calendarDate = (y, m, d, h, min, sec) =>
            tz.TZDateTime(location, y, m, d, h, min, sec);
        before = calendarDate(2024, month, day - 1, 8, 15, 30);
        after = calendarDate(2024, month, day, 8, 15, 30);
      });

      void expectAfter(DateTime? next) {
        expect(next, after);
        expect(next!.day, day);
        expect(next.hour, 8);
        expect(next.minute, 15);
        expect(next.second, 30);
        expect(next.timeZoneOffset, Duration(hours: afterOffset));
      }

      test('daily coverage keeps wall time across the offset change', () {
        final occurrences = RepeatUtils.dailyOccurrences(
          before,
          now: before.subtract(const Duration(minutes: 1)),
          days: 3,
          calendarDate: calendarDate,
        );
        expect(occurrences.first.timeZoneOffset, Duration(hours: beforeOffset));
        expectAfter(occurrences[1]);
        expect(occurrences[1].difference(occurrences[0]),
            Duration(hours: 24 - (afterOffset - beforeOffset)));
        expect(occurrences[2], calendarDate(2024, month, day + 1, 8, 15, 30));
      });

      test('weekly repeat keeps Sunday wall time and the new offset', () {
        final previousSunday = calendarDate(2024, month, day - 7, 8, 15, 30);
        expect(previousSunday.timeZoneOffset, Duration(hours: beforeOffset));
        expectAfter(RepeatUtils.nextOccurrence(
          previousSunday,
          const [DateTime.sunday - 1],
          now: previousSunday,
          calendarDate: calendarDate,
        ));
      });

      test('monthly repeat keeps the selected wall time and day', () {
        final previousMonth = calendarDate(2024, month - 1, 1, 8, 15, 30);
        expectAfter(RepeatUtils.nextOccurrence(
          previousMonth,
          const [RepeatUtils.monthlySentinel],
          now: before,
          monthlyDay: day,
          calendarDate: calendarDate,
        ));
      });
    });
  }

  test('monthly coverage clamps leap February and restores day 31', () {
    final berlin = tz.getLocation('Europe/Berlin');
    DateTime date(int y, int m, int d, int h, int min, int sec) =>
        tz.TZDateTime(berlin, y, m, d, h, min, sec);
    final start = date(2024, 1, 31, 8, 15, 0);
    final occurrences = RepeatUtils.monthlyOccurrences(
      start,
      now: start,
      months: 3,
      calendarDate: date,
    );

    expect(occurrences.map((time) => (time.month, time.day, time.hour)), [
      (2, 29, 8),
      (3, 31, 8),
      (4, 30, 8),
    ]);
    expect(occurrences.map((time) => time.timeZoneOffset.inHours), [1, 2, 2]);
  });
}
