import 'package:alarm/alarm.dart';
import 'package:clock_analog/model/note_model.dart';
import 'package:clock_analog/services/alarm_coordinator.dart';
import 'package:clock_analog/services/alarm_gateway.dart';
import 'package:clock_analog/services/note_alarm_service.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_test/flutter_test.dart';

class _FakeAlarmGateway implements AlarmGateway {
  final Map<int, AlarmSettings> alarms = <int, AlarmSettings>{};
  final List<int> stoppedIds = <int>[];
  bool failSet = false;
  int transientFailures = 0;
  int successfulSetCount = 0;
  int activeWrites = 0;
  int peakWrites = 0;
  bool simulateAsyncWrite = false;
  int? failAfterSuccessfulSets;

  @override
  Future<AlarmSettings?> getAlarm(int id) async => alarms[id];

  @override
  Future<List<AlarmSettings>> getAlarms() async => alarms.values.toList();

  @override
  Future<void> setAlarm(AlarmSettings settings) async {
    if (transientFailures > 0) {
      transientFailures--;
      throw PlatformException(code: 'channel-error');
    }
    if (simulateAsyncWrite) {
      activeWrites++;
      if (activeWrites > peakWrites) peakWrites = activeWrites;
      await Future<void>.delayed(Duration.zero);
      activeWrites--;
    }
    if (failSet ||
        (failAfterSuccessfulSets != null &&
            successfulSetCount >= failAfterSuccessfulSets!)) {
      throw StateError('platform set failed');
    }
    alarms[settings.id] = settings;
    successfulSetCount++;
  }

  @override
  Future<void> stopAlarm(int id) async {
    stoppedIds.add(id);
    alarms.remove(id);
  }
}

