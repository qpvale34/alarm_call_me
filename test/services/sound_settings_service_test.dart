import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:clock_analog/services/sound_settings_service.dart';

void main() {
  final service = SoundSettingsService();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    service.resetForTesting();
  });

  test('defaults are system volume, vibration on, silent mode off, both keys',
      () {
    expect(service.current, const SoundPreferences());
    expect(service.current.ringtoneVolume, isNull);
    expect(service.current.silencesKey('volumeUp'), isTrue);
  });

  test('migrates old mute preference false to none and true to both', () async {
    SharedPreferences.setMockInitialValues({
      SoundSettingsService.prefCallVolumeMuteEnabled: false,
    });
    expect((await service.load(force: true)).silenceKey, CallSilenceKey.none);

    SharedPreferences.setMockInitialValues({
      SoundSettingsService.prefCallVolumeMuteEnabled: true,
    });
    expect((await service.load(force: true)).silenceKey, CallSilenceKey.both);
  });

  test('persists roundtrip and removes system volume', () async {
    await service.update(const SoundPreferences(
      ringtoneVolume: 0.35,
      vibrationEnabled: false,
      silentMode: true,
      silenceKey: CallSilenceKey.volumeDown,
    ));
    service.resetForTesting();
    expect(
      await service.load(force: true),
      const SoundPreferences(
        ringtoneVolume: 0.35,
        vibrationEnabled: false,
        silentMode: true,
        silenceKey: CallSilenceKey.volumeDown,
      ),
    );

    await service.update(service.current.copyWith(useSystemVolume: true));
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.containsKey(SoundSettingsService.prefSoundRingtoneVolume),
        isFalse);
  });

  test('sanitizes invalid and out-of-range volumes', () async {
    await service.update(const SoundPreferences(ringtoneVolume: 4.0));
    expect(service.current.ringtoneVolume, 1.0);
    await service.update(const SoundPreferences(ringtoneVolume: -2.0));
    expect(service.current.ringtoneVolume, 0.0);
    await service.update(const SoundPreferences(ringtoneVolume: double.nan));
    expect(service.current.ringtoneVolume, isNull);
    SharedPreferences.setMockInitialValues({
      SoundSettingsService.prefSoundRingtoneVolume: 'not-a-number',
    });
    expect((await service.load(force: true)).ringtoneVolume, isNull);
  });

  test('maps silence keys for both, individual, and none', () {
    const both = SoundPreferences(silenceKey: CallSilenceKey.both);
    expect(both.silencesKey('volumeUp'), isTrue);
    expect(both.silencesKey('volumeDown'), isTrue);
    expect(both.silencesKey('volumeMute'), isTrue);

    const up = SoundPreferences(silenceKey: CallSilenceKey.volumeUp);
    expect(up.silencesKey('volumeUp'), isTrue);
    expect(up.silencesKey('volumeDown'), isFalse);
    expect(up.silencesKey('volumeMute'), isFalse);

    const down = SoundPreferences(silenceKey: CallSilenceKey.volumeDown);
    expect(down.silencesKey('volumeDown'), isTrue);
    expect(down.silencesKey('volumeUp'), isFalse);
    expect(down.silencesKey('volumeMute'), isFalse);

    const none = SoundPreferences(silenceKey: CallSilenceKey.none);
    expect(none.silencesKey('volumeUp'), isFalse);
    expect(none.silencesKey('volumeDown'), isFalse);
    expect(none.silencesKey('volumeMute'), isFalse);
  });
}
