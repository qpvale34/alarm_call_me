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
}
