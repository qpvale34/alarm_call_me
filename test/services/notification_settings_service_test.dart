import 'package:clock_analog/services/notification_settings_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel(
    'com.notecaller.app/notification_settings',
  );
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final service = NotificationSettingsService();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    service.resetForTesting();
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('uncustomized notification settings have defined defaults', () async {
    final settings = await service.load();
    expect(settings.soundEnabled, isTrue);
    expect(settings.soundUri, isNull);
    expect(settings.soundName, isNull);
    expect(settings.vibrationEnabled, isTrue);
    expect(settings.showTitle, isTrue);
    expect(settings.showContent, isTrue);
    expect(settings.lockScreenContent, isTrue);
    expect(settings.headsUp, isTrue);
    expect(settings.badge, isTrue);
  });

  test('concurrent updates persist both changes before native calls', () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      final storage = await SharedPreferences.getInstance();
      await storage.reload();
      expect(storage.getBool('pref_notification_sound_enabled'), isFalse);
      expect(storage.getBool('pref_notification_heads_up'), isFalse);
      return true;
    });

    final sound = service.update(
      (current) => current.copyWith(soundEnabled: false),
    );
    final headsUp = service.update(
      (current) => current.copyWith(headsUp: false),
    );
    expect(await service.preview(title: 'Sample title', body: 'Sample body'),
        isTrue);
    expect(await service.openSystemSettings(), isTrue);
    await Future.wait([sound, headsUp]);

    expect(calls.map((call) => call.method), ['preview', 'openSystemSettings']);
    expect(calls.first.arguments, {
      'title': 'Sample title',
      'body': 'Sample body',
    });
    expect(calls.last.arguments, isNull);
    service.resetForTesting();
    final loaded = await service.load(force: true);
    expect(loaded.soundEnabled, isFalse);
    expect(loaded.headsUp, isFalse);
  });

  test('picker seeds current sound, preserves cancellation and resets',
      () async {
    const uri = 'content://media/internal/audio/media/42';
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return calls.length == 1
          ? {'cancelled': false, 'uri': uri, 'name': 'Bell'}
          : {'cancelled': true, 'uri': null, 'name': null};
    });

    expect(await service.pickSound(), NotificationSoundPickResult.selected);
    expect(calls.first.arguments, {'uri': null});
    expect(await service.pickSound(), NotificationSoundPickResult.cancelled);
    expect(calls.last.arguments, {'uri': uri});
    final loaded = await service.load(force: true);
    expect(loaded.soundUri, uri);
    expect(loaded.soundName, 'Bell');

    await service.update((current) => current.copyWith(clearSound: true));
    expect(service.current.soundUri, isNull);
    expect(service.current.soundName, isNull);
    final storage = await SharedPreferences.getInstance();
    expect(storage.containsKey('pref_notification_sound_uri'), isFalse);
    expect(storage.containsKey('pref_notification_sound_name'), isFalse);
  });

  test('Android errors and unavailable platform produce explicit results',
      () async {
    expect(
      await service.pickSound(),
      NotificationSoundPickResult.unavailable,
    );
    messenger.setMockMethodCallHandler(channel, (call) async {
      throw PlatformException(code: 'unavailable');
    });
    expect(
      await service.pickSound(),
      NotificationSoundPickResult.unavailable,
    );
    expect(await service.preview(title: 'Title', body: 'Body'), isNull);
    expect(await service.openSystemSettings(), isFalse);
    expect(service.current.soundUri, isNull);

    messenger.setMockMethodCallHandler(channel, (call) async => false);
    expect(await service.preview(title: 'Title', body: 'Body'), isFalse);
  });
}
