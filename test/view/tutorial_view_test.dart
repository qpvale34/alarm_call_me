import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:clock_analog/services/tts_service.dart';
import 'package:clock_analog/view/tutorial_view/call_practice.dart';
import 'package:clock_analog/view/tutorial_view/tutorial_view.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Speech implements TtsService {
  final spoken = <String>[];
  Completer<bool>? pending;
  int stops = 0;

  @override
  Future<bool> previewSystemVoice(
    String text, {
    required String languageCode,
    SystemTtsVoice? voice,
  }) {
    spoken.add(text);
    return pending?.future ?? Future.value(true);
  }

  @override
  Future<void> stopPreview() async {
    stops++;
    pending?.complete(false);
    pending = null;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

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

  testWidgets('legacy completed progress opens first new practice stage', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'tutorial_step_v2': 10});
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('practice_dictate')), findsOneWidget);
  });

  for (final locale in const [Locale('en'), Locale('tr')]) {
    testWidgets(
        'all eighteen practice stages in order (${locale.languageCode})', (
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
        [
          ('practice_dictate', false),
          ('practice_tools', false),
          ('practice_checklist', false),
          ('practice_check', false)
        ],
        [('practice_pin', false), ('practice_extras_done', false)],
        [
          ('practice_alarm', false),
          ('practice_hour', false),
          ('practice_repeat', false),
          ('practice_daily', false),
          ('practice_delivery', false),
          ('practice_schedule_save', false)
        ],
        [
          ('practice_attach', false),
          ('practice_record_source', false),
          ('practice_record_stop', false),
          ('practice_attach_save', false)
        ],
        [('practice_answer', false), ('practice_end', false)],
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
        [
          ('practice_previews_image', false),
          ('practice_previews_close', false),
          ('practice_previews_video', false),
          ('practice_previews_playback', false),
          ('practice_previews_playback', false),
          ('practice_previews_close', false),
          ('practice_previews_past', false),
          ('practice_previews_note', false),
          ('practice_previews_playback', false),
          ('practice_previews_playback', false),
          ('practice_previews_close', false),
          ('practice_previews_search', false),
          ('practice_previews_link', false),
          ('practice_previews_open_link', false),
          ('practice_previews_close', false),
        ],
        [
          ('practice_calendar', false),
          ('practice_calendar_save', false),
        ],
        [
          ('practice_share_note', false),
          ('practice_share_messages', false),
          ('practice_share_recipient', false),
          ('practice_share_send', false),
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
        if (i == 6) expect(find.text('Test note'), findsOneWidget);
        if (i == 11) {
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
        if (i == 12) {
          await _tap(tester, 'practice_card_0');
          await _tap(tester, 'practice_close_card');
          await tester.drag(find.byType(GridView), const Offset(0, -110));
          await tester.pumpAndSettle();
        }
        if (i == 15) {
          expect(find.text('tutorial.practice'.tr()), findsOneWidget);
          await _tap(tester, 'practice_previews_video');
          await _tap(tester, 'practice_previews_close');
          expect(find.byKey(const Key('tutorial_next')), findsNothing);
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
            if (key == 'practice_calendar') {
              expect(
                  find.text('tutorial.actions.eventTime'.tr()), findsOneWidget);
              expect(find.byKey(const Key('tutorial_next')), findsNothing);
            }
            if (key == 'practice_share_recipient') {
              expect(
                  find.text('tutorial.actions.recipient'.tr()), findsOneWidget);
              expect(find.textContaining('tutorial.url'.tr()), findsOneWidget);
              expect(find.textContaining('tutorial.sentence'.tr()),
                  findsOneWidget);
              expect(find.byKey(const Key('tutorial_next')), findsNothing);
            }
          }
        }
        expect(find.byKey(const Key('tutorial_next')), findsOneWidget);
        expect(find.byKey(const Key('tutorial_skip')).hitTestable(),
            findsOneWidget);
        await _tap(tester, 'tutorial_next');
        expect(
          await SharedPreferences.getInstance().then(
            (p) => p.getInt('tutorial_step_v3'),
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
          (p) => p.getInt('tutorial_step_v3'),
        ),
        0,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('calendar and share cancellations keep practice stage open',
      (tester) async {
    SharedPreferences.setMockInitialValues({'tutorial_step_v3': 16});
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('practice_calendar')), findsOneWidget);
    await _tap(tester, 'practice_calendar');
    await _tap(tester, 'practice_action_cancel');
    expect(find.byKey(const Key('practice_calendar')), findsOneWidget);
    expect(find.byKey(const Key('tutorial_next')), findsNothing);
    expect(
        (await SharedPreferences.getInstance()).getInt('tutorial_step_v3'), 16);

    await _tap(tester, 'practice_calendar');
    await _tap(tester, 'practice_calendar_save');
    await _tap(tester, 'tutorial_next');
    expect(find.byKey(const Key('practice_share_note')), findsOneWidget);
    await _tap(tester, 'practice_share_note');
    await _tap(tester, 'practice_share_messages');
    await _tap(tester, 'practice_action_cancel');
    expect(find.byKey(const Key('practice_share_note')), findsOneWidget);
    expect(find.byKey(const Key('tutorial_next')), findsNothing);
    expect(
        (await SharedPreferences.getInstance()).getInt('tutorial_step_v3'), 17);
    expect(tester.takeException(), isNull);
  });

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
        (p) => p.getInt('tutorial_step_v3'),
      ),
      7,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'answer reads the note, checks for recordings and plays the example',
      (tester) async {
    final speech = _Speech();
    var completed = false;
    await tester.pumpWidget(_app(
        home: Scaffold(
            body: CallPractice(
      speech: speech,
      onComplete: () => completed = true,
    ))));
    await tester.pumpAndSettle();
    await _tap(tester, 'practice_decline');
    expect(speech.spoken, isEmpty);
    await _tap(tester, 'practice_retry');
    await _tap(tester, 'practice_answer');
    final expected = [
      'tutorial.sample',
      'call.checkingVoiceNotes',
      'call.playingVoiceNotes',
      'tutorial.demoClip'
    ].map((key) => key.tr()).toList();
    expect(speech.spoken, expected);
    await _tap(tester, 'practice_replay');
    expect(speech.spoken, [...expected, ...expected]);
    await _tap(tester, 'practice_snooze');
    expect(completed, isFalse);
    await _tap(tester, 'practice_snooze_5');
    expect(completed, isTrue);
  });

  testWidgets('call without an attachment announces no recordings',
      (tester) async {
    final speech = _Speech();
    await tester.pumpWidget(_app(
        home: Scaffold(
            body: CallPractice(
      speech: speech,
      onComplete: () {},
    ))));
    await tester.pumpAndSettle();
    await _tap(tester, 'practice_voice_toggle');
    await _tap(tester, 'practice_answer');
    expect(speech.spoken, [
      'tutorial.sample'.tr(),
      'call.checkingVoiceNotes'.tr(),
      'call.noVoiceNotes'.tr()
    ]);
  });

  testWidgets('leaving or pausing stops the current preview and its next lines',
      (tester) async {
    final speech = _Speech()..pending = Completer<bool>();
    await tester.pumpWidget(_app(
        home: Scaffold(
            body: CallPractice(
      speech: speech,
      onComplete: () {},
    ))));
    await tester.pumpAndSettle();
    await _tap(tester, 'practice_answer');
    await _tap(tester, 'practice_pause');
    expect(speech.stops, 1);
    speech.pending = Completer<bool>();
    await _tap(tester, 'practice_pause');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    expect(speech.stops, 2);
    expect(speech.spoken, hasLength(2));
  });
}
