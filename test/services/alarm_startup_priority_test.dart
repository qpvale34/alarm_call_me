import 'package:alarm/alarm.dart';
import 'package:alarm/service/alarm_storage.dart';
import 'package:clock_analog/model/note_model.dart';
import 'package:clock_analog/services/note_alarm_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a call lookup reads only the requested alarm key', () async {
    SharedPreferences.setMockInitialValues({'${AlarmStorage.prefix}99': '{'});
    await AlarmStorage.init();
    addTearDown(AlarmStorage.dispose);
    final note = NoteModel(
      id: 'lookup',
      title: 'Call',
      contactName: 'Caller',
      contactId: 'default',
      alarmId: 42,
      alarmTime: DateTime.now(),
    );
    await AlarmStorage.saveAlarm(
        NoteAlarmService.buildAlarmSettings(note, note.alarmTime));
    expect((await Alarm.getAlarm(42))?.id, 42);
    expect(await Alarm.getAlarm(43), isNull);
  });

  test('a damaged entry cannot block a healthy alarm or its own repair',
      () async {
    SharedPreferences.setMockInitialValues({
      '${AlarmStorage.prefix}99': '{',
      '${AlarmStorage.prefix}98': true,
      '${AlarmStorage.prefix}97': '{}',
    });
    await AlarmStorage.init();
    addTearDown(AlarmStorage.dispose);
    final note = NoteModel(
      id: 'repair',
      title: 'Call',
      contactName: 'Caller',
      contactId: 'default',
      alarmId: 42,
      alarmTime: DateTime.now().add(const Duration(hours: 1)),
    );
    final alarm = NoteAlarmService.buildAlarmSettings(note, note.alarmTime);
    await AlarmStorage.saveAlarm(alarm);
    expect((await Alarm.getAlarms()).map((a) => a.id), [42]);
    expect(await Alarm.getAlarm(99), isNull);
    expect(await AlarmStorage.getConflictingAlarmIds(alarm), [42]);
    await AlarmStorage.saveAlarm(alarm.copyWith(id: 99));
    expect(
        (await AlarmStorage.getSavedAlarms(forceReload: true)).map((a) => a.id),
        unorderedEquals([42, 99]));
  });

  test('a rejected refresh keeps the existing Android registration', () async {
    SharedPreferences.setMockInitialValues({});
    await AlarmStorage.init();
    addTearDown(AlarmStorage.dispose);
    final note = NoteModel(
      id: 'existing',
      title: 'Call',
      contactName: 'Caller',
      contactId: 'default',
      alarmId: 86,
      alarmTime: DateTime.now().add(const Duration(hours: 2)),
    );
    final alarm = NoteAlarmService.buildAlarmSettings(note, note.alarmTime);
    await AlarmStorage.saveAlarm(alarm);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const prefix = 'dev.flutter.pigeon.alarm.AlarmApi';
    const codec = StandardMessageCodec();
    var stops = 0;
    messenger.setMockMessageHandler(
        '$prefix.setAlarm',
        (_) async =>
            codec.encodeMessage(['channel-error', 'Unavailable', null]));
    messenger.setMockMessageHandler('$prefix.stopAlarm', (_) async {
      stops++;
      return codec.encodeMessage([null]);
    });
    addTearDown(() {
      messenger.setMockMessageHandler('$prefix.setAlarm', null);
      messenger.setMockMessageHandler('$prefix.stopAlarm', null);
    });
    await expectLater(Alarm.set(alarmSettings: alarm), throwsException);
    expect(stops, 0);
    expect((await Alarm.getAlarm(alarm.id))?.dateTime, alarm.dateTime);
    await expectLater(
        Alarm.set(alarmSettings: alarm.copyWith(id: 87)), throwsException);
    expect(stops, 1);
    expect(await Alarm.getAlarm(87), isNull);
  });

  test('startup never cancels calls still entering foreground', () async {
    SharedPreferences.setMockInitialValues({});
    await AlarmStorage.init();
    addTearDown(AlarmStorage.dispose);
    final note = NoteModel(
        id: 'due',
        title: 'Due',
        contactId: 'a',
        contactName: 'Caller',
        alarmId: 71,
        alarmTime: DateTime.now().subtract(const Duration(seconds: 1)));
    final due = NoteAlarmService.buildAlarmSettings(note, note.alarmTime);
    await AlarmStorage.saveAlarm(due);
    await AlarmStorage.saveAlarm(due.copyWith(id: 72));
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const prefix = 'dev.flutter.pigeon.alarm.AlarmApi';
    const codec = StandardMessageCodec();
    var probes = 0;
    var stops = 0;
    messenger.setMockDecodedMessageHandler(
      const BasicMessageChannel<Object?>('$prefix.isRinging', codec),
      (message) async => [(message as List).single == 71 && ++probes > 1],
    );
    messenger.setMockMessageHandler('$prefix.stopAlarm', (_) async {
      stops++;
      return codec.encodeMessage([null]);
    });
    await Alarm.checkAlarm();
    expect(stops, 0);
    expect(Alarm.ringing.value.containsId(71), isTrue);
    expect(await Alarm.getAlarm(72), isNotNull);
  });

  test('Android restores a live call before rearming saved future alarms',
      () async {
    SharedPreferences.setMockInitialValues({});
    await AlarmStorage.init();
    addTearDown(AlarmStorage.dispose);
    final now = DateTime.now();
    final note = NoteModel(
      id: 'startup-call',
      title: 'Call',
      contactId: 'default',
      contactName: 'Caller',
      alarmId: 42,
      alarmTime: now.subtract(const Duration(seconds: 2)),
    );
    final due = NoteAlarmService.buildAlarmSettings(note, note.alarmTime);
    final future =
        due.copyWith(id: 43, dateTime: now.add(const Duration(days: 1)));
    await AlarmStorage.saveAlarm(future);
    await AlarmStorage.saveAlarm(due);

    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const prefix = 'dev.flutter.pigeon.alarm.AlarmApi';
    const codec = StandardMessageCodec();
    messenger.setMockDecodedMessageHandler(
      const BasicMessageChannel<Object?>('$prefix.isRinging', codec),
      (message) async => [(message as List).single == due.id],
    );
    messenger.setMockMessageHandler(
        '$prefix.stopAlarm', (_) async => codec.encodeMessage([null]));
    bool? ringingAtReschedule;
    messenger.setMockMessageHandler('$prefix.setAlarm', (_) async {
      ringingAtReschedule = Alarm.ringing.value.containsId(due.id);
      return codec.encodeMessage([null]);
    });

    await Alarm.checkAlarm();
    expect(ringingAtReschedule, isTrue);
    expect(Alarm.scheduled.value.containsId(future.id), isTrue);
  });

  test(
      'Android preserves an early-ringing skewed future alarm in checkAlarm without stopping or rescheduling it',
      () async {
    SharedPreferences.setMockInitialValues({});
    await AlarmStorage.init();
    addTearDown(AlarmStorage.dispose);

    final now = DateTime.now();
    final note = NoteModel(
      id: 'skewed-live',
      title: 'Early Skewed Call',
      contactId: 'default',
      contactName: 'Caller',
      alarmId: 44,
      alarmTime: now.add(const Duration(seconds: 20)),
    );
    final skewedCall =
        NoteAlarmService.buildAlarmSettings(note, note.alarmTime);
    await AlarmStorage.saveAlarm(skewedCall);

    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const prefix = 'dev.flutter.pigeon.alarm.AlarmApi';
    const codec = StandardMessageCodec();
    var setCallCount = 0;
    var stopCallCount = 0;

    messenger.setMockDecodedMessageHandler(
      const BasicMessageChannel<Object?>('$prefix.isRinging', codec),
      (message) async => [(message as List).single == skewedCall.id],
    );
    messenger.setMockMessageHandler(
      '$prefix.setAlarm',
      (_) async {
        setCallCount++;
        return codec.encodeMessage([null]);
      },
    );
    messenger.setMockMessageHandler(
      '$prefix.stopAlarm',
      (_) async {
        stopCallCount++;
        return codec.encodeMessage([null]);
      },
    );
    messenger.setMockMessageHandler(
      '$prefix.stopAll',
      (_) async => codec.encodeMessage([null]),
    );
    addTearDown(() async {
      await Alarm.stopAll();
      messenger.setMockDecodedMessageHandler(
        const BasicMessageChannel<Object?>('$prefix.isRinging', codec),
        null,
      );
      messenger.setMockMessageHandler('$prefix.setAlarm', null);
      messenger.setMockMessageHandler('$prefix.stopAlarm', null);
      messenger.setMockMessageHandler('$prefix.stopAll', null);
    });

    await Alarm.checkAlarm();
    expect(Alarm.ringing.value.containsId(skewedCall.id), isTrue);
    expect(setCallCount, 0);
    expect(stopCallCount, 0);
  });
}
