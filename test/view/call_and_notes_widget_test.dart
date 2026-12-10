import 'package:clock_analog/model/note_model.dart';
import 'package:clock_analog/services/alarm_coordinator.dart';
import 'package:clock_analog/services/home_widget_sync_helper.dart';
import 'package:clock_analog/services/note_alarm_service.dart';
import 'package:clock_analog/view/call_view/active_call_screen.dart';
import 'package:clock_analog/view/call_view/incoming_call_screen.dart';
import 'package:clock_analog/view/call_view/widgets/call_exit_dialog.dart';
import 'package:clock_analog/view/common_widget/interactive_note_content.dart';
import 'package:clock_analog/view/common_widget/note_content_info_banner.dart';
import 'package:clock_analog/view/note_view/note_list_content.dart';
import 'package:clock_analog/view/settings_view/widgets/permission_status_card.dart';
import 'package:clock_analog/view_model/bloc/note_bloc/note_cubit.dart';
import 'package:clock_analog/view_model/database_helper/note_db_helper.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:clock_analog/services/sound_settings_service.dart';

class _FakeNoteDbHelper extends NoteDbHelper {
  _FakeNoteDbHelper() : super.forTesting();

  @override
  Future<List<NoteModel>> getAll() async => const <NoteModel>[];

  @override
  Future<NoteModel?> getById(String id) async => null;

  @override
  Future<int> updateAlarmState(NoteModel note) async => 1;
}

class _FakeAlarmCoordinator extends AlarmCoordinator {
  const _FakeAlarmCoordinator();

  @override
  Future<AlarmCommandResult<void>> stopTracked(
    NoteModel note, {
    int? alarmId,
  }) async {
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

class _TrackingAlarmCoordinator extends _FakeAlarmCoordinator {
  int stops = 0;

  @override
  Future<AlarmCommandResult<void>> stopTracked(NoteModel note,
      {int? alarmId}) async {
    stops++;
    return const AlarmCommandResult<void>();
  }
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final sound = SoundSettingsService();
    sound.resetForTesting();
    await sound.load(force: true);
    await sound.update(const SoundPreferences());
  });

  Widget wrapWithApp(
    Widget child, {
    NoteCubit? cubit,
    TextDirection textDirection = TextDirection.ltr,
    Brightness brightness = Brightness.light,
  }) {
    final effectiveCubit = cubit ??
        NoteCubit(
          dbHelper: _FakeNoteDbHelper(),
          alarmCoordinator: const _FakeAlarmCoordinator(),
          widgetSyncHelper: _NoOpWidgetSync(),
        );
    final surface = brightness == Brightness.dark
        ? const Color(0xFF1E1E1E)
        : const Color(0xFFE0E5EC);
    return BlocProvider<NoteCubit>.value(
      value: effectiveCubit,
      child: NeumorphicTheme(
        theme: NeumorphicThemeData(baseColor: surface),
        child: MaterialApp(
          theme: ThemeData(
            brightness: brightness,
            colorScheme: ColorScheme.fromSeed(
              seedColor: Colors.pink,
              brightness: brightness,
            ).copyWith(surface: surface),
          ),
          builder: (context, widget) => Directionality(
            textDirection: textDirection,
            child: widget!,
          ),
          home: child,
        ),
      ),
    );
  }

