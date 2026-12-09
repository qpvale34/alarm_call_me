import 'package:alarm/alarm.dart';
import 'package:clock_analog/model/note_model.dart';
import 'package:clock_analog/services/alarm_coordinator.dart';
import 'package:clock_analog/services/alarm_gateway.dart';
import 'package:clock_analog/services/note_alarm_service.dart';
import 'package:clock_analog/utils/repeat_utils.dart';
import 'package:flutter_test/flutter_test.dart';

class _Gateway implements AlarmGateway {
  final alarms = <int, AlarmSettings>{};
  final stopped = <int>[];
  @override
  Future<AlarmSettings?> getAlarm(int id) async => alarms[id];
  @override
  Future<List<AlarmSettings>> getAlarms() async => alarms.values.toList();
  @override
  Future<void> setAlarm(AlarmSettings settings) async {
    alarms[settings.id] = settings;
  }

  @override
  Future<void> stopAlarm(int id) async {
    stopped.add(id);
    alarms.remove(id);
  }
}

NoteModel _monthly(
        {bool enabled = true,
        NoteDeliveryMode mode = NoteDeliveryMode.notification}) =>
    NoteModel(
        id: 'monthly-31',
        title: 'Monthly reminder',
        contactId: 'assistant',
        contactName: 'Assistant',
        alarmTime: DateTime(2026, 1, 31, 9, 15),
        alarmId: 431,
        repeatDays: const [-2],
        monthlyDay: 31,
        isEnabled: enabled,
        deliveryMode: mode);

void main() {
  test('monthly first reminder remains a lower bound', () {
    final first = DateTime(2030, 1, 31, 9, 15);
    expect(
        RepeatUtils.nextMonthlyOccurrence(first,
            now: DateTime(2026, 11, 28), monthlyDay: 31),
        first);
    expect(RepeatUtils.nextMonthlyOccurrence(first, now: first, monthlyDay: 31),
        DateTime(2030, 2, 28, 9, 15));
  });
  late _Gateway gateway;
  setUp(() {
    gateway = _Gateway();
    NoteAlarmService.installGatewayForTesting(gateway);
  });
  tearDown(NoteAlarmService.resetGateway);

  test(
      'legacy disabled records remain disabled call records; new fields roundtrip',
      () {
    final oldMap = _monthly(enabled: false).toMap()
      ..remove('deliveryMode')
      ..remove('monthlyDay');
    final legacy = NoteModel.fromMap(oldMap);
    expect(legacy.isEnabled, isFalse);
    expect(legacy.deliveryMode, NoteDeliveryMode.call);
    expect(NoteAlarmService.resolveScheduledTime(legacy), isNull);
    final fresh = _monthly();
    expect(NoteModel.fromMap(fresh.toMap()), fresh);
    expect(fresh.copyWith(title: 'Changed').monthlyDay, 31);
    expect(fresh.copyWith(clearMonthlyDay: true).monthlyDay, isNull);
  });

  test('monthly 31 clamps February then returns to March 31; leap years work',
      () {
    final alarm = DateTime(2026, 1, 31, 9, 15);
    final dates = RepeatUtils.monthlyOccurrences(alarm,
        now: DateTime(2026, 1, 31, 9, 15), monthlyDay: 31, months: 3);
    expect(dates, [
      DateTime(2026, 2, 28, 9, 15),
      DateTime(2026, 3, 31, 9, 15),
      DateTime(2026, 4, 30, 9, 15)
    ]);
    expect(
        RepeatUtils.nextMonthlyOccurrence(alarm,
            now: DateTime(2028, 2, 1), monthlyDay: 31),
        DateTime(2028, 2, 29, 9, 15));
    expect(
        RepeatUtils.nextMonthlyOccurrence(alarm,
            now: DateTime(2026, 12, 31, 10), monthlyDay: 31),
        DateTime(2027, 1, 31, 9, 15));
    expect(RepeatUtils.repeatType([-2]), 'monthly');
    expect(RepeatUtils.isWeekly([-2]), isFalse);
  });

  test(
      'notification and snooze settings prohibit call recovery and full-screen',
      () {
    final note = _monthly();
    final now = DateTime(2026, 2, 28, 9, 15);
    for (final alarm in [
      NoteAlarmService.buildAlarmSettings(note, now),
      NoteAlarmService.buildSnoozeSettings(note, now)
    ]) {
      expect(alarm.notificationSettings.androidNotificationOnly, isTrue);
      expect(alarm.notificationSettings.androidUseCallStyle, isFalse);
      expect(alarm.androidFullScreenIntent, isFalse);
      expect(
          NoteAlarmService.isAlarmCurrentlyRingingOrDue(alarm, now,
              activeRingingIds: [alarm.id]),
          isFalse);
      expect(
          NoteAlarmService.isAuthorizedCallActionTarget(alarm,
              noteId: note.id, now: now),
          isFalse);
    }
    final call = NoteAlarmService.buildAlarmSettings(
        note.copyWith(deliveryMode: NoteDeliveryMode.call), now);
    expect(call.notificationSettings.androidNotificationOnly, isFalse);
    expect(call.notificationSettings.androidUseCallStyle, isTrue);
    expect(call.androidFullScreenIntent, isTrue);
  });

  test(
      'notification cards contain note title and text; calls retain caller identity',
      () {
    final note = _monthly().copyWith(textContent: '  Pay rent\nKeep receipt  ');
    final time = DateTime(2026, 2, 28, 9, 15);
    final reminder = NoteAlarmService.buildAlarmSettings(note, time);
    final snooze = NoteAlarmService.buildSnoozeSettings(note, time);
    expect(reminder.notificationSettings.title, note.title);
    expect(reminder.notificationSettings.body, 'Pay rent\nKeep receipt');
    expect(snooze.notificationSettings.title, startsWith(note.title));
    expect(
        snooze.notificationSettings.body, reminder.notificationSettings.body);
    final call = NoteAlarmService.buildAlarmSettings(
        note.copyWith(deliveryMode: NoteDeliveryMode.call), time);
    expect(call.notificationSettings.title, note.contactName);
    expect(call.notificationSettings.body, note.title);
    final media = NoteAlarmService.buildAlarmSettings(
        note.copyWith(textContent: ' '), time);
    expect(media.notificationSettings.body.trim(), isNotEmpty);
  });

  test(
      'monthly rolling coverage survives startup and can be cancelled completely',
      () async {
    final note = _monthly();
    final now = DateTime(2026, 2, 1);
    final command =
        await const AlarmCoordinator().scheduleTrackedNote(note, now: now);
    expect(command.value, DateTime(2026, 2, 28, 9, 15));
    expect(gateway.alarms.length, 1);
    expect(command.deferredWork, isNotNull);
    await command.deferredWork!();
    expect(gateway.alarms.length, 12);
    expect(
        gateway.alarms.values
            .every((a) => a.notificationSettings.androidNotificationOnly),
        isTrue);
    expect(await NoteAlarmService.syncEnabledNotesOnStartup([note], now: now),
        isEmpty);
    expect(gateway.alarms.length, 12);
    await const AlarmCoordinator().cancelNote(note);
    expect(gateway.alarms, isEmpty);
    expect(gateway.stopped.toSet().length, 12);
  });

  test('disabled monthly note never schedules either delivery mode', () async {
    for (final mode in NoteDeliveryMode.values) {
      final command = await const AlarmCoordinator().scheduleTrackedNote(
          _monthly(enabled: false, mode: mode),
          now: DateTime(2026, 2, 1));
      expect(command.value, isNull);
      expect(command.deferredWork, isNull);
    }
    expect(gateway.alarms, isEmpty);
  });
}
