import 'dart:convert';
import 'dart:io';

import 'package:clock_analog/model/note_model.dart';
import 'package:clock_analog/services/alarm_coordinator.dart';
import 'package:clock_analog/services/home_widget_sync_helper.dart';
import 'package:clock_analog/services/premium_service.dart';
import 'package:clock_analog/view/home_view/home_view.dart';
import 'package:clock_analog/view/note_view/note_editor_view.dart';
import 'package:clock_analog/view/note_view/note_reveal.dart';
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

class _Loader extends AssetLoader {
  const _Loader();
  @override
  Future<Map<String, dynamic>> load(String path, Locale locale) async =>
      jsonDecode(File('assets/translations/${locale.languageCode}.json')
          .readAsStringSync()) as Map<String, dynamic>;
}

class _Db extends NoteDbHelper {
  _Db() : super.forTesting();
  final Map<String, NoteModel> store = {};
  @override
  Future<List<NoteModel>> getAll() async => store.values.toList();
  @override
  Future<NoteModel?> getById(String id) async => store[id];

  @override
  Future<int> update(NoteModel note) async {
    store[note.id] = note;
    return 1;
  }

  @override
  Future<int> updateAlarmState(NoteModel note) => update(note);
}

class _Alarms extends AlarmCoordinator {
  @override
  Future<void> cancelNote(NoteModel note) async {}

  @override
  Future<AlarmCommandResult<DateTime>> scheduleTrackedNote(NoteModel note,
          {DateTime? now, bool replaceExisting = true}) async =>
      AlarmCommandResult<DateTime>(value: note.alarmTime);
}

class _Sync extends HomeWidgetSyncHelper {
  @override
  Future<void> scheduleUpdate(List<NoteModel> Function() notesProvider,
      [BuildContext? context, bool force = false]) async {}
}

void main() {
  setUpAll(() async {
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({'premium_unlocked': true});
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('home_widget'), (_) async => true);
    await PremiumService.instance.initialize();
    expect(PremiumService.instance.unlocked, isTrue);
    await initializeDateFormatting('tr');
    await EasyLocalization.ensureInitialized();
  });

  for (final grid in [false, true]) {
    testWidgets('reveals offscreen note in ${grid ? 'grid' : 'list'} layout',
        (tester) async {
      SharedPreferences.setMockInitialValues({
        'note_list_grid': grid,
        'premium_unlocked': true,
      });
      const updates = MethodChannel('com.notecaller.app/app_updates');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          updates, (_) async => {'status': 'unavailable'});
      final db = _Db();
      final now = DateTime.now();
      for (var i = 0; i < 30; i++) {
        db.store['n$i'] = NoteModel(
          id: 'n$i',
          title: 'Note $i',
          textContent: 'Variable height\n' * (i % 5 + 1),
          contactId: 'assistant',
          contactName: 'Caller',
          alarmTime: now.add(Duration(days: i + 1)),
          alarmId: i + 1,
        );
      }
      db.store['expired'] = NoteModel(
        id: 'expired',
        title: 'Past note',
        contactId: 'assistant',
        contactName: 'Assistant',
        alarmTime: now.subtract(const Duration(days: 1)),
        isEnabled: false,
        alarmId: 100,
      );
      final cubit = NoteCubit(
          dbHelper: db, alarmCoordinator: _Alarms(), widgetSyncHelper: _Sync());
      addTearDown(cubit.close);
      await cubit.loadNotes(showLoading: false);
      final key = GlobalKey<HomeScreenState>();
      await tester.pumpWidget(EasyLocalization(
        supportedLocales: const [Locale('tr'), Locale('en')],
        path: 'assets/translations',
        fallbackLocale: const Locale('tr'),
        startLocale: const Locale('tr'),
        assetLoader: const _Loader(),
        saveLocale: false,
        child: MultiBlocProvider(
            providers: [
              BlocProvider.value(value: cubit),
              BlocProvider(create: (_) => ThemeCubit()),
            ],
            child: NeumorphicTheme(
              theme: const NeumorphicThemeData(baseColor: Color(0xFFE0E5EC)),
              child: Builder(
                  builder: (context) => MaterialApp(
                        localizationsDelegates: context.localizationDelegates,
                        supportedLocales: context.supportedLocales,
                        locale: context.locale,
                        home: HomeScreen(key: key),
                      )),
            )),
      ));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('note_title_n29')), findsNothing);
      key.currentState!.revealNote('n29');
      for (var i = 0; i < 16; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(find.byKey(const Key('note_title_n29')).hitTestable(),
          findsOneWidget);
      expect(find.byType(SliverGrid), grid ? findsOneWidget : findsNothing);
      final glow = find.byKey(const Key('note-glow-n29'));
      final pulse = tester.widget<NoteGlow>(glow).animation;
      double opacity() {
        final box = tester.widget<DecoratedBox>(
            find.descendant(of: glow, matching: find.byType(DecoratedBox)));
        final border = (box.decoration as BoxDecoration).border! as Border;
        return border.top.color.a;
      }

      // Sample both peaks and the dark frame exactly between the two.
      await tester
          .pump(Duration(milliseconds: 500 - (pulse.value * 2000).round()));
      expect(opacity(), closeTo(1, 0.01));
      await tester.pump(const Duration(milliseconds: 500));
      expect(opacity(), closeTo(0, 0.01));
      await tester.pump(const Duration(milliseconds: 500));
      expect(opacity(), closeTo(1, 0.01));
      await tester.pump(const Duration(milliseconds: 510));
      await tester.pump();
      expect(glow, findsNothing);

      // Wait for the route transition and the first frame containing the
      // pulse. pumpAndSettle here would fast-forward through the whole glow.
      Future<void> waitForReturn() async {
        final glow = find.byKey(const Key('note-glow-n29'));
        for (var frame = 0; frame < 120 && glow.evaluate().isEmpty; frame++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(find.byType(NoteEditorView), findsNothing);
        expect(find.byKey(const Key('note_title_n29')).hitTestable(),
            findsOneWidget);
        expect(glow, findsOneWidget);
        await tester.pumpAndSettle();
      }

      // Viewing the same note twice should restart the pulse on return.
      await tester.tap(
          find.byKey(Key(grid ? 'grid_note_show_more_n29' : 'note_title_n29')));
      await tester.pumpAndSettle();
      expect(find.byType(NoteEditorView), grid ? findsNothing : findsOneWidget);
      await tester.binding.handlePopRoute();
      await waitForReturn();

      if (!grid) {
        await tester.tap(find.byKey(const Key('note_title_n29')));
        await tester.pumpAndSettle();
        final field = find.byKey(const Key('note_editor_content_field'));
        await tester.enterText(field, 'Updated content');
        final save = find.byKey(const Key('note_editor_save_button'));
        await tester.ensureVisible(save);
        await tester.pumpAndSettle();
        // Use the editor's existing-avatar fallback. Real asset/file IO does
        // not run on the widget test's virtual clock.
        tester.binding.defaultBinaryMessenger
            .setMockMessageHandler('flutter/assets', (_) async => null);
        await tester.tap(save);
        await waitForReturn();
        expect(find.byKey(const Key('support_dialog')), findsNothing);
        tester.binding.defaultBinaryMessenger
            .setMockMessageHandler('flutter/assets', null);
        expect(db.store['n29']!.textContent, 'Updated content');
      }

      key.currentState!.revealNote('expired');
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const Key('note_title_expired')).hitTestable(),
          findsOneWidget);
      expect(find.byKey(const Key('note-glow-expired')), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('note-glow-expired')), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
