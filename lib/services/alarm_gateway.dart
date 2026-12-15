import 'package:alarm/alarm.dart';

/// Boundary around the platform alarm plugin.
///
/// Domain scheduling and retry behavior can be tested without invoking
/// Android platform channels by installing a fake gateway in tests.
abstract interface class AlarmGateway {
  Future<List<AlarmSettings>> getAlarms();

  Future<AlarmSettings?> getAlarm(int id);

  Future<void> setAlarm(AlarmSettings settings);

  Future<void> stopAlarm(int id);
}

class PluginAlarmGateway implements AlarmGateway {
  const PluginAlarmGateway();

  @override
  Future<List<AlarmSettings>> getAlarms() => Alarm.getAlarms();

  @override
  Future<AlarmSettings?> getAlarm(int id) => Alarm.getAlarm(id);

  @override
  Future<void> setAlarm(AlarmSettings settings) async {
    if (!await Alarm.set(alarmSettings: settings)) {
      throw StateError('Alarm scheduling failed for ${settings.id}');
    }
  }

  @override
  Future<void> stopAlarm(int id) async {
    await Alarm.stop(id);
  }
}
