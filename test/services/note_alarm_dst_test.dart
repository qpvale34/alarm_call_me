import 'package:clock_analog/model/note_model.dart';
import 'package:clock_analog/services/note_alarm_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest.dart' as data;
import 'package:timezone/timezone.dart' as tz;

void main() {
  setUpAll(data.initializeTimeZones);
  for (final scenario in [
    ('America/New_York', 2024, 3, 10),
    ('Europe/Berlin', 2024, 3, 31),
  ]) {
    test('${scenario.$1} spring gap does not shift the whole daily horizon',
        () {
      final zone = tz.getLocation(scenario.$1);
      tz.TZDateTime date(int y, int m, int d, int h, int min, int sec) =>
          tz.TZDateTime(zone, y, m, d, h, min, sec);
      final note = NoteModel(
          id: 'spring-gap',
          title: 'Reminder',
          contactId: '',
          contactName: '',
          alarmId: 1,
          alarmTime: date(scenario.$2, scenario.$3, scenario.$4 - 1, 2, 30, 0),
          repeatDays: [-1]);
      final occurrences = NoteAlarmService.dailyOccurrences(note,
          now: date(scenario.$2, scenario.$3, scenario.$4, 0, 0, 0),
          coverageDays: 3,
          calendarDate: date);
      expect(occurrences.first.hour, 3);
      expect(occurrences.map((time) => time.minute), everyElement(30));
      expect(occurrences.skip(1).map((time) => time.hour), everyElement(2));
      expect(occurrences[1].isAfter(occurrences[0]), isTrue);
      expect(occurrences[2].isAfter(occurrences[1]), isTrue);
    });
  }
}