  testWidgets('IncomingCallScreen renders caller info and answer/decline UI',
      (tester) async {
    final note = NoteModel(
      id: 'inc-1',
      title: 'İlaç Hatırlatması',
      textContent: 'Sabah ilacını içmeyi unutma',
      contactId: 'doctor',
      contactName: 'Doktor Ayşe',
      contactImagePath: 'assets/images/doctor.webp',
      alarmTime: DateTime(2026, 6, 1, 9, 0),
      alarmId: 301,
    );
    final settings = NoteAlarmService.buildAlarmSettings(note, note.alarmTime);

    await tester.pumpWidget(
      wrapWithApp(
        IncomingCallScreen(note: note, alarmSettings: settings),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Doktor Ayşe'), findsOneWidget);
    expect(find.byIcon(Icons.call), findsOneWidget);
    expect(find.byIcon(Icons.call_end), findsOneWidget);
  });

  testWidgets(
      'hardware silence respects assignment without an on-screen mute button',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final sound = SoundSettingsService();
    await tester.runAsync(() async {
      sound.resetForTesting();
      await sound.load(force: true);
      await sound.update(
          sound.current.copyWith(silenceKey: CallSilenceKey.volumeDown));
    });
    final coordinator = _TrackingAlarmCoordinator();
    const channel = MethodChannel('com.notecaller.app/call_silence_keys');
    final mutedIds = <int>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'silenceRingingAlarm') {
        mutedIds.add(call.arguments as int);
        return true;
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final cubit = NoteCubit(
      dbHelper: _FakeNoteDbHelper(),
      alarmCoordinator: coordinator,
      widgetSyncHelper: _NoOpWidgetSync(),
    );
    addTearDown(cubit.close);
    final note = NoteModel(
      id: 'mute-test',
      title: 'Silent',
      contactId: 'assistant',
      contactName: 'Asistan',
      alarmTime: DateTime(2027, 1, 1, 9),
      alarmId: 303,
    );
    Widget screen() => wrapWithApp(
          IncomingCallScreen(
              note: note,
              alarmSettings:
                  NoteAlarmService.buildAlarmSettings(note, note.alarmTime)),
          cubit: cubit,
        );
    await tester.pumpWidget(screen());
    await tester.pump(const Duration(milliseconds: 100));
    await tester.sendKeyEvent(LogicalKeyboardKey.audioVolumeUp);
    await tester.pump();
    expect(coordinator.stops, 0);
    expect(mutedIds, isEmpty);
    expect(find.byKey(const Key('incoming_call_mute_button')), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.audioVolumeDown);
    await tester.pump(const Duration(milliseconds: 100));
    expect(coordinator.stops, 0);
    expect(mutedIds, [note.alarmId]);
    await tester.sendKeyEvent(LogicalKeyboardKey.audioVolumeDown);
    await tester.pump();
    expect(mutedIds, [note.alarmId]);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(() =>
        sound.update(sound.current.copyWith(silenceKey: CallSilenceKey.none)));
    await tester.pumpWidget(screen());
    await tester.pump(const Duration(milliseconds: 100));
    await tester.sendKeyEvent(LogicalKeyboardKey.audioVolumeDown);
    await tester.pump();
    expect(mutedIds, [note.alarmId]);
    expect(find.byKey(const Key('incoming_call_mute_button')), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('ActiveCallScreen renders note content, timer, and snooze sheet',
      (tester) async {
    final note = NoteModel(
      id: 'act-1',
      title: 'Toplantı Notu',
      textContent: 'Saat 14:00 müşteri görüşmesi',
      contactId: 'manager',
      contactName: 'Müdür Kemal',
      contactImagePath: 'assets/images/manager.webp',
      alarmTime: DateTime(2026, 6, 1, 14, 0),
      alarmId: 302,
    );
    final settings = NoteAlarmService.buildAlarmSettings(note, note.alarmTime);

    await tester.pumpWidget(
      wrapWithApp(
        ActiveCallScreen(note: note, alarmSettings: settings),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Müdür Kemal'), findsOneWidget);
    expect(find.text('Saat 14:00 müşteri görüşmesi'), findsOneWidget);
    expect(find.text('+ Görev'), findsNothing);
    expect(
      tester
          .widget<InteractiveNoteContent>(find.byType(InteractiveNoteContent))
          .showActionBar,
      isFalse,
    );
    expect(find.text('00:00'), findsOneWidget);
    expect(find.byIcon(Icons.replay), findsOneWidget);
  });

  testWidgets('PermissionStatusCard triggers callback when not granted',
      (tester) async {
    var requested = false;
    await tester.pumpWidget(
      wrapWithApp(
        Scaffold(
          body: PermissionStatusCard(
            title: 'Bildirimler',
            description: 'Alarm bildirimleri için gerekli',
            icon: Icons.notifications_outlined,
            isGranted: false,
            onGrant: () async => requested = true,
          ),
        ),
      ),
    );

    expect(find.text('Bildirimler'), findsOneWidget);
    expect(find.text('İzin Ver'), findsOneWidget);

    await tester.tap(find.text('İzin Ver'));
    await tester.pumpAndSettle();
    expect(requested, isTrue);
  });

  testWidgets('NoteListContent and NoteContentInfoBanner render in RTL dark UI',
      (tester) async {
    final note = NoteModel(
      id: 'rtl-1',
      title: 'ملاحظة اختبار',
      textContent: 'محتوى الملاحظة',
      contactId: 'assistant',
      contactName: 'المساعد الرقمي',
      alarmTime: DateTime.now().add(const Duration(hours: 2)),
      alarmId: 303,
      alarmSyncState: AlarmSyncState.error,
      alarmSyncError: 'sync error',
    );

    await tester.pumpWidget(
      wrapWithApp(
        Scaffold(
          body: Column(
            children: [
              const NoteContentInfoBanner(),
              Expanded(
                child: NoteListContent(
                  notes: [note],
                  isActiveTab: true,
                  emptyMessage: 'لا توجد ملاحظات',
                  emptyDescription: 'ابدأ بإضافة ملاحظة جديدة.',
                ),
              ),
            ],
          ),
        ),
        textDirection: TextDirection.rtl,
        brightness: Brightness.dark,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('ملاحظة اختبار'), findsOneWidget);
  });

  testWidgets('CallExitDialog returns user selection', (tester) async {
    bool? result;
    await tester.pumpWidget(
      wrapWithApp(
        Builder(
          builder: (context) => Scaffold(
            body: ElevatedButton(
              onPressed: () async {
                result = await CallExitDialog.show(context);
              },
              child: const Text('OpenExit'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('OpenExit'));
    await tester.pumpAndSettle();
    expect(find.byType(CallExitDialog), findsOneWidget);

    await tester.tap(find.text('Tamam'));
    await tester.pumpAndSettle();
    expect(result, isTrue);
  });
}
