import 'package:shared_preferences/shared_preferences.dart';

import 'permission_service.dart';

class AlarmHealthService {
  AlarmHealthService({PermissionService? permissionService})
      : permissionService = permissionService ?? PermissionService();

  static const _lastSuccessKey = 'alarm_health_last_success_v1';
  static Future<void> _successWrites = Future<void>.value();
  final PermissionService permissionService;

  Future<void> recordSuccess([DateTime? at]) {
    final timestamp = (at ?? DateTime.now()).toUtc();
    final write = _successWrites.then((_) async {
      final preferences = await SharedPreferences.getInstance();
      await preferences.reload();
      final previous = _readTimestamp(preferences);
      if (previous != null && !timestamp.isAfter(previous)) return;
      final saved = await preferences.setString(
        _lastSuccessKey,
        timestamp.toIso8601String(),
      );
      if (!saved) throw StateError('Could not persist last alarm success');
    });
    _successWrites = write.catchError((Object _) {});
    return write;
  }

  Future<DateTime?> lastSuccess() async {
    await _successWrites;
    final preferences = await SharedPreferences.getInstance();
    await preferences.reload();
    return _readTimestamp(preferences);
  }

  DateTime? _readTimestamp(SharedPreferences preferences) {
    final value = preferences.get(_lastSuccessKey);
    return value is String ? DateTime.tryParse(value)?.toUtc() : null;
  }

  Future<Map<String, bool>> permissionStatuses() =>
      permissionService.getPermissionStatuses();
}
