import 'dart:convert';
import 'package:clock_analog/services/audio_record_service.dart';
import 'package:clock_analog/view/note_view/quick_voice_note_view.dart';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:clock_analog/services/premium_service.dart';
import 'package:clock_analog/services/quick_note_preferences.dart';
import 'package:clock_analog/services/voice_customization_service.dart';
import 'package:clock_analog/view/note_view/natural_quick_note_view.dart';
import 'package:clock_analog/utils/chrono_turkish_parser.dart';
import 'package:clock_analog/model/note_model.dart';
import 'package:clock_analog/services/alarm_coordinator.dart';
import 'package:clock_analog/services/home_widget_sync_helper.dart';
import 'package:clock_analog/view_model/database_helper/note_db_helper.dart';
import 'package:clock_analog/view_model/bloc/note_bloc/note_cubit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart'
    show Neumorphic, NeumorphicButton;
import 'package:intl/intl.dart';

class _MemoryDb extends NoteDbHelper {
  _MemoryDb() : super.forTesting();
  final notes = <String, NoteModel>{};
  @override
  Future<NoteModel> insert(NoteModel note) async {
    notes[note.id] = note;
    return note;
  }

  @override
  Future<int> updateAlarmState(NoteModel note) async {
    notes[note.id] = note;
    return 1;
  }

  @override
  Future<List<NoteModel>> getAll() async => notes.values.toList();
}

class _NoOpAlarm extends AlarmCoordinator {
  @override
  Future<AlarmCommandResult<DateTime>> scheduleTrackedNote(
    NoteModel note, {
    DateTime? now,
    bool replaceExisting = true,
  }) async =>
      const AlarmCommandResult<DateTime>(value: null);
}

class _NoOpWidget extends HomeWidgetSyncHelper {
  @override
  Future<void> scheduleUpdate(
    List<NoteModel> Function() notesProvider, [
    BuildContext? context,
    bool force = false,
  ]) async {}
}

