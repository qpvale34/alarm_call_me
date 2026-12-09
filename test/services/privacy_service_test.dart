import 'dart:async';

import 'package:clock_analog/services/privacy_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('test/privacy');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const lockPreference = 'privacy_lock_enabled';

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('persisted opt-in survives an unavailable native channel', () async {
    SharedPreferences.setMockInitialValues({lockPreference: true});
    final service = PrivacyService(channel: channel);
    addTearDown(service.dispose);

    final initialization = service.initialize();
    expect(identical(service.initialize(), initialization), isTrue);
    await initialization;

    expect(service.isReady, isTrue);
    expect(service.isEnabled, isTrue);
    expect(service.isLocked, isTrue);
    expect(service.widgetMode, WidgetPrivacyMode.hidden);
    expect(
        await service.unlock(reason: 'Unlock test', cancel: 'Cancel'), isFalse);
    expect(service.isLocked, isTrue);
  });

  test('cancelled enable never persists a lock or mutates native state',
      () async {
    SharedPreferences.setMockInitialValues({});
    final methods = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      methods.add(call.method);
      return switch (call.method) {
        'getEnabled' || 'authenticate' => false,
        'getWidgetPrivacyMode' => 'full',
        _ => throw StateError('Unexpected native mutation'),
      };
    });
    final service = PrivacyService(channel: channel);
    addTearDown(service.dispose);

    expect(
      await service.setLockEnabled(true,
          reason: 'Enable test', cancel: 'Cancel'),
      isFalse,
    );
    expect(service.isEnabled, isFalse);
    expect(service.isLocked, isFalse);
    expect(methods, ['getEnabled', 'getWidgetPrivacyMode', 'authenticate']);
    expect((await SharedPreferences.getInstance()).containsKey(lockPreference),
        isFalse);
  });

  test(
      'cancelled disable preserves opt-in and relocks after a background transition',
      () async {
    SharedPreferences.setMockInitialValues({});
    final secondAuth = Completer<bool>();
    final disabling = Completer<void>();
    final nativeWrites = <bool>[];
    var prompts = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'getEnabled':
          return false;
        case 'getWidgetPrivacyMode':
          return 'full';
        case 'authenticate':
          prompts++;
          if (prompts == 1) return true;
          disabling.complete();
          return secondAuth.future;
        case 'setLockEnabled':
          nativeWrites.add(call.arguments['enabled'] as bool);
          return true;
      }
      throw StateError('Unexpected call ${call.method}');
    });
    final service = PrivacyService(channel: channel);
    addTearDown(service.dispose);

    expect(
      await service.setLockEnabled(true, reason: 'Enable', cancel: 'Cancel'),
      isTrue,
    );
    expect(service.isLocked, isFalse);

    final disabled =
        service.setLockEnabled(false, reason: 'Disable', cancel: 'Cancel');
    await disabling.future;
    service.onBackgrounded();
    secondAuth.complete(false);

    expect(await disabled, isFalse);
    expect(service.isLocked, isTrue);
    expect(service.isEnabled, isTrue);
    expect(nativeWrites, [true]);
    expect((await SharedPreferences.getInstance()).getBool(lockPreference),
        isTrue);
  });

  test('simultaneous unlock calls share a single authentication', () async {
    SharedPreferences.setMockInitialValues({lockPreference: true});
    final response = Completer<bool>();
    final called = Completer<void>();
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'getEnabled':
          return true;
        case 'getWidgetPrivacyMode':
          return 'full';
        case 'authenticate':
          expect(call.arguments, {'reason': 'Unlock test', 'cancel': 'Cancel'});
          called.complete();
          return response.future;
      }
      throw StateError('Unexpected call ${call.method}');
    });
    final service = PrivacyService(channel: channel);
    addTearDown(service.dispose);

    final first = service.unlock(reason: 'Unlock test', cancel: 'Cancel');
    final second = service.unlock(reason: 'Unlock test', cancel: 'Cancel');
    await called.future;

    expect(service.authenticationInProgress, isTrue);
    expect(service.isLocked, isTrue);
    response.complete(true);
    expect(await Future.wait([first, second]), [true, true]);
    expect(service.authenticationInProgress, isFalse);
    expect(service.isLocked, isFalse);
  });

  test(
      'successful widget change updates listeners and rejected change retains mode',
      () async {
    SharedPreferences.setMockInitialValues({});
    messenger.setMockMethodCallHandler(
        channel,
        (call) async => switch (call.method) {
              'getEnabled' => false,
              'getWidgetPrivacyMode' => 'full',
              'setWidgetPrivacy' => call.arguments['mode'] == 'titleOnly',
              _ => throw StateError('Unexpected call ${call.method}'),
            });
    final service = PrivacyService(channel: channel);
    addTearDown(service.dispose);
    await service.initialize();
    final observed = <WidgetPrivacyMode>[];
    service.addListener(() => observed.add(service.widgetMode));

    expect(await service.setWidgetMode(WidgetPrivacyMode.titleOnly), isTrue);
    expect(await service.setWidgetMode(WidgetPrivacyMode.hidden), isFalse);
    expect(service.widgetMode, WidgetPrivacyMode.titleOnly);
    expect(observed, [WidgetPrivacyMode.titleOnly]);
  });
}
