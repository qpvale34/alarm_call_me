import 'dart:convert';
import 'dart:io';

import 'package:clock_analog/services/premium_service.dart';
import 'package:clock_analog/services/tts_service.dart';
import 'package:clock_analog/services/voice_customization_service.dart';
import 'package:clock_analog/view/settings_view/voice_and_customization_panel.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MemAssetLoader extends AssetLoader {
  const _MemAssetLoader(this._tr);
  final Map<String, dynamic> _tr;

  @override
  Future<Map<String, dynamic>> load(String path, Locale locale) async => _tr;
}

late Map<String, dynamic> _trJson;

Widget _wrapPanel(Widget panel) {
  return EasyLocalization(
    supportedLocales: const <Locale>[Locale('tr'), Locale('en'), Locale('ar')],
    path: 'assets/translations',
    fallbackLocale: const Locale('tr'),
    startLocale: const Locale('tr'),
    assetLoader: _MemAssetLoader(_trJson),
    saveLocale: false,
    child: NeumorphicTheme(
      theme: const NeumorphicThemeData(baseColor: Color(0xFFE0E5EC)),
      child: Builder(
        builder: (ctx) => MaterialApp(
          localizationsDelegates: ctx.localizationDelegates,
          supportedLocales: ctx.supportedLocales,
          locale: ctx.locale,
          theme: ThemeData(
            useMaterial3: true,
            scaffoldBackgroundColor: const Color(0xFFE0E5EC),
          ),
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: panel,
            ),
          ),
        ),
      ),
    ),
  );
}

class _SystemTts extends Fake implements TtsService {
  String? spokenLanguage;
  String? spokenText;
  SystemTtsVoice? spokenVoice;
  String? installedLanguage;
  int settingsOpened = 0;

  @override
  Future<bool> previewSystemVoice(
    String text, {
    required String languageCode,
    SystemTtsVoice? voice,
  }) async {
    spokenLanguage = languageCode;
    spokenText = text;
    spokenVoice = voice;
    return true;
  }

  @override
  Future<AndroidTtsDataAction> openAndroidInstallTtsData({
    String? languageCode,
  }) async {
    installedLanguage = languageCode;
    return AndroidTtsDataAction.installScreen;
  }

  @override
  Future<bool> openAndroidTtsSettings() async {
    settingsOpened++;
    return true;
  }
}

class _LockedVoicePremium extends PremiumService {
  @override
  bool get ready => true;

  @override
  bool get unlocked => false;

  @override
  Future<void> initialize() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    _trJson = jsonDecode(
      File('assets/translations/tr.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    await EasyLocalization.ensureInitialized();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await VoiceCustomizationService().load(force: true);
  });