void main() {
  late _FakeAlarmGateway gateway;

  setUp(() {
    gateway = _FakeAlarmGateway();
    NoteAlarmService.installGatewayForTesting(gateway);
  });

  tearDown(NoteAlarmService.resetGateway);

  test(
      'startup bounds simultaneous writes across daily notes and reuses coverage',
      () async {
    gateway.simulateAsyncWrite = true;
    final now = DateTime(2027, 1, 1, 8);
    final notes = List.generate(
        4,
        (i) => NoteModel(
              id: 'daily-$i',
              title: 'daily',
              contactId: 'c',
              contactName: 'Ada',
              alarmTime: now.add(Duration(hours: i + 1)),
              alarmId: 400 + i,
              repeatDays: const [-1],
            ));
    expect(await NoteAlarmService.syncEnabledNotesOnStartup(notes, now: now),
        isEmpty);
    expect(gateway.peakWrites, inInclusiveRange(1, 2));
    expect(gateway.successfulSetCount, 120);
    expect(await NoteAlarmService.syncEnabledNotesOnStartup(notes, now: now),
        isEmpty);
    expect(gateway.successfulSetCount, 120);
  });

  test('startup checks delivery and time, ignores snooze-only coverage',
      () async {
    final now = DateTime(2027, 1, 1, 8);
    final time = now.add(const Duration(hours: 2));
    final call = NoteModel(
        id: 'repair',
        title: 'Reminder',
        alarmId: 302,
        contactId: 'assistant',
        contactName: 'Assistant',
        alarmTime: time);
    final notification =
        call.copyWith(deliveryMode: NoteDeliveryMode.notification);
    final snooze = NoteAlarmService.buildSnoozeSettings(
        call, now.add(const Duration(minutes: 5)));
    gateway.alarms[snooze.id] = snooze;
    for (final expected in [
      call,
      notification,
      notification.copyWith(alarmTime: time.add(const Duration(hours: 1)))
    ]) {
      expect(
          await NoteAlarmService.syncEnabledNotesOnStartup([expected],
              now: now),
          isEmpty);
      final scheduled = gateway.alarms[call.alarmId]!;
      expect(scheduled.dateTime, expected.alarmTime);
      expect(scheduled.notificationSettings.androidNotificationOnly,
          expected.deliveryMode == NoteDeliveryMode.notification);
      expect(gateway.alarms[snooze.id], same(snooze));
    }
    expect(gateway.successfulSetCount, 3);
  });

  test('a transient platform failure retries once without duplicate alarms',
      () async {
    final note = NoteModel(
        id: 'transient',
        title: 'Retry',
        alarmId: 303,
        contactId: 'assistant',
        contactName: 'Assistant',
        alarmTime: DateTime.now().add(const Duration(days: 1)));
    gateway.transientFailures = 1;
    await NoteAlarmService.scheduleNote(note);
    expect(gateway.alarms.keys, [note.alarmId]);
    gateway.transientFailures = 2;
    await expectLater(
        NoteAlarmService.scheduleNote(note), throwsA(isA<PlatformException>()));
    expect(gateway.successfulSetCount, 1);
  });

  test('snooze gets its own alarm and does not replace recurring coverage',
      () async {
    final note = NoteModel(
      id: 'weekly-snooze',
      title: 'Recurring call',
      contactId: 'contact',
      contactName: 'Ada',
      alarmTime: DateTime(2026, 1, 1, 23, 59),
      alarmId: 551,
      repeatDays: const [0, 1, 2, 3, 4, 5, 6],
    );
    final ringing = NoteAlarmService.buildAlarmSettings(
      note,
      DateTime.now(),
    );
    gateway.alarms[ringing.id] = ringing;
    final snoozeUntil = DateTime.now().add(const Duration(minutes: 10));
    final pending = note.copyWith(
      snoozeUntil: snoozeUntil,
      snoozeAlarmId: NoteAlarmService.snoozeAlarmId(note, snoozeUntil),
    );

    final snooze = await NoteAlarmService.scheduleSnooze(
      pending,
      ringingSettings: ringing,
      snoozeUntil: snoozeUntil,
    );

    expect(gateway.stoppedIds, contains(note.alarmId));
    expect(snooze.id, pending.snoozeAlarmId);
    expect(snooze.id, isNot(note.alarmId));
    expect(NoteAlarmService.isSnoozeAlarm(snooze), isTrue);
    expect(gateway.alarms, contains(snooze.id));
    expect(gateway.alarms, contains(note.alarmId));
    expect(
      NoteAlarmService.hasFutureAlarmForNote(
        note,
        [snooze],
        now: DateTime.now(),
      ),
      isFalse,
    );
  });

  test('restores a persisted future snooze through the gateway', () async {
    final snoozeUntil = DateTime.now().add(const Duration(minutes: 5));
    final base = NoteModel(
      id: 'restore-snooze',
      title: 'Persisted',
      contactId: 'contact',
      contactName: 'Ada',
      alarmTime: DateTime.now().add(const Duration(hours: 1)),
      alarmId: 552,
    );
    final note = base.copyWith(
      snoozeUntil: snoozeUntil,
      snoozeAlarmId: NoteAlarmService.snoozeAlarmId(base, snoozeUntil),
    );

    await NoteAlarmService.restoreSnooze(note);

    final restored = gateway.alarms[note.snoozeAlarmId];
    expect(restored, isNotNull);
    expect(restored!.dateTime, snoozeUntil);
    expect(NoteAlarmService.isSnoozeAlarm(restored), isTrue);
  });

  test('does not stop a ringing alarm for an invalid past snooze', () async {
    final note = NoteModel(
      id: 'invalid-snooze',
      title: 'Invalid',
      contactId: 'contact',
      contactName: 'Ada',
      alarmTime: DateTime.now(),
      alarmId: 553,
    );
    final ringing = NoteAlarmService.buildAlarmSettings(note, DateTime.now());

    await expectLater(
      NoteAlarmService.scheduleSnooze(
        note,
        ringingSettings: ringing,
        snoozeUntil: DateTime.now().subtract(const Duration(seconds: 1)),
      ),
      throwsArgumentError,
    );

    expect(gateway.stoppedIds, isEmpty);
  });

  test('startup sync reports scheduler write failure for persistent retry',
      () async {
    final note = NoteModel(
      id: 'startup-failure',
      title: 'Startup failure',
      contactId: 'contact',
      contactName: 'Ada',
      alarmTime: DateTime.now().add(const Duration(hours: 1)),
      alarmId: 554,
    );
    gateway.failSet = true;

    final failures = await NoteAlarmService.syncEnabledNotesOnStartup([note]);

    expect(failures, contains(note.id));
  });

  test('tracked daily schedule exposes deferred coverage failure', () async {
    final note = NoteModel(
      id: 'daily-tracked-failure',
      title: 'Daily tracked',
      contactId: 'contact',
      contactName: 'Ada',
      alarmTime: DateTime(2026, 1, 1, 9),
      alarmId: 555,
      repeatDays: const [-1],
    );
    gateway.failAfterSuccessfulSets = 1;
    const coordinator = AlarmCoordinator();

    final operation = await coordinator.scheduleTrackedNote(
      note,
      now: DateTime(2026, 5, 24, 8),
      replaceExisting: false,
    );

    expect(operation.value, DateTime(2026, 5, 24, 9));
    expect(operation.hasDeferredCompletion, isTrue);
    await expectLater(operation.deferredWork!(), throwsStateError);
    final firstId = gateway.alarms.keys.single;
    gateway.failAfterSuccessfulSets = null;
    final repair = await coordinator.scheduleTrackedNote(
      note,
      now: DateTime(2026, 5, 24, 8),
    );
    await repair.deferredWork!();
    expect(gateway.stoppedIds, isNot(contains(firstId)));
    expect(gateway.alarms, hasLength(30));
    expect(gateway.alarms[firstId]?.dateTime, operation.value);
  });

  test('tracked repeating snooze is visible before repeat reconcile failure',
      () async {
    final note = NoteModel(
      id: 'snooze-tracked-failure',
      title: 'Snooze tracked',
      contactId: 'contact',
      contactName: 'Ada',
      alarmTime: DateTime(2026, 1, 1, 23, 59),
      alarmId: 556,
      repeatDays: const [0, 1, 2, 3, 4, 5, 6],
    );
    final ringing = NoteAlarmService.buildAlarmSettings(note, DateTime.now());
    gateway.alarms[ringing.id] = ringing;
    gateway.failAfterSuccessfulSets = 1;
    final snoozeUntil = DateTime.now().add(const Duration(minutes: 10));
    final pending = note.copyWith(
      snoozeUntil: snoozeUntil,
      snoozeAlarmId: NoteAlarmService.snoozeAlarmId(note, snoozeUntil),
    );
    const coordinator = AlarmCoordinator();

    final operation =
        await coordinator.snoozeTracked(pending, ringing, snoozeUntil);

    expect(operation.value?.id, pending.snoozeAlarmId);
    expect(gateway.alarms, contains(pending.snoozeAlarmId));
    expect(operation.hasDeferredCompletion, isTrue);
    await expectLater(operation.deferredWork!(), throwsStateError);
  });

  test('tracked stop finishes ringing before observed repeat work begins',
      () async {
    final note = NoteModel(
      id: 'stop-tracked-failure',
      title: 'Stop tracked',
      contactId: 'contact',
      contactName: 'Ada',
      alarmTime: DateTime(2026, 1, 1, 23, 59),
      alarmId: 557,
      repeatDays: const [0, 1, 2, 3, 4, 5, 6],
    );
    gateway.alarms[note.alarmId] =
        NoteAlarmService.buildAlarmSettings(note, DateTime.now());
    gateway.failSet = true;
    const coordinator = AlarmCoordinator();

    final operation =
        await coordinator.stopTracked(note, alarmId: note.alarmId);

    expect(gateway.stoppedIds, contains(note.alarmId));
    expect(gateway.alarms, isNot(contains(note.alarmId)));
    expect(operation.hasDeferredCompletion, isTrue);
    await expectLater(operation.deferredWork!(), throwsStateError);
  });
}
