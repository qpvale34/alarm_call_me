import 'package:clock_analog/services/tts_service.dart';
import 'package:clock_analog/services/voice_customization_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('emoji sanitizer preserves words, punctuation, and ordinary digits', () {
    expect(
      TtsService.removeEmojiSequences(
        'Meet 👩🏽‍💻 at 10:30 ⏰, room 2️⃣! 🇹🇷 👍🏽',
      ),
      'Meet at 10:30 , room !',
    );
    expect(TtsService.removeEmojiSequences('left🙂right'), 'left right');
  });

  test('saved note uses current phrases without the legacy speech delay',
      () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'pref_tts_pre_delay_ms': 3000,
      'pref_tts_speak_greeting': true,
      'pref_tts_custom_greeting': 'Hello 👋',
      'pref_tts_custom_farewell': 'Goodbye 🙋‍♀️',
    });
    final preferences = VoiceCustomizationService();
    preferences.resetForTesting();

    final spoken = <String>[];
    var voiceLookups = 0;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(const MethodChannel('flutter_tts'), (
      call,
    ) async {
      if (call.method == 'getVoices') {
        voiceLookups++;
        return <Object>[];
      }
      if (call.method == 'speak') spoken.add(call.arguments.toString());
      return 1;
    });
    addTearDown(() async {
      await TtsService().stop();
      messenger.setMockMethodCallHandler(
        const MethodChannel('flutter_tts'),
        null,
      );
    });

    final tts = TtsService();
    await tts.prepareCall();
    Future<void> readSavedNote() => tts
        .speakConversation(
          text: 'Actual 📝 note',
          greeting: 'Default greeting',
          farewell: 'Default farewell',
        )
        .timeout(const Duration(seconds: 2));
    await readSavedNote();
    expect(spoken, ['Hello', 'Actual note', 'Goodbye']);
    expect(voiceLookups, 1);

    spoken.clear();
    await preferences.update(preferences.current.copyWith(
      customGreeting: '',
      customFarewell: '',
      autoRepeatCount: 2,
    ));
    await readSavedNote();
    expect(spoken,
        ['Default greeting', 'Actual note', 'Actual note', 'Default farewell']);

    spoken.clear();
    await preferences
        .update(preferences.current.copyWith(speakGreetingEnabled: false));
    await readSavedNote();
    expect(spoken, ['Actual note', 'Actual note']);
  });

  test('conversation preserves checklist lines and drops emoji-only phrases',
      () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'pref_tts_speak_greeting': true,
      'pref_tts_custom_greeting': '👋',
      'pref_tts_custom_farewell': '🎉',
    });
    final preferences = VoiceCustomizationService();
    preferences.resetForTesting();

    final spoken = <String>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(const MethodChannel('flutter_tts'), (
      call,
    ) async {
      if (call.method == 'getVoices') return <Object>[];
      if (call.method == 'speak') spoken.add(call.arguments.toString());
      return 1;
    });
    addTearDown(() async {
      await TtsService().stop();
      messenger.setMockMethodCallHandler(
        const MethodChannel('flutter_tts'),
        null,
      );
    });

    await TtsService().speakConversation(
      text: '- [ ] Buy milk 🥛\n- [x] Call mom 📞',
      greeting: 'Default hello',
      farewell: 'Default bye',
    );

    expect(spoken, ['Buy milk. Call mom']);
  });
}
