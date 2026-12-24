import 'dart:convert';
import 'dart:io';

import 'package:clock_analog/model/note_model.dart';
import 'package:clock_analog/services/alarm_coordinator.dart';
import 'package:clock_analog/services/home_widget_sync_helper.dart';
import 'package:clock_analog/services/premium_service.dart';
import 'package:clock_analog/services/voice_customization_service.dart';
import 'package:clock_analog/view/home_view/home_view.dart';
import 'package:clock_analog/view/note_view/active_notes_view.dart';
import 'package:clock_analog/view/note_view/natural_quick_note_view.dart';
import 'package:clock_analog/view/note_view/note_editor_view.dart';
import 'package:clock_analog/view/note_view/past_notes_view.dart';
import 'package:clock_analog/view_model/bloc/note_bloc/note_cubit.dart';
import 'package:clock_analog/view_model/bloc/theme_bloc/theme_cubit.dart';
import 'package:clock_analog/view_model/database_helper/note_db_helper.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MemoryAssetLoader extends AssetLoader {
  const _MemoryAssetLoader(this._translations);

  final Map<String, dynamic> _translations;

  @override
  Future<Map<String, dynamic>> load(String path, Locale locale) async {
    return _translations;
  }
}

class _FakeNoteDb extends NoteDbHelper {
  _FakeNoteDb() : super.forTesting();

  final Map<String, NoteModel> store = {};
  final Set<String> trashedIds = {};
  final Set<String> deletedIds = {};

  @override
  Future<List<NoteModel>> getAll() async => store.values.toList();

  @override
  Future<NoteModel?> getById(String id) async => store[id];

  @override
  Future<NoteModel> insert(NoteModel note) async {
    store[note.id] = note;
    return note;
  }

  @override
  Future<int> update(NoteModel note) async {
    store[note.id] = note;
    return 1;
  }

  @override
  Future<int> updateAlarmState(NoteModel note) async {
    if (!store.containsKey(note.id)) return 0;
    store[note.id] = note;
    return 1;
  }

  @override
  Future<bool> moveToTrash(NoteModel note, {DateTime? deletedAt}) async {
    store.remove(note.id);
    trashedIds.add(note.id);
    return true;
  }

  @override
  Future<int> delete(String id) async {
    store.remove(id);
    deletedIds.add(id);
    return 1;
  }
}

class _FakeAlarmCoordinator extends AlarmCoordinator {
  @override
  Future<AlarmCommandResult<DateTime>> scheduleTrackedNote(
    NoteModel note, {
    DateTime? now,
    bool replaceExisting = true,
  }) async {
    return const AlarmCommandResult<DateTime>(value: null);
  }

  @override
  Future<void> cancelNote(NoteModel note) async {}
}

class _NoOpWidgetSync extends HomeWidgetSyncHelper {
  @override
  Future<void> scheduleUpdate(
    List<NoteModel> Function() notesProvider, [
    BuildContext? context,
    bool force = false,
  ]) async {}
}

class _TrackingNoteCubit extends NoteCubit {
  _TrackingNoteCubit({
    required super.dbHelper,
    required super.alarmCoordinator,
    required super.widgetSyncHelper,
  });

  final List<String> deleteNoteCalls = [];

  @override
  Future<bool> deleteNote(String id) {
    deleteNoteCalls.add(id);
    return super.deleteNote(id);
  }
}

class _UnlockedPremium extends PremiumService {
  @override
  bool get ready => true;

  @override
  bool get unlocked => true;

  @override
  Future<void> initialize() async {}
}

Map<String, dynamic> _trTranslations = <String, dynamic>{};

Widget _buildLocalizedApp({
  required NoteCubit cubit,
  required GlobalKey<NavigatorState> navKey,
  required Widget home,
}) {
  const surface = Color(0xFFE0E5EC);
  return EasyLocalization(
    supportedLocales: const [Locale('tr'), Locale('en'), Locale('ar')],
    path: 'assets/translations',
    fallbackLocale: const Locale('tr'),
    startLocale: const Locale('tr'),
    assetLoader: _MemoryAssetLoader(_trTranslations),
    saveLocale: false,
    child: BlocProvider<NoteCubit>.value(
      value: cubit,
      child: NeumorphicTheme(
        theme: const NeumorphicThemeData(baseColor: surface),
        child: Builder(
          builder: (context) => MaterialApp(
            navigatorKey: navKey,
            localizationsDelegates: context.localizationDelegates,
            supportedLocales: context.supportedLocales,
            locale: context.locale,
            theme: ThemeData(
              useMaterial3: true,
              scaffoldBackgroundColor: surface,
              colorScheme: ColorScheme.fromSeed(seedColor: Colors.pink),
            ),
            home: home,
          ),
        ),
      ),
    ),
  );
}

