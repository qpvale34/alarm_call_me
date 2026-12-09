import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum AppUpdateStatus {
  unavailable,
  current,
  available,
  downloading,
  downloaded,
  cancelled,
}

class AppUpdateState {
  final AppUpdateStatus status;
  final int? versionCode;
  const AppUpdateState(this.status, {this.versionCode});

  factory AppUpdateState.fromMap(Map<Object?, Object?> map) => AppUpdateState(
        AppUpdateStatus.values.firstWhere(
          (status) => status.name == map['status'],
          orElse: () => AppUpdateStatus.unavailable,
        ),
        versionCode: map['versionCode'] is num
            ? (map['versionCode'] as num).toInt()
            : null,
      );
}

abstract class AppUpdateChannel {
  Future<Object?> invokeMethod(String method, [Object? arguments]);
  void setMethodCallHandler(Future<void> Function(MethodCall call)? handler);
}

class MethodChannelAppUpdateChannel implements AppUpdateChannel {
  final MethodChannel channel;
  MethodChannelAppUpdateChannel([
    this.channel = const MethodChannel('com.notecaller.app/app_updates'),
  ]);
  @override
  Future<Object?> invokeMethod(String method, [Object? arguments]) =>
      channel.invokeMethod(method, arguments);
  @override
  void setMethodCallHandler(Future<void> Function(MethodCall call)? handler) =>
      channel.setMethodCallHandler(handler);
}

abstract class AppUpdatePreferences {
  Future<int?> getInt(String key);
  Future<void> setInt(String key, int value);
}

class SharedAppUpdatePreferences implements AppUpdatePreferences {
  @override
  Future<int?> getInt(String key) async =>
      (await SharedPreferences.getInstance()).getInt(key);
  @override
  Future<void> setInt(String key, int value) async {
    await (await SharedPreferences.getInstance()).setInt(key, value);
  }
}

/// Discovery is daily; unfinished downloads are recovered across process restarts.
class AppUpdateService {
  static final AppUpdateService shared = AppUpdateService();
  static const _lastCheckKey = 'app_update_last_check_ms';
  static const _statusKey = 'app_update_status';
  static const _versionKey = 'app_update_version';
  static const _requestTimeout = Duration(seconds: 15);
  final AppUpdateChannel channel;
  final Future<bool> Function() eligibility;
  final DateTime Function() clock;
  final AppUpdatePreferences prefs;
  final _states = StreamController<AppUpdateState>.broadcast();
  Future<AppUpdateState>? _checking;
  Future<AppUpdateState>? _starting;
  Future<bool>? _completing;
  Future<void> _writes = Future.value();
  AppUpdateState _state = const AppUpdateState(AppUpdateStatus.unavailable);
  bool _disposed = false;
  bool _cacheLoaded = false;
  int _revision = 0;

  AppUpdateService({
    AppUpdateChannel? channel,
    Future<bool> Function()? eligibility,
    DateTime Function()? clock,
    AppUpdatePreferences? prefs,
  })  : channel = channel ?? MethodChannelAppUpdateChannel(),
        eligibility = eligibility ??
            (() async =>
                !kIsWeb && defaultTargetPlatform == TargetPlatform.android),
        clock = clock ?? DateTime.now,
        prefs = prefs ?? SharedAppUpdatePreferences() {
    this.channel.setMethodCallHandler(_handleCall);
  }

  AppUpdateState get state => _state;
  Stream<AppUpdateState> get states => _states.stream;

  Future<void> _handleCall(MethodCall call) async {
    if (_disposed || call.method != 'statusChanged') return;
    _publish(_decode(call.arguments));
  }

  AppUpdateState _decode(Object? result) => result is Map
      ? AppUpdateState.fromMap(Map<Object?, Object?>.from(result))
      : const AppUpdateState(AppUpdateStatus.unavailable);

