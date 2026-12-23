import 'package:clock_analog/services/tutorial_preferences.dart';
import 'package:clock_analog/view/tutorial_view/tutorial_catalog.dart';
import 'package:clock_analog/view/tutorial_view/tutorial_view.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MemAssetLoader extends AssetLoader {
  const _MemAssetLoader(this._tr);
  final Map<String, dynamic> _tr;

  @override
  Future<Map<String, dynamic>> load(String path, Locale locale) async => _tr;
}

Map<String, dynamic> _buildMockTranslations() {
  final lessons = <String, dynamic>{};
  for (final lesson in kTutorialLessons) {
    lessons[lesson.id] = <String, dynamic>{
      'title': 'Title ${lesson.id}',
      'summary': 'Summary ${lesson.id}',
      'tip': 'Tip ${lesson.id}',
      's1Title': 'Step 1 ${lesson.id}',
      's1Body': 'Body 1 ${lesson.id}',
      's2Title': 'Step 2 ${lesson.id}',
      's2Body': 'Body 2 ${lesson.id}',
      's3Title': 'Step 3 ${lesson.id}',
      's3Body': 'Body 3 ${lesson.id}',
      's4Title': 'Step 4 ${lesson.id}',
      's4Body': 'Body 4 ${lesson.id}',
    };
  }

  return <String, dynamic>{
    'tutorial': <String, dynamic>{
      'hubTitle': 'Academy',
      'hubSubtitle': 'Learn everything step by step',
      'settingsTitle': 'App Guide',
      'settingsSubtitle': 'Interactive lessons',
      'progressLabel': '{done} / {total} completed',
      'allDoneBanner': 'All done!',
      'completedBadge': 'Done',
      'resetButton': 'Reset',
      'resetTitle': 'Reset progress?',
      'resetConfirm': 'Clear all completed lessons?',
      'cancel': 'Cancel',
      'minutesShort': '{min} min',
      'easyBadge': 'Easy',
      'tipLabel': 'Tip',
      'nextStep': 'Next',
      'prevStep': 'Back',
      'finishLesson': 'Finish',
      'nextLesson': 'Next Lesson',
      'backToHub': 'Back to Hub',
      'tryItTitle': 'Try it here!',
      'tryItHint': 'Open editor from home screen.',
      'tryOpenEditor': 'Try Now',
      'premiumNote': 'Includes Premium options.',
      'doneSnack': 'Lesson completed!',
      'cat': <String, dynamic>{
        'all': 'All',
        'basics': 'Basics',
        'quick_note': 'Quick Note',
        'text_selection': 'Selection',
        'share_link': 'Links',
        'share_image': 'Images',
        'widgets': 'Widgets',
      },
      'demo': <String, dynamic>{
        'tapToTry': 'Tap a chip below',
        'selectSample1': 'Tomorrow 09:00 call mom',
        'selectSample2': 'Buy milk at 18:00',
        'actionCopy': 'Copy',
        'actionShare': 'Share',
        'actionQuickNote': 'Quick Note',
        'addedPreview': 'Added to Quick Note!',
        'quickSampleInput': 'Tomorrow 09:00 Milk',
        'quickSampleTime': 'Tomorrow · 09:00',
        'linkSampleUrl': 'https://example.com',
        'linkSampleNote': 'Check this link tomorrow',
        'widgetTabActive': 'Active',
        'widgetTabPast': 'Past',
        'widgetSample1': 'Dentist 10:00',
        'widgetSample2': 'Water plants 19:00',
        'widgetSamplePast1': 'Finished workout',
        'widgetToggleHint': 'Switch list or grid',
        'editorDeleteBtn': 'Delete',
        'editorBody': 'Sample note text',
        'trashSaved': 'Moved to Trash (undoable!)',
        'galleryLabel': 'Gallery Image',
        'multiCountLabel': '4 / 10 photos',
        'quickWidgetLabel': 'Quick Note +',
      },
      'lessons': lessons,
    },
  };
}

Widget _wrapApp(
  Widget child, {
  TextDirection textDirection = TextDirection.ltr,
}) {
  return EasyLocalization(
    supportedLocales: const [Locale('en'), Locale('tr'), Locale('ar')],
    path: 'assets/translations',
    fallbackLocale: const Locale('en'),
    startLocale: const Locale('en'),
    assetLoader: _MemAssetLoader(_buildMockTranslations()),
    saveLocale: false,
    child: NeumorphicTheme(
      theme: const NeumorphicThemeData(baseColor: Color(0xFFE0E5EC)),
      child: Builder(
        builder: (context) => MaterialApp(
          localizationsDelegates: context.localizationDelegates,
          supportedLocales: context.supportedLocales,
          locale: context.locale,
          home: Directionality(
            textDirection: textDirection,
            child: child,
          ),
        ),
      ),
    ),
  );
}

