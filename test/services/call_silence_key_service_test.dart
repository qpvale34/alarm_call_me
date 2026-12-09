import 'dart:async';

import 'package:clock_analog/services/call_silence_key_service.dart';
import 'package:clock_analog/services/sound_settings_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.notecaller.app/call_silence_keys');
  final settings = SoundSettingsService();
  final listening = <bool>[];

  Future<void> press(String key) async {
    final reply = Completer<void>();
    binding.channelBuffers.push(
      channel.name,
      const StandardMethodCodec().encodeMethodCall(MethodCall('key', key)),
      (_) => reply.complete(),
    );
    await reply.future;
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await settings.load(force: true);
    listening.clear();
    binding.defaultBinaryMessenger.setMockMethodCallHandler(channel,
        (call) async {
      if (call.method == 'setListening') listening.add(call.arguments as bool);
      return null;
    });
  });

  tearDown(() {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
  });

  test('physical key assignments apply live and stop disables native capture',
      () async {
    final service = CallSilenceKeyService(settings: settings);
    var silences = 0;
    await service.start(() async {
      silences++;
    });
    expect(listening, [true]);
    await press('volumeUp');
    expect(silences, 1);
    await settings.update(
        settings.current.copyWith(silenceKey: CallSilenceKey.volumeDown));
    await press('volumeUp');
    await press('volumeMute');
    expect(silences, 1);
    await press('volumeDown');
    expect(silences, 2);
    await settings
        .update(settings.current.copyWith(silenceKey: CallSilenceKey.none));
    await press('volumeDown');
    await press('unknown');
    expect(silences, 2);
    await service.stop();
    expect(listening, [true, false]);
  });

  test('disposing before settings load completes never enables capture',
      () async {
    final service = CallSilenceKeyService(settings: settings);
    final starting = service.start(() async {});
    await service.stop();
    await starting;
    expect(listening, isEmpty);
  });
  test('disposing an old call cannot disable a newer call key listener',
      () async {
    final first = CallSilenceKeyService(settings: settings);
    final second = CallSilenceKeyService(settings: settings);
    var firstSilences = 0;
    var secondSilences = 0;
    await first.start(() async {
      firstSilences++;
    });
    await second.start(() async {
      secondSilences++;
    });
    await first.stop();
    await press('volumeDown');
    expect(firstSilences, 0);
    expect(secondSilences, 1);
    expect(listening, [true, true]);
    await second.stop();
    expect(listening, [true, true, false]);
  });
}