  void _publish(AppUpdateState state, {bool persist = true}) {
    if (_disposed) return;
    _state = state;
    _revision++;
    _states.add(state);
    if (persist) {
      _write(() async {
        await prefs.setInt(_statusKey, state.status.index);
        await prefs.setInt(_versionKey, state.versionCode ?? 0);
      });
    }
  }

  void _write(Future<void> Function() operation) {
    _writes = _writes
        .then((_) => operation().timeout(const Duration(seconds: 2)))
        .catchError((Object _) {});
  }

  Future<bool> _eligible() async => !_disposed && await eligibility();

  Future<AppUpdateState> check({bool manual = false}) {
    if (_disposed) return Future.value(_state);
    return _checking ??=
        _doCheck(manual: manual).whenComplete(() => _checking = null);
  }

  Future<AppUpdateState> _doCheck({required bool manual}) async {
    try {
      if (!await _eligible()) return _state;
      int? last;
      try {
        await _writes;
        last = await prefs.getInt(_lastCheckKey);
        if (!_cacheLoaded) {
          final revision = _revision;
          final cachedStatus = await prefs.getInt(_statusKey);
          final version = await prefs.getInt(_versionKey);
          if (revision == _revision &&
              cachedStatus != null &&
              cachedStatus >= 0 &&
              cachedStatus < AppUpdateStatus.values.length) {
            _publish(
                AppUpdateState(AppUpdateStatus.values[cachedStatus],
                    versionCode: version == 0 ? null : version),
                persist: false);
          }
          _cacheLoaded = true;
        }
      } catch (_) {
        // Preferences failure must not disable the Play check.
      }
      final elapsed =
          last == null ? null : clock().millisecondsSinceEpoch - last;
      final cachedDiscovery = _state.status == AppUpdateStatus.current ||
          _state.status == AppUpdateStatus.available ||
          _state.status == AppUpdateStatus.cancelled;
      if (!manual &&
          cachedDiscovery &&
          elapsed != null &&
          elapsed >= 0 &&
          elapsed < const Duration(hours: 24).inMilliseconds) {
        return _state;
      }
      final revision = _revision;
      final result =
          await channel.invokeMethod('check').timeout(_requestTimeout);
      if (_disposed) return _state;
      if (revision == _revision) _publish(_decode(result));
      if (_state.status != AppUpdateStatus.unavailable) {
        _write(
            () => prefs.setInt(_lastCheckKey, clock().millisecondsSinceEpoch));
      }
      await _writes;
      return _state;
    } catch (_) {
      _publish(const AppUpdateState(AppUpdateStatus.unavailable));
      return _state;
    }
  }

  Future<AppUpdateState> start() {
    if (_disposed) return Future.value(_state);
    return _starting ??= _doStart().whenComplete(() => _starting = null);
  }

  Future<AppUpdateState> _doStart() async {
    try {
      if (!await _eligible()) return _state;
      final revision = _revision;
      final result =
          _decode(await channel.invokeMethod('start').timeout(_requestTimeout));
      if (revision == _revision) {
        // Native 'available' means the Play consent flow was launched. Preserve
        // a pending state so cold starts recover even if no listener event ran.
        _publish(result.status == AppUpdateStatus.available
            ? AppUpdateState(AppUpdateStatus.downloading,
                versionCode: result.versionCode)
            : result);
      }
      await _writes;
      return _state;
    } catch (_) {
      _publish(const AppUpdateState(AppUpdateStatus.unavailable));
      return _state;
    }
  }

  Future<bool> complete() {
    if (_disposed) return Future.value(false);
    return _completing ??= _doComplete().whenComplete(() => _completing = null);
  }

  Future<bool> _doComplete() async {
    try {
      if (_state.status != AppUpdateStatus.downloaded || !await _eligible()) {
        return false;
      }
      return await channel.invokeMethod('complete').timeout(_requestTimeout) ==
          true;
    } catch (_) {
      return false;
    }
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    channel.setMethodCallHandler(null);
    unawaited(_states.close());
  }
}
