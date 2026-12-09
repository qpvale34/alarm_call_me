import 'package:clock_analog/services/alarm_health_service.dart';
import 'package:clock_analog/services/permission_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _PermissionService implements PermissionService {
  final statuses = <String, bool>{'notification': true, 'microphone': false};

  @override
  Future<Map<String, bool>> getPermissionStatuses() async => Map.of(statuses);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const key = 'alarm_health_last_success_v1';

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('health reads current statuses from the shared permission service',
      () async {
    final permissions = _PermissionService();
    final service = AlarmHealthService(permissionService: permissions);
    expect(await service.permissionStatuses(), permissions.statuses);
    permissions.statuses['notification'] = false;
    expect(await service.permissionStatuses(), permissions.statuses);
  });

  test('missing and malformed success timestamps are unknown', () async {
    final service = AlarmHealthService();
    expect(await service.lastSuccess(), isNull);
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(key, 'invalid timestamp');
    expect(await service.lastSuccess(), isNull);
  });

  test('success is persisted as UTC and survives a new service', () async {
    final time = DateTime(2026, 11, 1, 8, 30);
    await AlarmHealthService().recordSuccess(time);
    final preferences = await SharedPreferences.getInstance();

    expect(preferences.getString(key), time.toUtc().toIso8601String());
    final persisted = await AlarmHealthService().lastSuccess();
    expect(persisted, time.toUtc());
    expect(persisted!.isUtc, isTrue);
  });

  test('out-of-order concurrent writes keep the latest success', () async {
    final first = AlarmHealthService();
    final second = AlarmHealthService();
    final newest = DateTime.utc(2026, 11, 1, 8, 35);

    final writes = [
      first.recordSuccess(newest.subtract(const Duration(minutes: 1))),
      second.recordSuccess(newest),
      first.recordSuccess(newest.subtract(const Duration(minutes: 2))),
    ];
    final read = second.lastSuccess();
    await Future.wait(writes);
    expect(await read, newest);
  });
}
