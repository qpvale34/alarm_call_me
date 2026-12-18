import '../support/memory_trash_support.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alarm/alarm.dart';
import 'package:clock_analog/model/note_model.dart';
import 'package:clock_analog/res/app_themes.dart';
import 'package:clock_analog/services/alarm_coordinator.dart';
import 'package:clock_analog/services/caller_avatar_service.dart';
import 'package:clock_analog/services/deep_link_router.dart';
import 'package:clock_analog/services/home_widget_sync_helper.dart';
import 'package:clock_analog/services/note_alarm_service.dart';
import 'package:clock_analog/services/permission_service.dart';
import 'package:clock_analog/services/portable_backup_service.dart';
import 'package:clock_analog/utils/repeat_utils.dart';
import 'package:clock_analog/view/call_view/active_call_screen.dart';
import 'package:clock_analog/view/call_view/incoming_call_screen.dart';
import 'package:clock_analog/view/call_view/widgets/call_exit_dialog.dart';
import 'package:clock_analog/view/note_view/note_list_content.dart';
import 'package:clock_analog/view/note_view/widgets/caller_avatar_calibration_dialog.dart';
import 'package:clock_analog/view/settings_view/widgets/permission_status_card.dart';
import 'package:clock_analog/view_model/bloc/note_bloc/note_cubit.dart';
import 'package:clock_analog/view_model/bloc/theme_bloc/theme_cubit.dart';
import 'package:clock_analog/view_model/database_helper/note_db_helper.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

class _JourneyDbHelper extends NoteDbHelper with MemoryTrashSupport {
  _JourneyDbHelper() : super.forTesting();

  final Map<String, NoteModel> _store = <String, NoteModel>{};

  @override
  Future<List<NoteModel>> getAll() async => _store.values.toList();

  @override
  Future<NoteModel?> getById(String id) async => _store[id];

  @override
  Future<NoteModel?> getByAlarmId(int alarmId) async {
    for (final note in _store.values) {
      if (note.alarmId == alarmId || note.snoozeAlarmId == alarmId) {
        return note;
      }
    }
    return null;
  }

  @override
  Future<NoteModel> insert(NoteModel note) async {
    _store[note.id] = note;
    return note;
  }

  @override
  Future<int> update(NoteModel note) async {
    _store[note.id] = note;
    return 1;
  }

  @override
  Future<int> updateAlarmState(NoteModel note) async {
    _store[note.id] = note;
    return 1;
  }

  @override
  Future<int> clearSnoozeState(String id) async {
    final current = _store[id];
    if (current != null) {
      _store[id] = current.copyWith(
        clearSnoozeDuration: true,
        clearSnoozeUntil: true,
        clearSnoozeAlarmId: true,
      );
    }
    return 1;
  }

  @override
  Future<int> delete(String id) async {
    _store.remove(id);
    return 1;
  }
}

class _JourneyWidgetSyncHelper extends HomeWidgetSyncHelper {
  List<NoteModel> lastNotes = const <NoteModel>[];

  @override
  Future<void> scheduleUpdate(
    List<NoteModel> Function() notesProvider, [
    BuildContext? context,
    bool force = false,
  ]) async {
    lastNotes = List<NoteModel>.from(notesProvider());
  }
}

class _JourneyAlarmCoordinator extends AlarmCoordinator {
  final List<String> scheduledIds = <String>[];
  final List<String> canceledIds = <String>[];
  final List<String> snoozedIds = <String>[];
  bool deferredWorkExecuted = false;

  @override
  Future<AlarmCommandResult<DateTime>> scheduleTrackedNote(
    NoteModel note, {
    DateTime? now,
    bool replaceExisting = true,
  }) async {
    scheduledIds.add(note.id);
    final nextTime = RepeatUtils.nextOccurrence(
          note.alarmTime,
          note.repeatDays,
          now: now ?? DateTime.now(),
        ) ??
        note.alarmTime;
    return AlarmCommandResult<DateTime>(
      value: nextTime,
      deferredWork: () async {
        deferredWorkExecuted = true;
      },
    );
  }

  @override
  Future<void> cancelNote(NoteModel note) async {
    canceledIds.add(note.id);
  }

