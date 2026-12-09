import 'dart:async';
import 'package:clock_analog/services/app_update_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _Channel implements AppUpdateChannel {
  final calls = <String>[];
  Future<Object?> Function(String)? onInvoke;
  Future<void> Function(MethodCall)? handler;
  @override
  Future<Object?> invokeMethod(String method, [Object? args]) async {
    calls.add(method);
    return onInvoke == null ? {'status': 'current'} : await onInvoke!(method);
  }

  @override
  void setMethodCallHandler(Future<void> Function(MethodCall)? handler) =>
      this.handler = handler;
  Future<void> emit(String status) async =>
      handler?.call(MethodCall('statusChanged', {'status': status}));
}

class _Prefs implements AppUpdatePreferences {
  final values = <String, int>{};
  @override
  Future<int?> getInt(String key) async => values[key];
  @override
  Future<void> setInt(String key, int value) async {
    values[key] = value;
  }
}

void main() {
  test('daily throttle survives restart, manual and next-day checks bypass it',
      () async {
    final channel = _Channel();
    final prefs = _Prefs();
    var now = DateTime(2026, 1, 1);
    AppUpdateService create() => AppUpdateService(
        channel: channel,
        prefs: prefs,
        clock: () => now,
        eligibility: () async => true);
    var service = create();
    await service.check();
    await service.check();
    expect(channel.calls, ['check']);
    service.dispose();
    service = create();
    expect((await service.check()).status, AppUpdateStatus.current);
    expect(channel.calls.length, 1);
    await service.check(manual: true);
    expect(channel.calls.length, 2);
    now = now.add(const Duration(days: 1));
    await service.check();
    expect(channel.calls.length, 3);
    service.dispose();
  });

  test('unfinished download bypasses daily cache on cold restart', () async {
    final prefs = _Prefs();
    final first = _Channel();
    first.onInvoke =
        (method) async => {'status': 'available', 'versionCode': 12};
    final service = AppUpdateService(
        channel: first, prefs: prefs, eligibility: () async => true);
    await service.check();
    await service.start();
    expect(service.state.status, AppUpdateStatus.downloading);
    service.dispose();
    final second = _Channel()
      ..onInvoke = (_) async => {'status': 'downloaded', 'versionCode': 12};
    final restarted = AppUpdateService(
        channel: second, prefs: prefs, eligibility: () async => true);
    expect((await restarted.check()).status, AppUpdateStatus.downloaded);
    expect(second.calls, ['check']);
    expect(restarted.state.versionCode, 12);
    restarted.dispose();
  });

  test('failed checks publish unavailable and retry without daily suppression',
      () async {
    final channel = _Channel()
      ..onInvoke = (_) async => throw PlatformException(code: 'offline');
    final service = AppUpdateService(
        channel: channel, prefs: _Prefs(), eligibility: () async => true);
    expect((await service.check()).status, AppUpdateStatus.unavailable);
    expect(service.state.status, AppUpdateStatus.unavailable);
    channel.onInvoke = (_) async => {'status': 'current'};
    expect((await service.check()).status, AppUpdateStatus.current);
    expect(channel.calls.length, 2);
    service.dispose();
  });

  test('check and start each share one in-flight native request', () async {
    final gate = Completer<Object?>();
    final channel = _Channel();
    channel.onInvoke = (_) => gate.future;
    final service = AppUpdateService(
        channel: channel, prefs: _Prefs(), eligibility: () async => true);
    final first = service.check(manual: true),
        second = service.check(manual: true);
    expect(identical(first, second), isTrue);
    gate.complete({'status': 'available'});
    await Future.wait([first, second]);
    final startGate = Completer<Object?>();
    channel.onInvoke = (_) => startGate.future;
    final one = service.start(), two = service.start();
    expect(identical(one, two), isTrue);
    startGate.complete({'status': 'available'});
    await Future.wait([one, two]);
    expect(channel.calls, ['check', 'start']);
    service.dispose();
  });

  test('new cancellation event wins over a stale start response', () async {
    final channel = _Channel();
    channel.onInvoke = (_) async {
      await channel.emit('cancelled');
      return {'status': 'available'};
    };
    final service = AppUpdateService(
        channel: channel, prefs: _Prefs(), eligibility: () async => true);
    expect((await service.start()).status, AppUpdateStatus.cancelled);
    service.dispose();
  });

  test('unsupported platforms never invoke Play or complete', () async {
    final channel = _Channel();
    final service = AppUpdateService(
        channel: channel, prefs: _Prefs(), eligibility: () async => false);
    await service.check(manual: true);
    await service.start();
    expect(await service.complete(), isFalse);
    expect(channel.calls, isEmpty);
    service.dispose();
  });

  test('dispose detaches handler and ignores a pending native response',
      () async {
    final channel = _Channel();
    final gate = Completer<Object?>();
    channel.onInvoke = (_) => gate.future;
    final service = AppUpdateService(
        channel: channel, prefs: _Prefs(), eligibility: () async => true);
    final pending = service.start();
    await Future<void>.delayed(Duration.zero);
    service.dispose();
    expect(channel.handler, isNull);
    gate.complete({'status': 'available'});
    await pending;
    expect(service.state.status, AppUpdateStatus.unavailable);
  });

  test('completion requires a downloaded update; errors remain retryable',
      () async {
    final channel = _Channel()
      ..onInvoke = (_) async => throw PlatformException(code: 'failed');
    final service = AppUpdateService(
        channel: channel, prefs: _Prefs(), eligibility: () async => true);
    expect(await service.complete(), isFalse);
    expect(channel.calls, isEmpty);
    await channel.emit('downloaded');
    expect(await service.complete(), isFalse);
    expect(service.state.status, AppUpdateStatus.downloaded);
    channel.onInvoke = (_) async => true;
    expect(await service.complete(), isTrue);
    service.dispose();
  });
}