class _TestRecorder implements AudioRecordService {
  @override
  Future<bool> startRecording() async => true;
  @override
  Future<String?> stopRecording() async => 'recording.m4a';
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _CapturePremium extends PremiumService {
  bool allowed = false;
  @override
  bool get ready => true;
  @override
  bool get unlocked => allowed;
  @override
  Future<void> initialize() async {}
}

void main() {
  setUpAll(() async {
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('home_widget'),
      (_) async => true,
    );
    SharedPreferences.setMockInitialValues({'premium_unlocked': true});
    await PremiumService.instance.initialize();
  });
  for (final paid in [false, true]) {
    testWidgets(
        'quick voice saves one recording, support only when free (paid=$paid)',
        (tester) async {
      final premium = _CapturePremium()..allowed = paid;
      addTearDown(premium.dispose);
      final db = _MemoryDb();
      final cubit = NoteCubit(
          dbHelper: db,
          alarmCoordinator: _NoOpAlarm(),
          widgetSyncHelper: _NoOpWidget());
      addTearDown(cubit.close);
      final nav = GlobalKey<NavigatorState>();
      await tester.pumpWidget(BlocProvider.value(
          value: cubit,
          child: MaterialApp(navigatorKey: nav, home: const Scaffold())));
      final result = showDialog<NoteModel>(
          context: nav.currentContext!,
          builder: (_) => QuickVoiceNoteView(
              premiumService: premium, recorder: _TestRecorder()));
      await tester.pumpAndSettle();
      Future<void> tap(String key) async {
        final button = find.byKey(Key(key));
        await tester.ensureVisible(button);
        await tester.pumpAndSettle();
        await tester.tap(button);
        await tester.pumpAndSettle();
      }

      await tap('quick_voice_record');
      await tap('quick_voice_record');
      expect(find.byKey(const Key('support_dialog')), findsNothing);
      await tap('quick_voice_save');
      if (!paid) {
        expect(db.notes, isEmpty);
        expect(find.byKey(const Key('support_dialog')), findsOneWidget);
        nav.currentState!.pop();
        await tester.pumpAndSettle();
        expect(db.notes, isEmpty);
        await tap('quick_voice_save');
        await tap('support_skip');
      }
      expect(find.byKey(const Key('support_dialog')), findsNothing);
      expect(db.notes, hasLength(1));
      expect(find.byType(QuickVoiceNoteView), findsNothing);
      expect((await result)!.voiceNotePath, 'recording.m4a');
    });
  }
  testWidgets('free shared capture opens immediately and can be dismissed',
      (tester) async {
    final premium = _CapturePremium();
    final nav = GlobalKey<NavigatorState>();
    await tester
        .pumpWidget(MaterialApp(navigatorKey: nav, home: const Scaffold()));
    final result = showDialog<NoteModel>(
        context: nav.currentContext!,
        builder: (_) => NaturalQuickNoteView(
            premiumService: premium,
            initialText: 'yarın saat 10 faturayı öde',
            initialImagePaths: const ['shared/photo.jpg']));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('support_dialog')), findsNothing);
    expect(find.byKey(const Key('natural_quick_note_input')), findsOneWidget);
    expect(find.byKey(const Key('natural_quick_note_save')), findsOneWidget);
    nav.currentState!.pop();
    await tester.pumpAndSettle();
    expect(await result, isNull);
    expect(find.byType(NaturalQuickNoteView), findsNothing);
  });

  testWidgets(
      'shared draft survives dismissing support and saves once for free',
      (tester) async {
    final premium = _CapturePremium();
    final db = _MemoryDb();
    final cubit = NoteCubit(
        dbHelper: db,
        alarmCoordinator: _NoOpAlarm(),
        widgetSyncHelper: _NoOpWidget());
    addTearDown(cubit.close);
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(BlocProvider.value(
        value: cubit,
        child: MaterialApp(navigatorKey: nav, home: const Scaffold())));
    const raw = 'yarın saat 10 faturayı öde https://example.com';
    final result = showDialog<NoteModel>(
        context: nav.currentContext!,
        builder: (_) => NaturalQuickNoteView(
            premiumService: premium,
            initialText: raw,
            initialImagePaths: const ['shared/photo.jpg']));
    await tester.pumpAndSettle();
    expect(db.notes, isEmpty);
    expect(find.byKey(const Key('premium-reward-dialog')), findsNothing);
    final input = tester
        .widget<TextField>(find.byKey(const Key('natural_quick_note_input')));
    expect(input.controller!.text, raw);
    expect(find.byKey(const Key('natural_quick_note_image_0')), findsOneWidget);
    expect(db.notes, isEmpty);
    await tester.scrollUntilVisible(
      find.byKey(const Key('natural_quick_note_save')),
      180,
      scrollable: find
          .descendant(
            of: find.byType(NaturalQuickNoteView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('natural_quick_note_save')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('support_dialog')), findsOneWidget);
    expect(db.notes, isEmpty);
    nav.currentState!.pop();
    await tester.pumpAndSettle();
    expect(input.controller!.text, raw);
    expect(db.notes, isEmpty);
    await tester.tap(find.byKey(const Key('natural_quick_note_save')));
    await tester.pumpAndSettle();
    final skip = find.byKey(const Key('support_skip'));
    await tester.ensureVisible(skip);
    await tester.tap(skip);
    await tester.pumpAndSettle();
    expect(db.notes, hasLength(1));
    final note = await result;
    expect(db.notes, hasLength(1));
    expect(note!.alarmSyncState, AlarmSyncState.ready);
    expect(note.imagePaths, ['shared/photo.jpg']);
    expect(note.links, ['https://example.com']);
  });

  testWidgets('quick note hint starts closed and toggling keeps the draft',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: BlocProvider(
        create: (_) => NoteCubit(),
        child: const NaturalQuickNoteView(),
      ),
    ));
    await tester.pumpAndSettle();
    final info = find.byKey(const Key('natural_quick_note_hint_toggle'));
    final speed = find.byKey(const Key('quick_note_speed'));
    final close = find.byIcon(Icons.close_rounded);
    expect(
        find.descendant(of: speed, matching: find.byIcon(Icons.speed_rounded)),
        findsOneWidget);
    expect(tester.widget(speed), isNot(isA<Neumorphic>()));
    expect(find.descendant(of: info, matching: find.byType(Neumorphic)),
        findsNothing);
    expect(tester.getCenter(speed).dx, lessThan(tester.getCenter(info).dx));
    expect(tester.getCenter(info).dx, lessThan(tester.getCenter(close).dx));
    expect(tester.getCenter(info).dy, tester.getCenter(close).dy);
    final hint = find.byKey(const Key('natural_quick_note_hint'));
    final input = find.byKey(const Key('natural_quick_note_input'));
    expect(hint, findsNothing);
    Finder buttonIcon(IconData icon) =>
        find.descendant(of: info, matching: find.byIcon(icon));
    expect(tester.widget<IconButton>(info).color, isNull);
    expect(find.byKey(const Key('quick_note_dictate')), findsOneWidget);
    expect(buttonIcon(Icons.info_outline_rounded), findsOneWidget);
    expect(buttonIcon(Icons.expand_more_rounded), findsNothing);
    await tester.enterText(input, 'Toplantı');
    await tester.tap(info);
    await tester.pumpAndSettle();
    expect(hint, findsOneWidget);
    expect(buttonIcon(Icons.info_rounded), findsOneWidget);
    expect(buttonIcon(Icons.expand_less_rounded), findsNothing);
    await tester.tap(info);
    await tester.pumpAndSettle();
    expect(hint, findsNothing);
    expect(buttonIcon(Icons.expand_more_rounded), findsNothing);
    expect(tester.widget<TextField>(input).controller!.text, 'Toplantı');
  });

  testWidgets('renders natural quick note controls and themed input', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: BlocProvider(
          create: (_) => NoteCubit(),
          child: const NaturalQuickNoteView(),
        ),
      ),
    );
    await tester.pump();
    await tester.binding.setSurfaceSize(const Size(280, 640));
    await tester.pump();
    expect(tester.takeException(), isNull);
    addTearDown(() => tester.binding.setSurfaceSize(null));

    expect(find.byType(Dialog), findsOneWidget);
    expect(find.byKey(const Key('natural_quick_note_input')), findsOneWidget);
    final closeFinder = find.byKey(const Key('natural_quick_note_close'));
    final close = tester.widget<IconButton>(closeFinder);
    expect(close.constraints!.minWidth, 48);
    expect(close.constraints!.minHeight, 48);
    expect(
        close.tooltip,
        MaterialLocalizations.of(tester.element(closeFinder))
            .closeButtonTooltip);
    expect(find.byKey(const Key('natural_quick_note_close_surface')),
        findsOneWidget);
    const deliveryKey = Key('natural_quick_note_delivery');
    final deliveryFrame = find.byWidgetPredicate(
      (widget) => widget is Neumorphic && widget.child?.key == deliveryKey,
    );
    final save = find.byKey(const Key('natural_quick_note_save'));
    expect(deliveryFrame, findsOneWidget);
    expect(save, findsOneWidget);
    final deliveryStyle = tester.widget<Neumorphic>(deliveryFrame).style;
    final saveStyle = tester.widget<NeumorphicButton>(save).style;
    expect(saveStyle, deliveryStyle);
    expect(
      find.byKey(const Key('natural_quick_note_color_turquoise')),
      findsOneWidget,
    );
    expect(find.byType(ChoiceChip), findsNothing);
    expect(find.byType(Switch), findsOneWidget);
    final scheduleIcon =
        tester.widget<Icon>(find.byIcon(Icons.add_alarm_rounded));
    expect(scheduleIcon.color, NoteTextColorPalette.rose.lightAccent);

    await tester.enterText(
      find.byKey(const Key('natural_quick_note_input')),
      "yarın saat 10'da faturayı öde",
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('quickNote.preview'), findsOneWidget);
    expect(find.byKey(const Key('natural_quick_note_preview')), findsOneWidget);

    final toggle = find.byType(Switch);
    await tester.ensureVisible(deliveryFrame);
    await tester.pumpAndSettle();
    final toggleBounds = tester.getRect(toggle);
    final frameBounds = tester.getRect(deliveryFrame);
    expect(frameBounds.contains(toggleBounds.topLeft), isTrue);
    expect(frameBounds.contains(toggleBounds.bottomRight), isTrue);
    expect(toggleBounds.height, lessThan(tester.getSize(toggle).height));
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(toggle).value, isFalse);
  });

  testWidgets('image only note saves attachment without using path as text',
      (tester) async {
    final db = _MemoryDb();
    final cubit = NoteCubit(
      dbHelper: db,
      alarmCoordinator: _NoOpAlarm(),
      widgetSyncHelper: _NoOpWidget(),
    );
    addTearDown(cubit.close);
    await tester.pumpWidget(MaterialApp(
      home: BlocProvider.value(
        value: cubit,
        child: const NaturalQuickNoteView(
            initialImagePaths: ['/private/shared_images/a.jpg']),
      ),
    ));
    await tester.pump();
    expect(find.byKey(const Key('natural_quick_note_images')), findsOneWidget);
    final save = find.byKey(const Key('natural_quick_note_save'));
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pump(const Duration(seconds: 2));
    final note = db.notes.values.single;
    expect(note.imagePaths, ['/private/shared_images/a.jpg']);
    expect(note.textContent, isNull);
  });

  testWidgets(
    'initial text is editable and immediately previews its schedule',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: const NaturalQuickNoteView(
            initialText: 'Yarın saat 10:15 faturayı öde',
          ),
        ),
      );
      await tester.pump();
      final field = tester.widget<TextField>(
        find.byKey(const Key('natural_quick_note_input')),
      );
      expect(field.controller!.text, 'Yarın saat 10:15 faturayı öde');
      expect(find.text('quickNote.preview'), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('natural_quick_note_input')),
        'Günlük plan: faturayı takip et',
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(field.controller!.text, isNotEmpty);
    },
  );

  testWidgets('preview states when date and time are missing', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: const NaturalQuickNoteView(initialText: 'sabahları su iç'),
      ),
    );
    await tester.pump();
    expect(find.textContaining('quickNote.missingDate'), findsNothing);
    expect(find.textContaining('quickNote.missingTime'), findsOneWidget);
    expect(find.textContaining('quickNote.repeatDaily'), findsOneWidget);
  });

  testWidgets('daily repeat with a date does not report missing date',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: const NaturalQuickNoteView(
          initialText: 'yarın sabahları 9da su iç',
        ),
      ),
    );
    await tester.pump();
    expect(find.textContaining('quickNote.missingDate'), findsNothing);
  });

  test('unscheduled quick note uses parser-owned daily 10:00 fallback', () {
    final ref = DateTime(2026, 12, 1, 18, 30);
    final fallback = ChronoTurkishParser.defaultDailyTen(ref);
    expect(fallback, DateTime(2026, 12, 2, 10));
  });

  testWidgets('undated preview and saved reminder use the configured time',
      (tester) async {
    const time = TimeOfDay(hour: 16, minute: 45);
    expect(await QuickNotePreferences.save(time), isTrue);
    final prefs = await SharedPreferences.getInstance();
    addTearDown(() => prefs.remove(QuickNotePreferences.storageKey));
    final db = _MemoryDb();
    final cubit = NoteCubit(
      dbHelper: db,
      alarmCoordinator: _NoOpAlarm(),
      widgetSyncHelper: _NoOpWidget(),
    );
    addTearDown(cubit.close);
    final expected = ChronoTurkishParser.nextDailyReminder(time: (16, 45));
    await tester.pumpWidget(
      MaterialApp(
        home: BlocProvider.value(
          value: cubit,
          child: const NaturalQuickNoteView(
            initialText: 'alışveriş listesini yaz',
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.textContaining('quickNote.daily'), findsOneWidget);
    expect(
      find.textContaining(DateFormat.yMMMd('en_US').add_Hm().format(expected)),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('natural_quick_note_save')));
    await tester.pump(const Duration(seconds: 2));
    expect(db.notes, hasLength(1));
    expect(db.notes.values.single.alarmTime, expected);
  });

  testWidgets('past fallback preview matches the saved effective time',
      (tester) async {
    final db = _MemoryDb();
    final cubit = NoteCubit(
      dbHelper: db,
      alarmCoordinator: _NoOpAlarm(),
      widgetSyncHelper: _NoOpWidget(),
    );
    addTearDown(cubit.close);
    final expected = ChronoTurkishParser.defaultDailyTen();
    await tester.pumpWidget(
      MaterialApp(
        home: BlocProvider.value(
          value: cubit,
          child: const NaturalQuickNoteView(
            initialText: '2025-01-01 arşive bak',
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.textContaining('quickNote.daily'), findsOneWidget);
    expect(
      find.textContaining(DateFormat.yMMMd('en_US').add_Hm().format(expected)),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('natural_quick_note_save')));
    await tester.pump(const Duration(seconds: 2));
    expect(db.notes, hasLength(1));
    expect(db.notes.values.single.alarmTime, expected);
  });

  testWidgets(
    'saves parsed fields, notification delivery, and selected color',
    (tester) async {
      final db = _MemoryDb();
      final cubit = NoteCubit(
        dbHelper: db,
        alarmCoordinator: _NoOpAlarm(),
        widgetSyncHelper: _NoOpWidget(),
      );
      addTearDown(cubit.close);
      await tester.pumpWidget(
        MaterialApp(
          home: BlocProvider.value(
            value: cubit,
            child: const NaturalQuickNoteView(),
          ),
        ),
      );

      await tester.enterText(
        find.byKey(const Key('natural_quick_note_input')),
        'Günlük plan: faturayı takip et',
      );
      await tester.tap(find.byType(Switch));
      await tester.pump();
      await tester.tap(find.byKey(const Key('natural_quick_note_color_rose')));
      await tester.ensureVisible(
        find.byKey(const Key('natural_quick_note_save')),
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('natural_quick_note_save')));
      await tester.pump(const Duration(seconds: 2));

      expect(db.notes, hasLength(1));
      final note = db.notes.values.single;
      expect(note.deliveryMode, NoteDeliveryMode.notification);
      expect(note.colorPalette, 'rose');
      expect(note.repeatDays, const [-1]);
      expect(note.textContent, contains('faturayı takip et'));
      expect(note.alarmTime.hour, 10);
    },
  );

  testWidgets('saves tomorrow 10:15 as one-shot call with derived title', (
    tester,
  ) async {
    final db = _MemoryDb();
    final cubit = NoteCubit(
      dbHelper: db,
      alarmCoordinator: _NoOpAlarm(),
      widgetSyncHelper: _NoOpWidget(),
    );
    addTearDown(cubit.close);
    await tester.pumpWidget(
      MaterialApp(
        home: BlocProvider.value(
          value: cubit,
          child: const NaturalQuickNoteView(),
        ),
      ),
    );

    await tester.enterText(
      find.byKey(const Key('natural_quick_note_input')),
      'Yarın saat 10:15 faturayı öde https://example.com/2026/12/15 https://example.com/2026/12/15',
    );
    await tester.pump();
    await tester.ensureVisible(
      find.byKey(const Key('natural_quick_note_save')),
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('natural_quick_note_save')));
    await tester.pump(const Duration(seconds: 2));

    expect(db.notes, hasLength(1));
    final note = db.notes.values.single;
    final tomorrow = DateTime.now().add(const Duration(days: 1));
    expect(note.title, 'faturayı öde');
    expect(note.textContent, contains('faturayı öde'));
    expect(note.textContent, contains('https://example.com/2026/12/15'));
    expect(note.links, ['https://example.com/2026/12/15']);
    expect(note.deliveryMode, NoteDeliveryMode.call);
    expect(note.repeatDays, isNull);
    expect(note.alarmTime.year, tomorrow.year);
    expect(note.alarmTime.month, tomorrow.month);
    expect(note.alarmTime.day, tomorrow.day);
    expect(note.alarmTime.hour, 10);
    expect(note.alarmTime.minute, 15);
  });

  testWidgets('previews and saves weekly natural-language repetition', (
    tester,
  ) async {
    final db = _MemoryDb();
    final cubit = NoteCubit(
      dbHelper: db,
      alarmCoordinator: _NoOpAlarm(),
      widgetSyncHelper: _NoOpWidget(),
    );
    addTearDown(cubit.close);
    await tester.pumpWidget(
      MaterialApp(
        home: BlocProvider.value(
          value: cubit,
          child: const NaturalQuickNoteView(),
        ),
      ),
    );

    await tester.enterText(
      find.byKey(const Key('natural_quick_note_input')),
      "her pazartesi saat 9'da maç var",
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('quickNote.repeatWeekly'), findsOneWidget);

    await tester.ensureVisible(
      find.byKey(const Key('natural_quick_note_save')),
    );
    await tester.tap(find.byKey(const Key('natural_quick_note_save')));
    await tester.pump(const Duration(seconds: 2));

    expect(db.notes, hasLength(1));
    expect(db.notes.values.single.repeatDays, const [0]);
    expect(db.notes.values.single.alarmTime.hour, 9);
  });

  testWidgets(
      'dialog neumorphic outer padding is zero and listView padding and clip are correct',
      (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: BlocProvider(
          create: (_) => NoteCubit(),
          child: const NaturalQuickNoteView(),
        ),
      ),
    );
    await tester.pump();

    final dialogNeumorphic = tester.widget<Neumorphic>(
      find
          .descendant(
              of: find.byType(Dialog), matching: find.byType(Neumorphic))
          .first,
    );
    expect(dialogNeumorphic.padding, EdgeInsets.zero);

    final listView = tester.widget<ListView>(find.byType(ListView));
    expect(listView.padding, const EdgeInsets.fromLTRB(20, 14, 20, 18));
    expect(find.byType(ClipRRect), findsWidgets);

    // Verify preview card sits strictly inside dialog bounds with shadow margin
    await tester.enterText(
      find.byKey(const Key('natural_quick_note_input')),
      "bugün saat 15'te toplantı",
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('natural_quick_note_preview')), findsOneWidget);

    final dialogRect = tester.getRect(find.byType(Dialog));
    final previewRect =
        tester.getRect(find.byKey(const Key('natural_quick_note_preview')));
    expect(previewRect.left >= dialogRect.left + 16, isTrue);
    expect(previewRect.right <= dialogRect.right - 16, isTrue);
    expect(tester.takeException(), isNull);
  });

  test('quick note hints keep the time and explain how to change it', () {
    String hint(String language) {
      final data = jsonDecode(
        File('assets/translations/$language.json').readAsStringSync(),
      ) as Map<String, dynamic>;
      return (data['quickNote'] as Map<String, dynamic>)['hint'] as String;
    }

    final tr = hint('tr');
    final en = hint('en');
    expect(tr, isNot(contains('Hatırlatmayı tarih ve saatiyle yazın')));
    expect(en, isNot(contains('Write a reminder with a date and time')));
    expect(tr, contains('{time}'));
    expect(en, contains('{time}'));
    expect(tr, contains('ayarlardan değiştirilebilir.'));
    expect(en, contains('in Settings.'));
    expect(tr, endsWith('bildirim şeklinde hatırlatılır.'));
    expect(en, endsWith('all but the first are delivered as notifications.'));
  });
}
