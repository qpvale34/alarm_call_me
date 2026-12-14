import 'package:clock_analog/services/tts_service.dart';
import 'package:clock_analog/services/voice_customization_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('VoiceCustomizationService', () {
    test('migrates legacy Arabic reading mode and keeps selected system voice',
        () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'pref_tts_reading_language': 'ar',
        'pref_tts_system_voice_name': 'arabic-installed-voice',
        'pref_tts_system_voice_locale': 'ar-SA',
      });
      final service = VoiceCustomizationService();
      service.resetForTesting();

      final migrated = await service.load(force: true);

      expect(migrated.readingLanguageMode, 'auto');
      expect(migrated.selectedSystemVoiceName, 'arabic-installed-voice');
      expect(migrated.selectedSystemVoiceLocale, 'ar-SA');
      expect(
        UserCustomizationPreferences(readingLanguageMode: 'ar')
            .sanitized()
            .readingLanguageMode,
        'auto',
      );
    });

    test('persists, clamps, and resets all voice & call preferences', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final service = VoiceCustomizationService();
      service.resetForTesting();

      await service.update(
        const UserCustomizationPreferences(
          selectedSystemVoiceName: 'tr-tr-x-tmc-local',
          selectedSystemVoiceLocale: 'tr-TR',
          offlineSystemVoicesOnly: false,
          readingLanguageMode: 'en',
          speechSpeed: 9.9, // clamped -> 1.6
          speechPitch: 0.1, // clamped -> 0.7
          speechVolume: 0.0, // clamped -> 0.2
          autoRepeatCount: 9, // clamped -> 3
          autoStartReadingOnAnswer: false,
          speakGreetingEnabled: true,
          customGreeting: '  Selam!  ',
          customFarewell: '  Görüşürüz  ',
          snoozePresets: <int>[30, 5, 5, 999, -2], // sanitized -> [5, 30]
          hapticsEnabled: false,
          volumeButtonMutesCall: false,
          confirmExitCall: false,
          defaultContactId: 'doctor',
          defaultRingtonePath: 'assets/audio/tune.mp3',
          autoFocusContentOnNewNote: false,
          showInfoBannerInEditor: false,
          titleColorPalette: NoteTextColorPalette.rose,
        ),
      );

      service.resetForTesting();
      final reloaded = await service.load(force: true);

      expect(reloaded.selectedSystemVoiceName, 'tr-tr-x-tmc-local');
      expect(reloaded.selectedSystemVoiceLocale, 'tr-TR');
      expect(reloaded.offlineSystemVoicesOnly, isFalse);
      expect(reloaded.readingLanguageMode, 'en');
      expect(reloaded.speechSpeed, 1.6);
      expect(reloaded.speechPitch, 0.7);
      expect(reloaded.speechVolume, 0.2);
      expect(reloaded.autoRepeatCount, 3);
      expect(reloaded.autoStartReadingOnAnswer, isFalse);
      expect(reloaded.speakGreetingEnabled, isTrue);
      expect(reloaded.customGreeting, 'Selam!');
      expect(reloaded.customFarewell, 'Görüşürüz');
      expect(reloaded.snoozePresets, <int>[5, 30]);
      expect(reloaded.hapticsEnabled, isFalse);
      expect(reloaded.volumeButtonMutesCall, isFalse);
      expect(reloaded.confirmExitCall, isFalse);
      expect(reloaded.defaultContactId, 'doctor');
      expect(reloaded.defaultRingtonePath, 'assets/audio/tune.mp3');
      expect(reloaded.autoFocusContentOnNewNote, isFalse);
      expect(reloaded.showInfoBannerInEditor, isFalse);
      expect(reloaded.titleColorPalette, NoteTextColorPalette.rose);
      expect(reloaded.systemTtsRate, closeTo(0.8, 0.001));

      await service.resetToDefaults();
      expect(service.current.snoozePresets, <int>[5, 10, 15]);
      expect(service.current.defaultContactId, 'assistant');
      expect(service.current.titleColorPalette, NoteTextColorPalette.turquoise);
    });
  });

  group('SystemTtsVoice helpers', () {
    test('infers offline vs network Android system voices accurately', () {
      expect(
        TtsService.inferIsOfflineVoiceForTest(
          <String, dynamic>{'network_required': '0'},
          'tr-tr-x-tmc-local',
        ),
        isTrue,
      );
      expect(
        TtsService.inferIsOfflineVoiceForTest(
          <String, dynamic>{'network_required': '1'},
          'tr-tr-x-tmc-network',
        ),
        isFalse,
      );
      expect(
        TtsService.inferIsOfflineVoiceForTest(
          <String, dynamic>{},
          'en-us-x-sfg-network',
        ),
        isFalse,
      );
      const voice = SystemTtsVoice(
        name: 'tr-tr-x-tmc-local',
        locale: 'tr-TR',
        isOffline: true,
      );
      expect(voice.languageCode, 'tr');
      expect(voice.friendlyLabel, contains('Offline'));
    });
  });
}