void main() {
  setUpAll(() async {
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('home_widget'),
      (_) async => true,
    );
    SharedPreferences.setMockInitialValues(<String, Object>{
      'premium_unlocked': true,
    });
    _trTranslations = jsonDecode(
      File('assets/translations/tr.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    await EasyLocalization.ensureInitialized();
    await initializeDateFormatting('tr');
    await initializeDateFormatting('en');
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'premium_unlocked': true,
    });
    VoiceCustomizationService().resetForTesting();
  });

  testWidgets('free editor offers support on every save and skip persists',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final service = PremiumService(
      ownerCode: 'fixture',
      purchaseProductId: '',
      publishEntitlement: (_) async {},
    );
    addTearDown(service.dispose);
    await service.initialize();
    final db = _FakeNoteDb();
    final existing = NoteModel(
      id: 'free-save',
      title: 'Polis',
      textContent: 'Başlangıç',
      contactId: 'police',
      contactName: 'Polis',
      contactImagePath: 'assets/images/police.webp',
      alarmTime: DateTime(2099, 7, 10, 9, 30),
      alarmId: 42,
    );
    db.store[existing.id] = existing;
    final cubit = _TrackingNoteCubit(
      dbHelper: db,
      alarmCoordinator: _FakeAlarmCoordinator(),
      widgetSyncHelper: _NoOpWidgetSync(),
    );
    addTearDown(cubit.close);
    await cubit.loadNotes();
    final navKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(_buildLocalizedApp(
      cubit: cubit,
      navKey: navKey,
      home: const Scaffold(body: Text('Root')),
    ));
    await tester.pumpAndSettle();
    for (final content in ['İlk kayıt', 'İkinci kayıt']) {
      final before = db.store[existing.id]!;
      String? savedId;
      navKey.currentState!
          .push(MaterialPageRoute<String>(
            builder: (_) =>
                NoteEditorView(existingNote: before, premiumService: service),
          ))
          .then((id) => savedId = id);
      await tester.pumpAndSettle();
      await tester.enterText(
          find.byKey(const Key('note_editor_content_field')), content);
      final save = find.byKey(const Key('note_editor_save_button'));
      await tester.ensureVisible(save);
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('support_ad')), findsOneWidget);
      expect(find.byKey(const Key('support_premium')), findsOneWidget);
      expect(db.store[existing.id]!.textContent, before.textContent);
      final skip = find.byKey(const Key('support_skip'));
      await tester.ensureVisible(skip);
      await tester.tap(skip);
      await tester.pumpAndSettle();
      expect(find.byType(NoteEditorView), findsNothing);
      expect(savedId, existing.id);
      expect(db.store[existing.id]!.textContent, content);
      expect(service.unlocked, isFalse);
    }
  });

  testWidgets(
    'Add mode: delete button visible and empty draft pops directly without dialog',
    (tester) async {
      final db = _FakeNoteDb();
      final cubit = _TrackingNoteCubit(
        dbHelper: db,
        alarmCoordinator: _FakeAlarmCoordinator(),
        widgetSyncHelper: _NoOpWidgetSync(),
      );
      addTearDown(cubit.close);
      final navKey = GlobalKey<NavigatorState>();

      await tester.pumpWidget(
        _buildLocalizedApp(
          cubit: cubit,
          navKey: navKey,
          home: const Scaffold(body: Text('Root')),
        ),
      );
      await tester.pumpAndSettle();

      navKey.currentState!.push(
        MaterialPageRoute<bool>(builder: (_) => const NoteEditorView()),
      );
      await tester.pumpAndSettle();

      final deleteBtn = find.byKey(const Key('note_editor_delete_btn'));
      expect(deleteBtn, findsOneWidget);
      expect(
        find.descendant(of: deleteBtn, matching: find.byType(Text)),
        findsNothing,
      );
      final deleteSurfaceFinder = find.descendant(
        of: deleteBtn,
        matching: find.byKey(const Key('note_editor_delete_surface')),
      );
      expect(deleteSurfaceFinder, findsOneWidget);
      final deleteSurface = tester.widget<Neumorphic>(deleteSurfaceFinder);
      expect(deleteSurface.style?.boxShape, const NeumorphicBoxShape.circle());

      await tester.tap(deleteBtn);
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(NoteEditorView), findsNothing);
      expect(cubit.deleteNoteCalls, isEmpty);
    },
  );

  testWidgets(
    'Add mode with text: delete confirms, cancel keeps open, confirm pops without deleteNote',
    (tester) async {
      final db = _FakeNoteDb();
      final cubit = _TrackingNoteCubit(
        dbHelper: db,
        alarmCoordinator: _FakeAlarmCoordinator(),
        widgetSyncHelper: _NoOpWidgetSync(),
      );
      addTearDown(cubit.close);
      final navKey = GlobalKey<NavigatorState>();

      await tester.pumpWidget(
        _buildLocalizedApp(
          cubit: cubit,
          navKey: navKey,
          home: const Scaffold(body: Text('Root')),
        ),
      );
      await tester.pumpAndSettle();

      navKey.currentState!.push(
        MaterialPageRoute<bool>(builder: (_) => const NoteEditorView()),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('note_editor_content_field')),
        'Taslak not metni',
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('note_editor_delete_btn')));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsOneWidget);
      expect(
        find.byKey(const Key('note_editor_delete_confirm')),
        findsOneWidget,
      );

      // Cancel keeps editor open
      await tester.tap(
        find.text(_trTranslations['picker']['cancel'] as String),
      );
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(NoteEditorView), findsOneWidget);
      expect(cubit.deleteNoteCalls, isEmpty);

      // Confirm pops without calling deleteNote
      await tester.tap(find.byKey(const Key('note_editor_delete_btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('note_editor_delete_confirm')));
      await tester.pumpAndSettle();

      expect(find.byType(NoteEditorView), findsNothing);
      expect(cubit.deleteNoteCalls, isEmpty);
    },
  );

  testWidgets(
    'Edit mode: delete button visible, cancel keeps open, confirm calls deleteNote and pops',
    (tester) async {
      final db = _FakeNoteDb();
      final existing = NoteModel(
        id: 'edit-delete-1',
        title: 'Silinecek Not',
        textContent: 'Detaylar',
        contactId: 'assistant',
        contactName: 'Dijital Asistan',
        alarmTime: DateTime(2099, 7, 10, 9, 30),
        alarmId: 42,
      );
      db.store[existing.id] = existing;

      final cubit = _TrackingNoteCubit(
        dbHelper: db,
        alarmCoordinator: _FakeAlarmCoordinator(),
        widgetSyncHelper: _NoOpWidgetSync(),
      );
      addTearDown(cubit.close);
      await cubit.loadNotes();
      final navKey = GlobalKey<NavigatorState>();

      await tester.pumpWidget(
        _buildLocalizedApp(
          cubit: cubit,
          navKey: navKey,
          home: const Scaffold(body: Text('Root')),
        ),
      );
      await tester.pumpAndSettle();

      navKey.currentState!.push(
        MaterialPageRoute<bool>(
          builder: (_) => NoteEditorView(existingNote: existing),
        ),
      );
      await tester.pumpAndSettle();

      final deleteBtn = find.byKey(const Key('note_editor_delete_btn'));
      expect(deleteBtn, findsOneWidget);

      await tester.tap(deleteBtn);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);

      // Cancel keeps editor open and does not delete
      await tester.tap(
        find.text(_trTranslations['picker']['cancel'] as String),
      );
      await tester.pumpAndSettle();

      expect(find.byType(NoteEditorView), findsOneWidget);
      expect(cubit.deleteNoteCalls, isEmpty);
      expect(db.store.containsKey(existing.id), isTrue);

      // Confirm deletes via NoteCubit.deleteNote and pops
      await tester.tap(deleteBtn);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('note_editor_delete_confirm')));
      await tester.pumpAndSettle();

      expect(cubit.deleteNoteCalls, [existing.id]);
      expect(db.store.containsKey(existing.id), isFalse);
      expect(db.trashedIds.contains(existing.id), isTrue);
      expect(find.byType(NoteEditorView), findsNothing);
    },
  );

  testWidgets(
    'NaturalQuickNoteView: has no delete action and close dismisses draft',
    (tester) async {
      final db = _FakeNoteDb();
      final cubit = _TrackingNoteCubit(
        dbHelper: db,
        alarmCoordinator: _FakeAlarmCoordinator(),
        widgetSyncHelper: _NoOpWidgetSync(),
      );
      addTearDown(cubit.close);
      final navKey = GlobalKey<NavigatorState>();
      final premium = _UnlockedPremium();

      await tester.pumpWidget(
        _buildLocalizedApp(
          cubit: cubit,
          navKey: navKey,
          home: const Scaffold(body: Text('Root')),
        ),
      );
      await tester.pumpAndSettle();

      showDialog<NoteModel>(
        context: navKey.currentContext!,
        builder: (_) => NaturalQuickNoteView(
          premiumService: premium,
          initialText: 'Test draft',
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('natural_quick_note_delete_btn')),
        findsNothing,
      );
      expect(find.byKey(const Key('natural_quick_note_close')), findsOneWidget);
      await tester.tap(find.byKey(const Key('natural_quick_note_close')));
      await tester.pumpAndSettle();

      expect(find.byType(NaturalQuickNoteView), findsNothing);
      expect(cubit.deleteNoteCalls, isEmpty);
    },
  );

  testWidgets(
    'NoteEditorView.open: delete via MaterialPageRoute<String> succeeds without TypeError, calls onDeleted, and returns null',
    (tester) async {
      final db = _FakeNoteDb();
      final existing = NoteModel(
        id: 'open-delete-1',
        title: 'MaterialPageRoute<String> Notu',
        textContent: 'Detaylar',
        contactId: 'assistant',
        contactName: 'Dijital Asistan',
        alarmTime: DateTime(2099, 8, 12, 11, 0),
        alarmId: 55,
      );
      db.store[existing.id] = existing;

      final cubit = _TrackingNoteCubit(
        dbHelper: db,
        alarmCoordinator: _FakeAlarmCoordinator(),
        widgetSyncHelper: _NoOpWidgetSync(),
      );
      addTearDown(cubit.close);
      await cubit.loadNotes();
      final navKey = GlobalKey<NavigatorState>();

      await tester.pumpWidget(
        _buildLocalizedApp(
          cubit: cubit,
          navKey: navKey,
          home: const Scaffold(body: Text('Root')),
        ),
      );
      await tester.pumpAndSettle();

      var onDeletedCount = 0;
      final openFuture = NoteEditorView.open(
        navKey.currentState!,
        existingNote: existing,
        onDeleted: () => onDeletedCount++,
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('note_editor_delete_btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('note_editor_delete_confirm')));
      await tester.pumpAndSettle();

      final result = await openFuture;
      expect(tester.takeException(), isNull);
      expect(result, isNull);
      expect(onDeletedCount, 1);
      expect(cubit.deleteNoteCalls, [existing.id]);
      expect(db.store.containsKey(existing.id), isFalse);
      expect(find.byType(NoteEditorView), findsNothing);
    },
  );

  testWidgets(
    'HomeScreen switches to Active tab (0) when deleting a note from Past tab',
    (tester) async {
      const updates = MethodChannel('com.notecaller.app/app_updates');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        updates,
        (_) async => {'status': 'unavailable'},
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          updates,
          null,
        ),
      );

      final db = _FakeNoteDb();
      final pastNote = NoteModel(
        id: 'past-delete-1',
        title: 'Geçmiş Silinecek Not',
        textContent: 'Eski detay',
        contactId: 'assistant',
        contactName: 'Dijital Asistan',
        alarmTime: DateTime.now().subtract(const Duration(days: 1)),
        isEnabled: false,
        alarmId: 77,
      );
      db.store[pastNote.id] = pastNote;

      final cubit = _TrackingNoteCubit(
        dbHelper: db,
        alarmCoordinator: _FakeAlarmCoordinator(),
        widgetSyncHelper: _NoOpWidgetSync(),
      );
      addTearDown(cubit.close);
      await cubit.loadNotes(showLoading: false);

      const surface = Color(0xFFE0E5EC);
      await tester.pumpWidget(
        EasyLocalization(
          supportedLocales: const [Locale('tr'), Locale('en'), Locale('ar')],
          path: 'assets/translations',
          fallbackLocale: const Locale('tr'),
          startLocale: const Locale('tr'),
          assetLoader: _MemoryAssetLoader(_trTranslations),
          saveLocale: false,
          child: MultiBlocProvider(
            providers: [
              BlocProvider<NoteCubit>.value(value: cubit),
              BlocProvider(create: (_) => ThemeCubit()),
            ],
            child: NeumorphicTheme(
              theme: const NeumorphicThemeData(baseColor: surface),
              child: Builder(
                builder: (context) => MaterialApp(
                  localizationsDelegates: context.localizationDelegates,
                  supportedLocales: context.supportedLocales,
                  locale: context.locale,
                  theme: ThemeData(
                    useMaterial3: true,
                    scaffoldBackgroundColor: surface,
                    colorScheme: ColorScheme.fromSeed(seedColor: Colors.pink),
                  ),
                  home: const HomeScreen(initialIndex: 1),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.widget<IndexedStack>(find.byType(IndexedStack)).index, 1);
      final pastNoteTitle = find.byKey(const Key('note_title_past-delete-1'));
      expect(pastNoteTitle.hitTestable(), findsOneWidget);

      await tester.tap(pastNoteTitle);
      await tester.pumpAndSettle();
      expect(find.byType(NoteEditorView), findsOneWidget);

      await tester.tap(find.byKey(const Key('note_editor_delete_btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('note_editor_delete_confirm')));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(cubit.deleteNoteCalls, [pastNote.id]);
      expect(find.byType(NoteEditorView), findsNothing);
      expect(tester.widget<IndexedStack>(find.byType(IndexedStack)).index, 0);
      expect(find.byType(ActiveNotesView), findsOneWidget);
      expect(find.byType(PastNotesView), findsNothing);
    },
  );
}