  Future<void> tapKey(WidgetTester tester, String key) async {
    final finder = find.byKey(Key(key));
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets('device reader previews the chosen language without Premium', (
    tester,
  ) async {
    final tts = _SystemTts();
    final prefs = VoiceCustomizationService();
    await tester.pumpWidget(
      _wrapPanel(
        VoiceAndCustomizationPanel(
          prefsService: prefs,
          ttsService: tts,
          premiumService: _LockedVoicePremium(),
          section: VoiceCustomizationSection.voiceAndTest,
          systemVoicesLoader: ({
            String? languageFilter,
            bool offlineOnly = false,
          }) async =>
              const [],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Cihaz sesleri'), findsOneWidget);
    await tapKey(tester, 'live_test_voice_button');
    expect(tts.spokenLanguage, 'tr');
    expect(find.byType(SnackBar), findsNothing);
    expect(find.textContaining('Önizleme oynatıldı'), findsNothing);
    expect(
      tts.spokenText,
      'Saat üçte eczaneye uğrayıp ilacını almayı unutma.',
    );
    await tapKey(tester, 'reading_lang_en');
    expect(prefs.current.readingLanguageMode, 'en');
    await tapKey(tester, 'live_test_voice_button');
    expect(tts.spokenLanguage, 'en');
    expect(tts.spokenText,
        'Your train leaves at nine. Remember to take your ticket.');

    await tapKey(tester, 'preview_lang_ar');
    await tapKey(tester, 'install_android_tts_data_btn');
    expect(tts.installedLanguage, 'ar');
    await tapKey(tester, 'open_android_tts_settings_btn');
    expect(tts.settingsOpened, 1);
    await tapKey(tester, 'live_test_voice_button');
    expect(tts.spokenLanguage, 'ar');
    expect(
        tts.spokenText, 'موعدك غدًا في المكتبة. تذكّر أن تحضر كتابك المفضّل.');
    expect(prefs.current.readingLanguageMode, 'en');
  });

  testWidgets('reader phrases persist together on save and survive reopening',
      (tester) async {
    final prefs = VoiceCustomizationService();
    Future<void> openReader() async {
      await tester.pumpWidget(_wrapPanel(VoiceAndCustomizationPanel(
        prefsService: prefs,
        ttsService: _SystemTts(),
        section: VoiceCustomizationSection.voiceAndTest,
        systemVoicesLoader: (
                {String? languageFilter, bool offlineOnly = false}) async =>
            const [],
      )));
      await tester.pumpAndSettle();
    }

    await openReader();
    await tapKey(tester, 'speak_greeting_switch');
    final greeting = find.byKey(const Key('custom_greeting_field'));
    final farewell = find.byKey(const Key('custom_farewell_field'));
    await tester.ensureVisible(greeting);
    await tester.enterText(greeting, 'Merhaba');
    await tester.ensureVisible(farewell);
    await tester.enterText(farewell, 'İyi günler');
    expect(prefs.current.customGreeting, isEmpty);
    expect(prefs.current.customFarewell, isEmpty);
    await tapKey(tester, 'save_reader_phrases_btn');
    await tester.pumpWidget(const SizedBox.shrink());
    await prefs.load(force: true);
    await openReader();
    expect(tester.widget<TextField>(greeting).controller!.text, 'Merhaba');
    expect(tester.widget<TextField>(farewell).controller!.text, 'İyi günler');
  });

  testWidgets(
    'offline female status uses each language and confirmed metadata',
    (tester) async {
      const voices = [
        SystemTtsVoice(name: 'local-tr', locale: 'tr-TR', isOffline: true),
        SystemTtsVoice(
          name: 'local-en',
          locale: 'en-US',
          isOffline: true,
          gender: 'female',
        ),
        SystemTtsVoice(
          name: 'network-ar',
          locale: 'ar-SA',
          isOffline: false,
          gender: 'female',
        ),
      ];
      final prefs = VoiceCustomizationService();
      final tts = _SystemTts();
      await tester.pumpWidget(
        _wrapPanel(
          VoiceAndCustomizationPanel(
            prefsService: prefs,
            ttsService: tts,
            section: VoiceCustomizationSection.voiceAndTest,
            systemVoicesLoader: ({
              String? languageFilter,
              bool offlineOnly = false,
            }) async =>
                voices,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('Cihaz Türkçe için çevrimdışı kadın sesi bildirmedi.'),
        findsOneWidget,
      );
      await tapKey(tester, 'reading_lang_en');
      expect(
        find.text('English çevrimdışı kadın sesi mevcut.'),
        findsOneWidget,
      );
      await tapKey(tester, 'pick_system_voice_tile');
      expect(find.byKey(const Key('system_voice_local-tr')), findsNothing);
      await tapKey(tester, 'system_voice_local-en');
      expect(prefs.current.selectedSystemVoiceName, 'local-en');
      expect(prefs.current.selectedSystemVoiceLocale, 'en-US');
      await tapKey(tester, 'live_test_voice_button');
      expect(tts.spokenVoice?.name, 'local-en');

      await tapKey(tester, 'preview_lang_ar');
      expect(
        find.text('Cihaz العربية için çevrimdışı kadın sesi bildirmedi.'),
        findsOneWidget,
      );
      expect(prefs.current.selectedSystemVoiceName, 'local-en');
    },
  );
}
