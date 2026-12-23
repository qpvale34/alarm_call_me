import 'dart:convert';
import 'dart:io';

import 'package:clock_analog/view/tutorial_view/tutorial_view.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _JsonLoader extends AssetLoader {
  const _JsonLoader();

  @override
  Future<Map<String, dynamic>> load(String path, Locale locale) async =>
      (jsonDecode(
        File('assets/translations/${locale.languageCode}.json')
            .readAsStringSync(),
      ) as Map<String, dynamic>);
}

Widget _app({
  Locale locale = const Locale('en'),
  Widget home = const TutorialView(),
}) =>
    EasyLocalization(
      supportedLocales: const [Locale('en'), Locale('tr')],
      path: 'assets/translations',
      fallbackLocale: const Locale('en'),
      startLocale: locale,
      assetLoader: const _JsonLoader(),
      saveLocale: false,
      child: NeumorphicTheme(
        theme: const NeumorphicThemeData(baseColor: Color(0xFFE0E5EC)),
        child: Builder(
          builder: (context) => MaterialApp(
            localizationsDelegates: context.localizationDelegates,
            supportedLocales: context.supportedLocales,
            locale: context.locale,
            home: home,
          ),
        ),
      ),
    );

Future<void> _tap(WidgetTester tester, String key) async {
  final finder = find.byKey(Key(key));
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _longPress(WidgetTester tester, String key) async {
  final finder = find.byKey(Key(key));
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.longPress(finder);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
  });

  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('skipping mid-exercise returns home and preserves progress',
      (tester) async {
    SharedPreferences.setMockInitialValues({'tutorial_step_v2': 3});
    await tester.pumpWidget(_app(
      locale: const Locale('tr'),
      home: const Scaffold(key: Key('home')),
    ));
    await tester.pumpAndSettle();
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    void openTutorial() {
      navigator
          .push<void>(MaterialPageRoute(builder: (_) => const TutorialView()));
    }

    openTutorial();
    await tester.pumpAndSettle();
    await _tap(tester, 'practice_share');
    expect(find.byKey(const Key('practice_target')), findsOneWidget);
    expect(find.text('Atla'), findsOneWidget);
    await _tap(tester, 'tutorial_skip');
    expect(find.byKey(const Key('home')), findsOneWidget);
    expect(find.byType(TutorialView), findsNothing);

    openTutorial();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('practice_share')), findsOneWidget);
    await _tap(tester, 'tutorial_skip');
  });

  for (final locale in const [Locale('en'), Locale('tr')]) {
    testWidgets('all ten practice stages in order (${locale.languageCode})', (
      tester,
    ) async {
      if (locale.languageCode == 'tr') {
        await tester.binding.setSurfaceSize(const Size(320, 680));
        addTearDown(() => tester.binding.setSurfaceSize(null));
      }
      await tester.pumpWidget(_app(locale: locale));
      await tester.pumpAndSettle();
      expect(
          find.text(locale.languageCode == 'tr'
              ? 'Uygulayarak öğren'
              : 'Learn by doing'),
          findsOneWidget);
      Future<void> action(String key, {bool hold = false}) async {
        if (hold) {
          await _longPress(tester, key);
        } else {
          await _tap(tester, key);
        }
      }

      final stages = <List<(String, bool)>>[
        [
          ('practice_new', false),
          ('practice_text', false),
          ('practice_save', false),
        ],
        [('practice_delete', false), ('practice_confirm', false)],
        [
          ('practice_selection', true),
          ('practice_target', false),
          ('practice_save', false),
        ],
        [
          ('practice_share', false),
          ('practice_target', false),
          ('practice_save', false),
        ],
        [
          ('practice_image_0', false),
          ('practice_image_1', false),
          ('practice_share', false),
          ('practice_target', false),
          ('practice_save', false),
        ],
        [('practice_home', true), ('practice_widgets', false)],
        [('practice_main', false)],
        [('practice_add', false)],
        [
          ('practice_quick', false),
          ('practice_time', false),
          ('practice_save', false),
        ],
        [
          ('practice_voice', false),
          ('practice_mic', false),
          ('practice_stop', false),
          ('practice_voice_save', false),
        ],
      ];
      for (var i = 0; i < stages.length; i++) {
        expect(find.text(locale.languageCode == 'tr' ? 'Atla' : 'Skip'),
            findsOneWidget);
        expect(
            find.textContaining(locale.languageCode == 'tr'
                ? 'Ayarlar → Uygulayarak öğren'
                : 'Settings → Learn by doing'),
            findsOneWidget);
        expect(find.byKey(const Key('tutorial_next')), findsNothing);
        if (i == 1) expect(find.text('Test note'), findsOneWidget);
        if (i == 6) {
          final preview = tester.widget<Image>(find.descendant(
              of: find.byKey(const Key('practice_main')),
              matching: find.byType(Image)));
          final asset =
              (preview.image as ResizeImage).imageProvider as AssetImage;
          expect(
              asset.assetName,
              endsWith(locale.languageCode == 'tr'
                  ? 'drawable-tr-nodpi/widget_preview_image.png'
                  : 'drawable-nodpi/widget_preview_image.png'));
        }
        if (i == 7) {
          await _tap(tester, 'practice_card_0');
          await _tap(tester, 'practice_close_card');
          await tester.drag(find.byType(GridView), const Offset(0, -110));
          await tester.pumpAndSettle();
        }
        for (final (key, hold) in stages[i]) {
          if (key == 'practice_text') {
            await _tap(tester, key);
            await tester.enterText(
              find.byKey(const Key('practice_text')),
              'Test note',
            );
            await tester.pumpAndSettle();
          } else {
            await action(key, hold: hold);
          }
        }
        expect(find.byKey(const Key('tutorial_next')), findsOneWidget);
        expect(find.byKey(const Key('tutorial_skip')).hitTestable(),
            findsOneWidget);
        await _tap(tester, 'tutorial_next');
        expect(
          await SharedPreferences.getInstance().then(
            (p) => p.getInt('tutorial_step_v2'),
          ),
          i + 1,
        );
      }
      expect(find.byKey(const Key('tutorial_restart')), findsOneWidget);
      expect(find.text(locale.languageCode == 'tr' ? 'Kapat' : 'Close'),
          findsOneWidget);
      await _tap(tester, 'tutorial_restart');
      expect(
        await SharedPreferences.getInstance().then(
          (p) => p.getInt('tutorial_step_v2'),
        ),
        0,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('resume, back, and narrow layout persist safely', (tester) async {
    SharedPreferences.setMockInitialValues({'tutorial_step_v2': 3});
    await tester.binding.setSurfaceSize(const Size(320, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('practice_share')), findsOneWidget);
    await _tap(tester, 'tutorial_back');
    expect(find.byKey(const Key('practice_selection')), findsOneWidget);
    expect(
      await SharedPreferences.getInstance().then(
        (p) => p.getInt('tutorial_step_v2'),
      ),
      2,
    );
    expect(tester.takeException(), isNull);
  });
}
