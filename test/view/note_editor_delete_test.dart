import 'dart:convert';
import 'dart:io';

import 'package:clock_analog/model/note_model.dart';
import 'package:clock_analog/services/alarm_coordinator.dart';
import 'package:clock_analog/services/home_widget_sync_helper.dart';
import 'package:clock_analog/services/premium_service.dart';
import 'package:clock_analog/services/voice_customization_service.dart';
import 'package:clock_analog/view/note_view/natural_quick_note_view.dart';
import 'package:clock_analog/view/note_view/note_editor_view.dart';
import 'package:clock_analog/view_model/bloc/note_bloc/note_cubit.dart';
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
  Future<AlarmCommandResult<void>> cancelNote(NoteModel note) async {
    return const AlarmCommandResult<void>();
  }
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
    _trTranslations =
        jsonDecode(File('assets/translations/tr.json').readAsStringSync())
            as Map<String, dynamic>;
    await EasyLocalization.ensureInitialized();
    await initializeDateFormatting('tr');
    await initializeDateFormatting('en');
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'premium_unlocked': true,
    });
    final voicePrefs = VoiceCustomizationService()..resetForTesting();
    await voicePrefs.update(
      voicePrefs.current.copyWith(autoFocusContentOnNewNote: false),
    );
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
        MaterialPageRoute<bool>(
          builder: (_) => const NoteEditorView(),
        ),
      );
      await tester.pumpAndSettle();

      final deleteBtn = find.byKey(const Key('note_editor_delete_btn'));
      expect(deleteBtn, findsOneWidget);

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
        MaterialPageRoute<bool>(
          builder: (_) => const NoteEditorView(),
        ),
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
      await tester
          .tap(find.text(_trTranslations['picker']['cancel'] as String));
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
      await tester
          .tap(find.text(_trTranslations['picker']['cancel'] as String));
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
    'NaturalQuickNoteView: delete button visible, empty pops, non-empty asks confirm and pops on confirm',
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

      // 1. Empty quick note pops directly
      showDialog<NoteModel>(
        context: navKey.currentContext!,
        builder: (_) => NaturalQuickNoteView(premiumService: premium),
      );
      await tester.pumpAndSettle();

      final quickDeleteBtn =
          find.byKey(const Key('natural_quick_note_delete_btn'));
      expect(quickDeleteBtn, findsOneWidget);

      await tester.tap(quickDeleteBtn);
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(NaturalQuickNoteView), findsNothing);

      // 2. Non-empty quick note shows confirmation dialog and pops on confirm
      showDialog<NoteModel>(
        context: navKey.currentContext!,
        builder: (_) => NaturalQuickNoteView(
          premiumService: premium,
          initialText: 'yarın saat 10 su iç',
        ),
      );
      await tester.pumpAndSettle();

      expect(quickDeleteBtn, findsOneWidget);
      await tester.tap(quickDeleteBtn);
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsOneWidget);
      expect(
        find.byKey(const Key('natural_quick_note_delete_confirm')),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(const Key('natural_quick_note_delete_confirm')),
      );
      await tester.pumpAndSettle();

      expect(find.byType(NaturalQuickNoteView), findsNothing);
      expect(cubit.deleteNoteCalls, isEmpty);
    },
  );
}
