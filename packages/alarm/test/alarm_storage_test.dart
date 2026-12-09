import 'dart:convert';

import 'package:alarm/alarm.dart';
import 'package:alarm/service/alarm_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final time = DateTime(2026, 12, 9, 12);

  AlarmSettings settings(int id, {bool notificationOnly = false}) =>
      AlarmSettings(
        id: id,
        dateTime: time,
        volumeSettings: const VolumeSettings.fixed(),
        notificationSettings: NotificationSettings(
          title: 'Reminder',
          body: 'Test',
          androidNotificationOnly: notificationOnly,
        ),
      );

  test('call conflicts use saved records and reflect replacements', () async {
    final call = settings(1);
    final notification = settings(2, notificationOnly: true);
    SharedPreferences.setMockInitialValues({
      '${AlarmStorage.prefix}1': jsonEncode(call.toJson()),
      '${AlarmStorage.prefix}2': jsonEncode(notification.toJson()),
    });
    await AlarmStorage.init();
    addTearDown(AlarmStorage.dispose);

    final sameSecond = settings(3).copyWith(
      dateTime: time.add(const Duration(milliseconds: 900)),
    );
    expect(await AlarmStorage.getConflictingAlarmIds(sameSecond), [1]);
    expect(await AlarmStorage.getConflictingAlarmIds(sameSecond), [1]);

    await AlarmStorage.saveAlarm(
      call.copyWith(dateTime: time.add(const Duration(seconds: 1))),
    );
    expect(await AlarmStorage.getConflictingAlarmIds(sameSecond), isEmpty);

    final preferences = await SharedPreferences.getInstance();
    await preferences.setString('${AlarmStorage.prefix}1', jsonEncode(call));
    expect(await AlarmStorage.getConflictingAlarmIds(sameSecond), [1]);
    await AlarmStorage.unsaveAlarm(1);
    expect(await AlarmStorage.getConflictingAlarmIds(sameSecond), isEmpty);
  });

  test('notification replacement reads only its own alarm key', () async {
    final notification = settings(1, notificationOnly: true);
    SharedPreferences.setMockInitialValues({
      '${AlarmStorage.prefix}1': jsonEncode(notification.toJson()),
      '${AlarmStorage.prefix}2': '{',
    });
    await AlarmStorage.init();
    addTearDown(AlarmStorage.dispose);

    expect(await AlarmStorage.getConflictingAlarmIds(notification), [1]);
    expect(
      await AlarmStorage.getConflictingAlarmIds(notification.copyWith(id: 3)),
      isEmpty,
    );
  });
}