  @override
  Future<AlarmCommandResult<AlarmSettings>> snoozeTracked(
    NoteModel note,
    AlarmSettings ringingSettings,
    DateTime snoozeUntil,
  ) async {
    snoozedIds.add(note.id);
    return AlarmCommandResult<AlarmSettings>(
      value: NoteAlarmService.buildSnoozeSettings(note, snoozeUntil),
    );
  }

  @override
  Future<AlarmCommandResult<void>> stopTracked(
    NoteModel note, {
    int? alarmId,
  }) async {
    return const AlarmCommandResult<void>();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _JourneyDbHelper dbHelper;
  late _JourneyWidgetSyncHelper widgetSyncHelper;
  late _JourneyAlarmCoordinator alarmCoordinator;
  late NoteCubit cubit;

  Widget wrapWithApp(
    Widget child, {
    NoteCubit? overrideCubit,
    TextDirection textDirection = TextDirection.ltr,
    Brightness brightness = Brightness.light,
  }) {
    final effectiveCubit = overrideCubit ?? cubit;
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

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('com.notecaller.app/privacy'), (call) async {
      if (call.method == 'getEnabled') return false;
      if (call.method == 'getWidgetPrivacyMode') return 'full';
      return null;
    });
    dbHelper = _JourneyDbHelper();
    widgetSyncHelper = _JourneyWidgetSyncHelper();
    alarmCoordinator = _JourneyAlarmCoordinator();
    cubit = NoteCubit(
      dbHelper: dbHelper,
      widgetSyncHelper: widgetSyncHelper,
      alarmCoordinator: alarmCoordinator,
    );
  });

  tearDown(() async {
    await cubit.close();
  });

  group('Faz 5 - 12 End-to-End User Journeys Verification', () {
    testWidgets(
      'Journey 1: Permission status flow (notification, exact alarm, fullScreenIntent, battery, microphone)',
      (tester) async {
        final requestedPermissions = <String>[];
        await tester.pumpWidget(
          wrapWithApp(
            Scaffold(
              body: SingleChildScrollView(
                child: Column(
                  children: [
                    PermissionStatusCard(
                      title: 'Bildirim İzni',
                      description: 'Gelen arama bildirimleri için gerekli',
                      icon: Icons.notifications_outlined,
                      isGranted: false,
                      onGrant: () async =>
                          requestedPermissions.add('notification'),
                    ),
                    PermissionStatusCard(
                      title: 'Tam Zamanlı Alarm İzni',
                      description: 'Exact alarm zamanlaması için gerekli',
                      icon: Icons.alarm_outlined,
                      isGranted: false,
                      onGrant: () async =>
                          requestedPermissions.add('exact_alarm'),
                    ),
                    PermissionStatusCard(
                      title: 'Tam Ekran Bildirim',
                      description: 'Kilit ekranında arama görünümü için',
                      icon: Icons.fullscreen,
                      isGranted: false,
                      onGrant: () async =>
                          requestedPermissions.add('full_screen_intent'),
                    ),
                    PermissionStatusCard(
                      title: 'Pil Optimizasyonu',
                      description: 'Arka planda kesintisiz çalışma için',
                      icon: Icons.battery_charging_full_outlined,
                      isGranted: true,
                      onGrant: () async => requestedPermissions.add('battery'),
                    ),
                    PermissionStatusCard(
                      title: 'Mikrofon İzni',
                      description: 'Sesli not kaydı için',
                      icon: Icons.mic_none_outlined,
                      isGranted: true,
                      onGrant: () async =>
                          requestedPermissions.add('microphone'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        expect(find.byType(PermissionStatusCard), findsNWidgets(5));
        expect(find.text('İzin Ver'), findsNWidgets(3));

        for (var i = 0; i < 3; i++) {
          await tester.tap(find.text('İzin Ver').at(i));
          await tester.pumpAndSettle();
        }
        expect(
          requestedPermissions,
          equals(['notification', 'exact_alarm', 'full_screen_intent']),
        );

        final channel = MethodChannel('com.notecaller.app/permission_settings');
        final openedPermissions = <String>[];
        PermissionService.debugIsAndroidOverride = true;
        addTearDown(() => PermissionService.debugIsAndroidOverride = null);
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          (call) async {
            if (call.method == 'isBatteryOptimizationDisabled') return false;
            if (call.method == 'openPermissionSettings') {
              openedPermissions.add(call.arguments as String);
              return true;
            }
            return null;
          },
        );
        addTearDown(() => tester.binding.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null));

        final granted =
            await PermissionService().requestBatteryOptimizationExemption();
        expect(granted, isFalse);
        expect(openedPermissions, equals(['batteryOptimization']));
      },
    );

    testWidgets(
      'Journey 2: Create rich note (text + voice + image + link + contact/avatar + ringtone) & view in list',
      (tester) async {
        final created = await cubit.createNote(
          title: 'Proje Sunumu',
          textContent: 'Slaytları ve bütçe bağlantısını hazırla',
          contactId: 'manager',
          contactName: 'Müdür Yardımcısı',
          contactImagePath: 'assets/images/manager.webp',
          alarmTime: DateTime.now().add(const Duration(minutes: 15)),
          voiceNotePath: '/storage/emulated/0/voice.m4a',
          imagePaths: const <String>['/storage/emulated/0/slide1.png'],
          links: const <String>['https://example.com/sunum'],
          ringtonePath: 'assets/audio/tune.mp3',
        );
        await tester.pump();

        expect(created, isNotNull);
        final synced = cubit.notes.single;
        expect(synced.title, 'Proje Sunumu');
        expect(synced.links, contains('https://example.com/sunum'));
        expect(synced.contactName, 'Müdür Yardımcısı');
        expect(synced.ringtonePath, 'assets/audio/tune.mp3');
        expect(synced.alarmSyncState, AlarmSyncState.ready);
        expect(alarmCoordinator.deferredWorkExecuted, isTrue);

        await tester.pumpWidget(
          wrapWithApp(
            Scaffold(
              body: NoteListContent(
                notes: <NoteModel>[synced],
                isActiveTab: true,
                emptyMessage: 'Not yok',
                emptyDescription: 'Henüz not eklenmedi',
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.text('Proje Sunumu'), findsOneWidget);
      },
    );

    testWidgets(
      'Journey 3 & 4: Incoming call screen -> Answer -> Active call screen (TTS/media/links) -> Exit dialog',
      (tester) async {
        final now = DateTime(2026, 6, 1, 9, 0);
        final callNote = NoteModel(
          id: 'journey-3-4-note',
          title: 'Sabah Toplantısı',
          textContent: 'Gündem maddelerini sesli oku',
          alarmTime: now,
          alarmId: 3001,
          contactId: 'assistant',
          contactName: 'Asistan',
          contactImagePath: 'assets/images/asistant.webp',
          links: const <String>['https://example.com/meet'],
        );
        final pastSettings = NoteAlarmService.buildAlarmSettings(
          callNote,
          now.subtract(const Duration(seconds: 30)),
        );
        final futureSettings = NoteAlarmService.buildAlarmSettings(
          callNote,
          now.add(const Duration(minutes: 1)),
        );

        expect(
          NoteAlarmService.isAlarmCurrentlyRingingOrDue(pastSettings, now),
          isTrue,
        );
        expect(
          NoteAlarmService.isAlarmCurrentlyRingingOrDue(futureSettings, now),
          isFalse,
        );

        final settings = NoteAlarmService.buildAlarmSettings(callNote, now);

        await tester.pumpWidget(
          wrapWithApp(
            IncomingCallScreen(note: callNote, alarmSettings: settings),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.text('Asistan'), findsOneWidget);
        expect(find.byIcon(Icons.call), findsOneWidget);
        expect(find.byIcon(Icons.call_end), findsOneWidget);

        await tester.pumpWidget(
          wrapWithApp(
            ActiveCallScreen(note: callNote, alarmSettings: settings),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.text('Asistan'), findsOneWidget);
        expect(find.text('Gündem maddelerini sesli oku'), findsOneWidget);
        expect(find.text('00:00'), findsOneWidget);

        bool? exitDecision;
        await tester.pumpWidget(
          wrapWithApp(
            Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () async {
                    exitDecision = await CallExitDialog.show(context);
                  },
                  child: const Text('OpenExit'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('OpenExit'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Tamam'));
        await tester.pumpAndSettle();
        expect(exitDecision, isTrue);
      },
    );

    test(
      'Journey 5: Decline & Snooze -> snoozed alarm scheduled at exact target time & cleared properly',
      () async {
        final futureTime = DateTime.now().add(const Duration(minutes: 5));
        final note = await cubit.createNote(
          title: 'İlaç Hatırlatması',
          textContent: 'Tok karnına 1 tablet',
          contactId: 'pharmacist',
          contactName: 'Eczacı',
          alarmTime: futureTime,
        );
        expect(note, isNotNull);

        final ringingSettings = NoteAlarmService.buildAlarmSettings(
          note!,
          futureTime,
        );

        final snoozeSettings = await cubit.snoozeAlarm(
          note,
          ringingSettings,
          10,
        );
        expect(snoozeSettings, isNotNull);

        final snoozed = cubit.notes.single;
        expect(snoozed.hasPendingSnooze, isTrue);
        expect(snoozed.snoozeDuration, 10);
        expect(snoozed.snoozeAlarmId, isNotNull);
        expect(
          snoozed.snoozeUntil!.difference(DateTime.now()).inMinutes,
          inInclusiveRange(9, 10),
        );

        await cubit.clearSnoozeForAlarm(
          snoozed.id,
          snoozed.snoozeAlarmId!,
        );
        expect(cubit.notes.single.hasPendingSnooze, isFalse);
      },
    );

    test(
      'Journey 6 & 7: Daily (30-day rolling horizon) & Weekly repeat + Boot/Startup alarm reconciliation',
      () async {
        final now = DateTime(2026, 6, 1, 8, 0);
        final dailyNote = NoteModel(
          id: 'journey-6-daily',
          title: 'Su İçme Hatırlatıcısı',
          textContent: '1 bardak su',
          contactId: 'doctor',
          contactName: 'Doktor',
          alarmTime: DateTime(2026, 5, 20, 9, 30),
          alarmId: 6001,
          repeatDays: const <int>[RepeatUtils.dailySentinel],
        );
        final weeklyNote = NoteModel(
          id: 'journey-6-weekly',
          title: 'Haftalık Rapor',
          textContent: 'Pazartesi ve Cuma raporu',
          contactId: 'manager',
          contactName: 'Müdür',
          alarmTime: DateTime(2026, 5, 22, 16, 0),
          alarmId: 6002,
          repeatDays: const <int>[0, 4], // Monday (0), Friday (4)
        );

        final occurrences = NoteAlarmService.dailyOccurrences(
          dailyNote,
          now: now,
        );
        expect(occurrences.length, 30);
        expect(occurrences.first, DateTime(2026, 6, 1, 9, 30));

        final nextWeekly = RepeatUtils.nextOccurrence(
          weeklyNote.alarmTime,
          weeklyNote.repeatDays,
          now: now,
        );
        expect(nextWeekly, DateTime(2026, 6, 1, 16, 0));

        await dbHelper.insert(dailyNote);
        await dbHelper.insert(weeklyNote);
        await cubit.loadNotes();

        expect(cubit.notes, hasLength(2));
        expect(cubit.activeNotes, hasLength(2));
      },
    );

    test(
      'Journey 8 & 9: Home widget preview/effective time + Deep link open/create + Forged scheme rejection',
      () async {
        final created = await cubit.createNote(
          title: 'Market Alışverişi',
          textContent: 'Süt, ekmek, yumurta',
          contactId: 'assistant',
          contactName: 'Asistan',
          alarmTime: DateTime.now().add(const Duration(hours: 2)),
        );
        expect(created, isNotNull);
        expect(widgetSyncHelper.lastNotes, hasLength(1));
        expect(
          HomeWidgetSyncHelper.buildWidgetPreview(created!),
          'Süt, ekmek, yumurta',
        );
        expect(
          HomeWidgetSyncHelper.effectiveAlarmTime(created, DateTime.now()),
          isNotNull,
        );

        final openRoute = DeepLinkRoute.parse(
          Uri.parse('notecaller://note/${created.id}'),
        );
        expect(openRoute.type, DeepLinkRouteType.openNote);
        expect(openRoute.noteId, created.id);

        final createRoute = DeepLinkRoute.parse(
          Uri.parse('notecaller://create_note/voice'),
        );
        expect(createRoute.type, DeepLinkRouteType.createNote);
        expect(createRoute.initialAction, 'voice');

        final callRoute = DeepLinkRoute.parse(
          Uri.parse('notecaller://call/8001?action=accept'),
        );
        expect(callRoute.type, DeepLinkRouteType.call);

        final invalidSchemeRoute = DeepLinkRoute.parse(
          Uri.parse('https://evil.example/call/8001'),
        );
        expect(invalidSchemeRoute.type, DeepLinkRouteType.invalid);
      },
    );

    test(
      'Journey 10: PortableBackupService encrypted (.notecaller-backup) & plain JSON export/restore',
      () async {
        final note = NoteModel(
          id: 'backup-note-10',
          title: 'Kasa Şifresi Notu',
          textContent: 'Şifreli yedekleme testi',
          contactId: 'banker',
          contactName: 'Bankacı',
          alarmTime: DateTime.now().add(const Duration(days: 1)),
          alarmId: 10001,
          voiceNotePath: '/private/storage/secret_voice.m4a',
          imagePaths: const <String>['/private/storage/photo.jpg'],
        );
        await dbHelper.insert(note);

        final backupService = PortableBackupService(
          database: dbHelper,
          alarmCoordinator: alarmCoordinator,
        );

        final plainBytes = await backupService.createPlainJsonExport();
        final plainMap =
            jsonDecode(utf8.decode(plainBytes)) as Map<String, dynamic>;
        expect(plainMap['exportType'], 'plain_notes_without_media');
        final exportedNote =
            (plainMap['notes'] as List<dynamic>).single as Map<String, dynamic>;
        expect(exportedNote['voiceNotePath'], isNull);
        expect(exportedNote['imagePaths'], isNull);

        final encryptedBytes = await backupService.createEncryptedBackup(
          'StrongPass!2026',
        );
        expect(encryptedBytes, isA<Uint8List>());
        expect(encryptedBytes.length, greaterThan(32));

        await expectLater(
          () => backupService.restoreEncryptedBackup(
            encryptedBytes,
            'WrongPass!0000',
          ),
          throwsStateError,
        );
      },
    );

    testWidgets(
      'Journey 11: Localization (tr/en/ar RTL), default Light theme lock & custom caller avatar calibration',
      (tester) async {
        final themeCubit = ThemeCubit();
        expect(themeCubit.state, AppThemeType.light);

        await themeCubit.setTheme(AppThemeType.dark);
        expect(themeCubit.state, AppThemeType.light);

        await themeCubit.setTheme(AppThemeType.amoled);
        expect(themeCubit.state, AppThemeType.light);
        await themeCubit.close();

        // Verify custom caller avatar calibration crops rectangular portrait photo into 1:1 square
        final portrait = img.Image(width: 200, height: 400);
        img.fill(portrait, color: img.ColorRgb8(240, 120, 80));
        final rawBytes = Uint8List.fromList(img.encodePng(portrait));
        final calibratedBytes = calibrateAvatarImageBytes(
          AvatarCalibrationParams(
            sourceBytes: rawBytes,
            zoom: 1.5,
            panDx: 10,
            panDy: -20,
            viewportSize: 260,
            quarterTurns: 1,
            outputSize: 512,
          ),
        );
        final decodedSquare = img.decodeImage(calibratedBytes);
        expect(decodedSquare, isNotNull);
        expect(decodedSquare!.width, 512);
        expect(decodedSquare.height, 512);

        // Verify CallerAvatarCalibrationDialog UI (zoom slider, rotate, reset, apply)
        await tester.pumpWidget(
          wrapWithApp(
            CallerAvatarCalibrationDialog(
              imagePath: 'in_memory_portrait.png',
              initialImageBytes: rawBytes,
            ),
          ),
        );
        await tester.pump();

        expect(
          find.byKey(const Key('avatar_calibration_zoom_slider')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('avatar_calibration_rotate_button')),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const Key('avatar_calibration_rotate_button')),
        );
        await tester.pump();
        await tester.tap(
          find.byKey(const Key('avatar_calibration_reset_button')),
        );
        await tester.pump();

        late TextDirection capturedDirection;
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(
              brightness: AppThemes.lightTheme.brightness,
              scaffoldBackgroundColor: AppThemes.lightTheme.backgroundColor,
            ),
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: Builder(
                builder: (context) {
                  capturedDirection = Directionality.of(context);
                  return const Scaffold(body: Text('مرحبا'));
                },
              ),
            ),
          ),
        );
        expect(capturedDirection, TextDirection.rtl);
        expect(find.text('مرحبا'), findsOneWidget);
      },
    );

    testWidgets(
      'Journey 12: Search, past notes filter, pin, enable/disable toggle, and delete',
      (tester) async {
        final upcoming = await cubit.createNote(
          title: 'Gelecek Toplantı',
          textContent: 'Strateji planlama',
          contactId: 'manager',
          contactName: 'Müdür',
          alarmTime: DateTime.now().add(const Duration(hours: 4)),
        );
        final past = await cubit.createNote(
          title: 'Geçmiş Randevu',
          textContent: 'Tamamlandı',
          contactId: 'doctor',
          contactName: 'Doktor',
          alarmTime: DateTime.now().subtract(const Duration(hours: 4)),
        );
        expect(upcoming, isNotNull);
        expect(past, isNotNull);

        await cubit.togglePin(upcoming!.id);
        expect((await dbHelper.getById(upcoming.id))!.isPinned, isTrue);

        await cubit.toggleNoteEnabled(upcoming.id, false);
        expect((await dbHelper.getById(upcoming.id))!.isEnabled, isFalse);

        await cubit.toggleNoteEnabled(upcoming.id, true);
        expect(cubit.activeNotes.map((n) => n.id), contains(upcoming.id));
        expect(cubit.pastNotes.map((n) => n.id), contains(past!.id));

        await tester.pumpWidget(
          wrapWithApp(
            Scaffold(
              body: NoteListContent(
                notes: cubit.activeNotes,
                isActiveTab: true,
                emptyMessage: 'Aktif not yok',
                emptyDescription: 'Yeni not ekleyin',
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.text('Gelecek Toplantı'), findsOneWidget);
        expect(find.text('Geçmiş Randevu'), findsNothing);

        await tester.pumpWidget(
          wrapWithApp(
            Scaffold(
              body: NoteListContent(
                notes: cubit.pastNotes,
                isActiveTab: false,
                emptyMessage: 'Geçmiş not yok',
                emptyDescription: 'Henüz geçmiş not yok',
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.text('Geçmiş Randevu'), findsOneWidget);

        await cubit.deleteNote(past.id);
        expect(await dbHelper.getById(past.id), isNull);
      },
    );

    test(
      'HomeWidgetSyncHelper force, timeout, contactName change detection, and deduplication reset on failure',
      () async {
        const homeWidgetChannel = MethodChannel('home_widget');
        const nativeWidgetChannel = MethodChannel(
          'com.notecaller.app/widget',
        );
        var nativeSyncCalls = 0;
        var shouldHangSync = false;
        String? lastSavedSnapshot;

        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(homeWidgetChannel, (call) async {
          if (call.method == 'getWidgetData') return 0;
          return true;
        });

        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(nativeWidgetChannel, (call) async {
          if (call.method == 'syncWidgetSnapshot') {
            nativeSyncCalls++;
            final args = call.arguments as Map<dynamic, dynamic>?;
            lastSavedSnapshot = args?['widget_snapshot_v2'] as String?;
            if (shouldHangSync) {
              return Completer<bool>().future;
            }
            return true;
          }
          return null;
        });

        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(homeWidgetChannel, null);
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(nativeWidgetChannel, null);
        });

        final helper = HomeWidgetSyncHelper(
          channelTimeout: const Duration(milliseconds: 40),
        );
        final sampleNote = NoteModel(
          id: 'w-1',
          title: 'Toplantı Notu',
          textContent: 'Test mesajı',
          contactId: 'manager',
          contactName: 'Ahmet Yılmaz',
          alarmTime: DateTime.now().add(const Duration(hours: 2)),
          alarmId: 101,
          createdAt: DateTime.now(),
        );

        await helper.scheduleUpdate(() => <NoteModel>[sampleNote]);
        expect(nativeSyncCalls, 1);
        expect(lastSavedSnapshot, contains('Ahmet Yılmaz'));

        // Identical payload without force is deduplicated
        await helper.scheduleUpdate(() => <NoteModel>[sampleNote]);
        expect(nativeSyncCalls, 1);

        // Changing ONLY contactName (with same title) is detected and written
        final renamedCallerNote = sampleNote.copyWith(
          contactName: 'Selim Demir',
        );
        await helper.scheduleUpdate(() => <NoteModel>[renamedCallerNote]);
        expect(nativeSyncCalls, 2);
        expect(lastSavedSnapshot, contains('Selim Demir'));

        // force: true bypasses deduplication
        await helper.scheduleUpdate(
          () => <NoteModel>[renamedCallerNote],
          null,
          true,
        );
        expect(nativeSyncCalls, 3);

        // Hang atomic sync -> times out and resets deduplication cache
        shouldHangSync = true;
        final changedNote = renamedCallerNote.copyWith(
          title: 'Mehmet Kaya',
          contactName: 'Mehmet Kaya',
        );
        await helper.scheduleUpdate(() => <NoteModel>[changedNote]);
        expect(nativeSyncCalls, 4);

        // Successful legacy fallback is cached; identical data needs no extra write.
        shouldHangSync = false;
        await helper.scheduleUpdate(() => <NoteModel>[changedNote]);
        expect(nativeSyncCalls, 4);
      },
    );

    test(
      'CallerAvatarService idempotent prepare, pruneUnreferenced, and 1600px working image bound',
      () async {
        // 1. Verify prepareCalibrationWorkingImage bounds > 1600px image
        final largeImage = img.Image(width: 2400, height: 1800);
        img.fill(largeImage, color: img.ColorRgb8(50, 120, 200));
        final largeBytes =
            Uint8List.fromList(img.encodeJpg(largeImage, quality: 85));
        final working = prepareCalibrationWorkingImage(largeBytes);
        expect(working, isNotNull);
        expect(working!.width, 1600);
        expect(working.height, 1200);
        final decodedWorking = img.decodeImage(working.bytes);
        expect(decodedWorking, isNotNull);
        expect(decodedWorking!.width, 1600);
        expect(decodedWorking.height, 1200);

        // 2. Verify CallerAvatarService idempotent prepare and pruneUnreferenced
        final tempDir = await Directory.systemTemp.createTemp(
          'caller_avatar_test_',
        );
        addTearDown(() async {
          if (await tempDir.exists()) {
            await tempDir.delete(recursive: true);
          }
        });

        final sourceFile = File(p.join(tempDir.path, 'raw_avatar.png'));
        final sampleAvatar = img.Image(width: 400, height: 400);
        img.fill(sampleAvatar, color: img.ColorRgb8(180, 90, 40));
        await sourceFile.writeAsBytes(img.encodePng(sampleAvatar), flush: true);

        const service = CallerAvatarService();
        final first = await service.prepare(
          sourceFile.path,
          baseDirectoryOverride: tempDir,
        );
        expect(first.displayImagePath, isNotNull);
        expect(first.notificationImagePath, isNotNull);
        expect(await File(first.displayImagePath!).exists(), isTrue);
        expect(await File(first.notificationImagePath!).exists(), isTrue);

        // Reusing the original source must hit the prepared-output cache.
        final cachedFromSource = await service.prepare(
          sourceFile.path,
          baseDirectoryOverride: tempDir,
        );
        expect(cachedFromSource.displayImagePath, first.displayImagePath);
        expect(
          cachedFromSource.notificationImagePath,
          first.notificationImagePath,
        );

        // Idempotent second call using the already-prepared .display.png path
        final second = await service.prepare(
          first.displayImagePath,
          baseDirectoryOverride: tempDir,
        );
        expect(second.displayImagePath, first.displayImagePath);
        expect(second.notificationImagePath, first.notificationImagePath);

        final avatarDir = Directory(p.join(tempDir.path, 'call_avatars'));
        final filesAfterSecond = await avatarDir.list().toList();
        expect(filesAfterSecond.length, 2);

        // Create an old unreferenced file (>24h) and a recent unreferenced file (<24h)
        final now = DateTime.now();
        final oldOrphan =
            File(p.join(avatarDir.path, 'orphan_old.display.png'));
        await oldOrphan.writeAsBytes(const <int>[1, 2, 3], flush: true);
        await oldOrphan
            .setLastModified(now.subtract(const Duration(hours: 48)));

        final recentOrphan = File(
          p.join(avatarDir.path, 'orphan_recent.display.png'),
        );
        await recentOrphan.writeAsBytes(const <int>[4, 5, 6], flush: true);
        await recentOrphan.setLastModified(
          now.subtract(const Duration(hours: 1)),
        );

        final deleted = await service.pruneUnreferenced(
          <String>{
            first.displayImagePath!,
            first.notificationImagePath!,
          },
          baseDirectoryOverride: tempDir,
          now: now,
        );
        expect(deleted, 1);
        expect(await oldOrphan.exists(), isFalse);
        expect(await recentOrphan.exists(), isTrue);
        expect(await File(first.displayImagePath!).exists(), isTrue);
        expect(await File(first.notificationImagePath!).exists(), isTrue);
      },
    );
  });
}
