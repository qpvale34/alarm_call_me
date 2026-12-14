import 'dart:async';

import 'package:clock_analog/services/tts_service.dart';
import 'package:clock_analog/services/voice_customization_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
      'note TTS removes emoji sequences and preserves text, digits, punctuation',
      () {
    expect(
      TtsService.removeEmojiSequences('Hi 👨‍👩‍👧‍👦! 🇹🇷 Call 123 😊'),
      'Hi ! Call 123',
    );
    expect(TtsService.removeEmojiSequences('🎉👋🏽'), isEmpty);
  });

  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const engineChannel = MethodChannel('flutter_tts');
  const settingsChannel = MethodChannel('com.notecaller.app/tts_settings');
  final calls = <MethodCall>[];

  setUp(() async {
    calls.clear();
    SharedPreferences.setMockInitialValues({
      'pref_tts_system_voice_name': 'saved-system-voice',
      'pref_tts_system_voice_locale': 'tr-TR',
      'pref_tts_reading_language': 'tr',
      'pref_tts_speed_v2': 1.2,
    });
    VoiceCustomizationService().resetForTesting();
    messenger.setMockMethodCallHandler(engineChannel, (call) async {
      calls.add(call);
      return 1;
    });
  });

  tearDown(() async {
    await TtsService().stop();
    messenger.setMockMethodCallHandler(engineChannel, null);
    messenger.setMockMethodCallHandler(settingsChannel, null);
  });

  test(
    'filters by language, offline status, and installed voice data',
    () async {
      messenger.setMockMethodCallHandler(engineChannel, (call) async {
        expect(call.method, 'getVoices');
        return [
          {
            'name': 'available',
            'locale': 'ar-SA',
            'network_required': '0',
            'features': 'embeddedTts\tgender:female',
          },
          {'name': 'network', 'locale': 'ar-SA', 'network_required': '1'},
          {
            'name': 'missing',
            'locale': 'ar-SA',
            'network_required': '0',
            'features': 'embeddedTts\tnotInstalled',
          },
          {'name': 'english', 'locale': 'en-US', 'network_required': '0'},
        ];
      });
      final voices = await TtsService().getAvailableSystemVoices(
        languageFilter: 'ar',
        offlineOnly: true,
      );
      expect(voices.map((voice) => voice.name), ['available']);
      expect(voices.single.isFemale, isTrue);
    },
  );

  test(
      'labels voice traits from explicit engine data and preserves opaque variants',
      () async {
    messenger.setMockMethodCallHandler(
        engineChannel,
        (call) async => [
              {
                'name': 'tr-tr-x-tmc-local',
                'locale': 'tr-TR',
                'quality': 'high'
              },
              {'name': 'reader-female-high-pitched', 'locale': 'tr-TR'},
              {
                'name': 'reader-b',
                'locale': 'tr-TR',
                'features': 'gender=male\tpitch:low'
              },
              {
                'name': 'reader-male',
                'locale': 'tr-TR',
                'gender': 'female',
                'pitch': 'high'
              },
            ]);
    final voices = {
      for (final v in await TtsService().getAvailableSystemVoices()) v.name: v
    };
    final opaque = voices['tr-tr-x-tmc-local']!;
    expect(opaque.variantName, 'tmc');
    expect((opaque.reportedGender, opaque.reportedPitch), (null, null));
    for (final name in ['reader-female-high-pitched', 'reader-male']) {
      expect((voices[name]!.reportedGender, voices[name]!.reportedPitch),
          ('female', 'high'));
    }
    expect(
        (voices['reader-b']!.reportedGender, voices['reader-b']!.reportedPitch),
        ('male', 'low'));
  });

  test('English preview leaves Turkish call voice and tuning saved', () async {
    final tts = TtsService();
    var completions = 0;
    tts.setCompletionHandler(() => completions++);
    addTearDown(() => tts.setCompletionHandler(null));

    expect(
      await tts.previewSystemVoice(
        'Your reminder',
        languageCode: 'en',
        voice: const SystemTtsVoice(
          name: 'English voice',
          locale: 'en-GB',
          isOffline: true,
        ),
      ),
      isTrue,
    );
    expect(completions, 0);
    await tts.speakConversation(
      text: 'Hatırlatma',
      greeting: '',
      farewell: '',
      localeCode: 'tr',
    );
    expect(completions, 1);
    expect(
      calls
          .where((call) => call.method == 'setLanguage')
          .map((call) => call.arguments),
      ['en-GB', 'tr-TR'],
    );
    expect(
      calls
          .where((call) => call.method == 'setVoice')
          .map((call) => call.arguments),
      [
        {'name': 'English voice', 'locale': 'en-GB'},
        {'name': 'saved-system-voice', 'locale': 'tr-TR'},
      ],
    );
    expect(
      calls
          .where((call) => call.method == 'setSpeechRate')
          .map((call) => call.arguments),
      [0.6, 0.6],
    );
    final persisted = await VoiceCustomizationService().load(force: true);
    expect(persisted.selectedSystemVoiceName, 'saved-system-voice');
    expect(persisted.selectedSystemVoiceLocale, 'tr-TR');
  });

  test('a note voice is primed once and the next note uses the saved voice',
      () async {
    final tts = TtsService();
    const voice = ('note-voice', 'en-GB');
    await tts.prepareCall(noteVoice: voice);
    await tts.speakConversation(
        text: 'First', greeting: '', farewell: '', noteVoice: voice);
    await tts.speakConversation(text: 'Second', greeting: '', farewell: '');
    expect(
        calls
            .where((call) => call.method == 'setVoice')
            .map((call) => call.arguments),
        [
          {'name': 'note-voice', 'locale': 'en-GB'},
          {'name': 'saved-system-voice', 'locale': 'tr-TR'},
        ]);
  });

  test('removed note voice falls back before speaking', () async {
    messenger.setMockMethodCallHandler(engineChannel, (call) async {
      calls.add(call);
      if (call.method == 'setVoice' && call.arguments['name'] == 'missing') {
        return 0;
      }
      return 1;
    });
    await TtsService().speakConversation(
        text: 'Note',
        greeting: '',
        farewell: '',
        noteVoice: ('missing', 'en-GB'));
    expect(calls.where((call) => call.method == 'setVoice').last.arguments,
        {'name': 'saved-system-voice', 'locale': 'tr-TR'});
    expect(
        calls.where((call) => call.method == 'speak').last.arguments, 'Note');
  });

  test('an English call keeps the saved Turkish voice for Turkish calls',
      () async {
    final service = VoiceCustomizationService();
    final prefs = await service.load();
    await service.update(prefs.copyWith(readingLanguageMode: 'en'));
    messenger.setMockMethodCallHandler(engineChannel, (call) async {
      calls.add(call);
      if (call.method == 'getVoices') {
        return [
          {'name': 'English-local', 'locale': 'en-GB'},
          {'name': 'Turkish-local', 'locale': 'tr-TR'},
        ];
      }
      return 1;
    });

    await TtsService().speak('Your reminder');
    expect(
      calls
          .where((call) => call.method == 'setVoice')
          .map((call) => call.arguments),
      [
        {'name': 'English-local', 'locale': 'en-GB'},
      ],
    );
    expect(service.current.selectedSystemVoiceName, 'saved-system-voice');
  });

  test('stopping an interrupted preview leaves call playback running',
      () async {
    final previewStarted = Completer<void>();
    final previewFinished = Completer<int>();
    final callStarted = Completer<void>();
    final callFinished = Completer<int>();
    var stops = 0;
    messenger.setMockMethodCallHandler(engineChannel, (call) async {
      if (call.method == 'stop') stops++;
      if (call.method == 'speak') {
        if (call.arguments == 'Voice preview') {
          previewStarted.complete();
          return previewFinished.future;
        }
        callStarted.complete();
        return callFinished.future;
      }
      return 1;
    });

    final tts = TtsService();
    final preview = tts.previewSystemVoice(
      'Voice preview',
      languageCode: 'en',
      voice: const SystemTtsVoice(
        name: 'English voice',
        locale: 'en-GB',
        isOffline: true,
      ),
    );
    await previewStarted.future;
    final reminder = tts.speak('Call reminder');
    await callStarted.future;
    expect(stops, 1);

    await tts.stopPreview();
    expect(stops, 1);
    expect(tts.isSpeaking, isTrue);

    previewFinished.complete(0);
    expect(await preview, isFalse);
    expect(tts.isSpeaking, isTrue);
    callFinished.complete(1);
    await reminder;
    expect(tts.isSpeaking, isFalse);
  });

  test(
    'reports installer, fallback settings, and unavailable separately',
    () async {
      for (final entry in {
        'installScreen': AndroidTtsDataAction.installScreen,
        'settings': AndroidTtsDataAction.settings,
        'unavailable': AndroidTtsDataAction.unavailable,
      }.entries) {
        messenger.setMockMethodCallHandler(settingsChannel, (call) async {
          expect(call.method, 'installTtsData');
          return entry.key;
        });
        expect(
          await TtsService().openAndroidInstallTtsData(languageCode: 'tr'),
          entry.value,
        );
      }
    },
  );
}
