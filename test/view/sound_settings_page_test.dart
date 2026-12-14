import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart';
import 'dart:convert';
import 'dart:io';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:clock_analog/services/sound_settings_service.dart';
import 'package:clock_analog/services/voice_customization_service.dart';
import 'package:clock_analog/view/settings_view/sound_settings_page.dart';

class _TranslationsLoader extends AssetLoader {
  const _TranslationsLoader(this.translations);
  final Map<String, Map<String, dynamic>> translations;

  @override
  Future<Map<String, dynamic>> load(String path, Locale locale) async =>
      translations[locale.languageCode]!;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final sound = SoundSettingsService();

  final translations = <String, Map<String, dynamic>>{};
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
    for (final locale in ['tr', 'en']) {
      translations[locale] = jsonDecode(
        await File('assets/translations/$locale.json').readAsString(),
      ) as Map<String, dynamic>;
    }
  });

  Widget app({bool rtl = false, double scale = 1}) => EasyLocalization(
        supportedLocales: const [Locale('tr'), Locale('en')],
        path: 'assets/translations',
        startLocale: rtl ? const Locale('en') : const Locale('tr'),
        saveLocale: false,
        assetLoader: _TranslationsLoader(translations),
        child: NeumorphicTheme(
          theme: const NeumorphicThemeData(baseColor: Color(0xFFE0E5EC)),
          child: Builder(
              builder: (context) => MaterialApp(
                    locale: context.locale,
                    supportedLocales: context.supportedLocales,
                    localizationsDelegates: context.localizationDelegates,
                    builder: (context, child) => MediaQuery(
                      data: MediaQuery.of(context)
                          .copyWith(textScaler: TextScaler.linear(scale)),
                      child: child!,
                    ),
                    home: SoundSettingsPage(soundService: sound),
                  )),
        ),
      );

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    sound.resetForTesting();
    await sound.update(const SoundPreferences());
    await VoiceCustomizationService().load(force: true);
  });

  Future<void> reveal(WidgetTester tester, Finder finder) async {
    await tester.scrollUntilVisible(finder, 250,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
  }

  testWidgets(
      'volume slider, vibration, silence and key choices update preferences',
      (tester) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(find.byType(Slider), findsNothing);
    await tester.tap(find.descendant(
      of: find.byKey(const Key('sound_follow_system_volume')),
      matching: find.byType(Switch),
    ));
    await tester.pumpAndSettle();
    expect(sound.current.ringtoneVolume, 0.7);
    expect(find.byType(Slider), findsOneWidget);
    final slider = find.byType(Slider);
    await tester.drag(slider, const Offset(-80, 0));
    await tester.pumpAndSettle();
    expect(sound.current.ringtoneVolume, lessThan(0.7));
    final vibration = find.byKey(const Key('sound_vibration_switch'));
    await reveal(tester, vibration);
    await tester.tap(vibration);
    await tester.pumpAndSettle();
    expect(sound.current.vibrationEnabled, isFalse);
    final silent = find.byKey(const Key('sound_silent_switch'));
    await reveal(tester, silent);
    await tester.tap(silent);
    await tester.pumpAndSettle();
    expect(sound.current.silentMode, isTrue);
    final key = find.byKey(const Key('sound_key_volumeDown'));
    await reveal(tester, key);
    await tester.tap(key);
    await tester.pumpAndSettle();
    expect(sound.current.silenceKey, CallSilenceKey.volumeDown);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('sound page supports narrow English layout and larger text',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(app(rtl: true, scale: 1.5));
    await tester.pumpAndSettle();
    final key = find.byKey(const Key('sound_key_both'));
    await reveal(tester, key);
    expect(key, findsOneWidget);
    expect(Directionality.of(tester.element(key)), TextDirection.ltr);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