Future<void> _scrollToAndTap(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(
    finder,
    250,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await EasyLocalization.ensureInitialized();
  });

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets('hub renders progress card, category chips, and all 13 lessons',
      (tester) async {
    await tester.pumpWidget(_wrapApp(const TutorialView()));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('tutorial_progress_card')), findsOneWidget);
    expect(find.text('0 / 13 completed'), findsOneWidget);
    expect(find.byKey(const Key('tutorial_cat_all')), findsOneWidget);
    for (final cat in TutorialCategory.values) {
      expect(find.byKey(Key('tutorial_cat_${cat.key}')), findsOneWidget);
    }

    for (final lesson in kTutorialLessons) {
      final finder = find.byKey(Key('tutorial_lesson_${lesson.id}'));
      await tester.scrollUntilVisible(
        finder,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(finder, findsOneWidget);
    }
  });

  testWidgets('filtering by category shows only matching lessons',
      (tester) async {
    await tester.pumpWidget(_wrapApp(const TutorialView()));
    await tester.pumpAndSettle();

    final widgetsChip = find.byKey(const Key('tutorial_cat_widgets'));
    await tester.ensureVisible(widgetsChip);
    await tester.pumpAndSettle();
    await tester.tap(widgetsChip);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('tutorial_lesson_widget_what_is')),
        findsOneWidget);
    expect(find.byKey(const Key('tutorial_lesson_widget_how_to_add')),
        findsOneWidget);
    expect(find.byKey(const Key('tutorial_lesson_widget_main_notes')),
        findsOneWidget);
    expect(find.byKey(const Key('tutorial_lesson_widget_quick_note')),
        findsOneWidget);
    expect(find.byKey(const Key('tutorial_lesson_basics_first_note')),
        findsNothing);

    final selectionChip = find.byKey(const Key('tutorial_cat_text_selection'));
    await tester.ensureVisible(selectionChip);
    await tester.pumpAndSettle();
    await tester.tap(selectionChip);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('tutorial_lesson_select_words_sentences')),
        findsOneWidget);
    expect(
        find.byKey(const Key('tutorial_lesson_widget_what_is')), findsNothing);
  });

  testWidgets(
      'select_words_sentences interactive sample chip and Quick Note reveals preview',
      (tester) async {
    await tester.pumpWidget(_wrapApp(const TutorialView()));
    await tester.pumpAndSettle();

    await _scrollToAndTap(
      tester,
      find.byKey(const Key('tutorial_lesson_select_words_sentences')),
    );

    expect(
      find.byKey(const Key('tutorial_lesson_page_select_words_sentences')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('tutorial_demo_select_sample_1')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('tutorial_demo_action_quick_note')),
        findsOneWidget);
    await tester.tap(find.byKey(const Key('tutorial_demo_action_quick_note')));
    await tester.pumpAndSettle();

    expect(
        find.byKey(const Key('tutorial_demo_added_preview')), findsOneWidget);
  });

  testWidgets('widget_main_notes Past tab and Grid layout toggle work',
      (tester) async {
    await tester.pumpWidget(_wrapApp(const TutorialView()));
    await tester.pumpAndSettle();

    await _scrollToAndTap(
      tester,
      find.byKey(const Key('tutorial_lesson_widget_main_notes')),
    );

    expect(find.byKey(const Key('tutorial_demo_widget_list_view')),
        findsOneWidget);
    expect(find.text('Dentist 10:00'), findsOneWidget);

    await tester.tap(find.byKey(const Key('tutorial_demo_widget_tab_past')));
    await tester.pumpAndSettle();
    expect(find.text('Finished workout'), findsOneWidget);
    expect(find.text('Dentist 10:00'), findsNothing);

    await tester
        .tap(find.byKey(const Key('tutorial_demo_widget_layout_toggle')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('tutorial_demo_widget_grid_view')),
        findsOneWidget);
  });

  testWidgets(
      'completing a lesson persists completion and reset clears progress',
      (tester) async {
    final prefs = TutorialPreferences();
    await tester.pumpWidget(_wrapApp(TutorialView(preferences: prefs)));
    await tester.pumpAndSettle();

    await _scrollToAndTap(
      tester,
      find.byKey(const Key('tutorial_lesson_widget_what_is')),
    );

    // Step 1 -> Step 2 (2-step lesson)
    await tester.tap(find.byKey(const Key('tutorial_next_step_btn')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('tutorial_finish_lesson_btn')));
    await tester.pumpAndSettle();

    final completed = await prefs.loadCompletedLessons();
    expect(completed, contains('widget_what_is'));

    // Let the floating completion SnackBar dismiss so it does not obscure bottom actions.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('tutorial_back_to_hub_btn')));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.byKey(const Key('tutorial_progress_card')),
      -250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    expect(find.text('1 / 13 completed'), findsOneWidget);

    // Reset clears progress
    await tester.tap(find.byKey(const Key('tutorial_reset_btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('tutorial_reset_confirm_btn')));
    await tester.pumpAndSettle();

    expect(find.text('0 / 13 completed'), findsOneWidget);
    expect(await prefs.loadCompletedLessons(), isEmpty);
  });

  testWidgets('renders cleanly in RTL directionality', (tester) async {
    await tester.pumpWidget(
      _wrapApp(
        const TutorialView(),
        textDirection: TextDirection.rtl,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('tutorial_hub_view')), findsOneWidget);
    expect(find.byKey(const Key('tutorial_progress_card')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
