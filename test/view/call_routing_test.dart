import 'dart:convert';
import 'dart:io';

import 'package:alarm/alarm.dart';
import 'package:alarm/service/alarm_storage.dart';
import 'package:clock_analog/main.dart';
import 'package:clock_analog/model/note_model.dart';
import 'package:clock_analog/services/call_notification_service.dart';
import 'package:clock_analog/services/note_alarm_service.dart';
import 'package:clock_analog/view/call_view/incoming_call_screen.dart';
import 'package:clock_analog/view_model/database_helper/note_db_helper.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _navigationChannel = MethodChannel('com.notecaller.app/widget');
const _notificationChannel =
    MethodChannel('com.notecaller.app/call_notifications');

class _CallNotes extends NoteDbHelper {
  _CallNotes(this.note, {List<NoteModel> Function()? enabledNotesProvider})
      : _enabledNotesProvider = enabledNotesProvider,
        super.forTesting();

  final NoteModel note;
  final List<NoteModel> Function()? _enabledNotesProvider;

  @override
  Future<NoteModel?> getById(String id) async => id == note.id ? note : null;

  @override
  Future<List<NoteModel>> getAll() async => [note];

  @override
  Future<List<NoteModel>> getEnabled() async =>
      _enabledNotesProvider?.call() ?? [];

  @override
  Future<List<NoteModel>> getAwaitingAlarmSync() async => [];

  @override
  Future<List<NoteModel>> getNotesWithSnooze() async => [];

  @override
  Future<int> pruneExpiredTrash({DateTime? now}) async => 0;

  @override
  Future<String?> getIntegrationValue(String key) async => null;

  @override
  Future<void> putIntegrationValue(String key, String value) async {}

  @override
  Future<void> deleteIntegrationValuesBefore({
    required String prefix,
    required DateTime cutoff,
  }) async {}
}

class _Translations extends AssetLoader {
  @override
  Future<Map<String, dynamic>> load(String path, Locale locale) async =>
      jsonDecode(File('assets/translations/en.json').readAsStringSync())
          as Map<String, dynamic>;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final incoming = find.byType(IncomingCallScreen, skipOffstage: false);

  late NoteModel note;
  late AlarmSettings settings;
  late Set<int> nativeRingingIds;
  late List<NoteModel> enabledDbNotes;
  Uri? initialUri;

  Uri openCall({String? noteId, int? alarmId}) =>
      CallNotificationService.buildActionUri(
        action: CallNotificationService.actionOpen,
        noteId: noteId ?? note.id,
        alarmId: alarmId ?? note.alarmId,
      );

  Future<void> sendOpenCall(Uri uri) => messenger.handlePlatformMessage(
        _navigationChannel.name,
        const StandardMethodCodec()
            .encodeMethodCall(MethodCall('onWidgetClicked', uri.toString())),
        (_) {},
      );

  Future<void> sendRingingEvent([int? alarmId]) =>
      messenger.handlePlatformMessage(
        'dev.flutter.pigeon.alarm.AlarmTriggerApi.alarmRang',
        const StandardMessageCodec().encodeMessage([alarmId ?? note.alarmId]),
        (_) {},
      );

  Future<void> openApp(WidgetTester tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(EasyLocalization(
      supportedLocales: const [Locale('en')],
      path: 'assets/translations',
      startLocale: const Locale('en'),
      assetLoader: _Translations(),
      child: MyApp(
        noteDbHelper: _CallNotes(
          note,
          enabledNotesProvider: () => enabledDbNotes,
        ),
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  void pauseApp(WidgetTester tester) {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
  }

  void resumeApp(WidgetTester tester) {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
    NoteAlarmService.invalidateAlarmsCache();
    initialUri = null;
    nativeRingingIds = {};
    enabledDbNotes = [];
    note = NoteModel(
      id: 'call-route',
      title: 'Scheduled call',
      contactId: 'default',
      contactName: 'NoteCaller',
      alarmId: 351,
      alarmTime: DateTime.now().subtract(const Duration(seconds: 1)),
    );
    settings = NoteAlarmService.buildAlarmSettings(note, note.alarmTime);
    messenger.setMockMethodCallHandler(_navigationChannel, (call) async {
      if (call.method == 'getInitialUri') return initialUri?.toString();
      return null;
    });
    messenger.setMockMethodCallHandler(_notificationChannel, (call) async {
      if (call.method == 'canUseFullScreenIntent') return true;
      return null;
    });
    messenger.setMockMethodCallHandler(
      const MethodChannel('home_widget'),
      (call) async => switch (call.method) {
        'setAppGroupId' || 'saveWidgetData' || 'updateWidget' => true,
        _ => null,
      },
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('com.notecaller.app/app_updates'),
      (_) async => {'status': 'unavailable'},
    );
    messenger.setMockDecodedMessageHandler(
      const BasicMessageChannel<Object?>(
        'dev.flutter.pigeon.alarm.AlarmApi.isRinging',
        StandardMessageCodec(),
      ),
      (message) async {
        final alarmId = (message as List<Object?>).single as int?;
        return [
          alarmId == null
              ? nativeRingingIds.isNotEmpty
              : nativeRingingIds.contains(alarmId),
        ];
      },
    );
    for (final method in ['stopAlarm', 'stopAll']) {
      messenger.setMockDecodedMessageHandler(
        BasicMessageChannel<Object?>(
          'dev.flutter.pigeon.alarm.AlarmApi.$method',
          const StandardMessageCodec(),
        ),
        (_) async => [null],
      );
    }
  });

  tearDown(() async {
    await Alarm.stopAll();
  });

  testWidgets('visible snoozed call keeps the English notification label',
      (tester) async {
    await openApp(tester);
    expect(
      find.byWidgetPredicate(
        (widget) => widget is Title && widget.title == 'Notes Assistant',
      ),
      findsWidgets,
    );
    final displayedNames = <String>[];
    messenger.setMockMethodCallHandler(_notificationChannel, (call) async {
      if (call.method == 'setCallUiVisible') {
        displayedNames.add(call.arguments['callerName'] as String);
      }
      return null;
    });
    for (final snoozed in [false, true]) {
      await CallNotificationService.markCallUiVisible(
        note: note,
        alarmId: note.alarmId,
        snoozed: snoozed,
      );
    }
    expect(displayedNames, ['NoteCaller', 'NoteCaller (Snoozed)']);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 20));
  });

  testWidgets('cold call launch and ringing produce one incoming route',
      (tester) async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(
      '${AlarmStorage.prefix}${settings.id}',
      jsonEncode(settings.toJson()),
    );
    initialUri = openCall();
    nativeRingingIds.add(note.alarmId);

    await openApp(tester);

    expect(incoming, findsOneWidget);
    await sendOpenCall(openCall());
    await tester.pump();
    expect(incoming, findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('warm call URI survives permission checks and background launch',
      (tester) async {
    await openApp(tester);
    await AlarmStorage.saveAlarm(settings);
    await CallNotificationService.cleanupLegacyForAlarm(note.alarmId);
    expect(await CallNotificationService.canUseFullScreenIntent(), isTrue);
    expect(incoming, findsNothing);

    await sendOpenCall(openCall());
    await tester.pump();
    expect(incoming, findsNothing);

    nativeRingingIds.add(note.alarmId);
    await sendOpenCall(openCall(noteId: 'wrong-note'));
    await tester.pump();
    expect(incoming, findsNothing);

    await sendOpenCall(openCall());
    await tester.pump();
    expect(incoming, findsOneWidget);
    pauseApp(tester);
    await sendOpenCall(openCall());
    resumeApp(tester);
    await sendRingingEvent();
    await tester.pump();
    expect(incoming, findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('foreground ringing opens a call but skips notification delivery',
      (tester) async {
    await openApp(tester);
    final notificationSettings = NoteAlarmService.buildAlarmSettings(
      note.copyWith(
        deliveryMode: NoteDeliveryMode.notification,
        alarmId: note.alarmId + 1,
      ),
      note.alarmTime,
    );
    await AlarmStorage.saveAlarm(notificationSettings);
    nativeRingingIds.add(notificationSettings.id);
    await sendRingingEvent(notificationSettings.id);
    await sendOpenCall(openCall(alarmId: notificationSettings.id));
    await tester.pump();
    expect(incoming, findsNothing);

    await AlarmStorage.saveAlarm(settings);
    nativeRingingIds.add(note.alarmId);
    await sendRingingEvent();
    await tester.pump();
    expect(incoming, findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a replacement call removes the stale unanswered route',
      (tester) async {
    await openApp(tester);
    await AlarmStorage.saveAlarm(settings);
    nativeRingingIds.add(settings.id);
    await sendRingingEvent();
    await tester.pump();
    expect(incoming, findsOneWidget);

    final next = settings.copyWith(id: settings.id + 1);
    await AlarmStorage.saveAlarm(next);
    nativeRingingIds
      ..clear()
      ..add(next.id);
    await Alarm.stop(settings.id);
    await sendRingingEvent(next.id);
    await tester.pump();
    await tester.pump();
    expect(incoming, findsOneWidget);
    expect(
        tester.widget<IncomingCallScreen>(incoming).alarmSettings.id, next.id);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('resume recovers a live call with no Flutter ringing event',
      (tester) async {
    await openApp(tester);
    pauseApp(tester);
    await AlarmStorage.saveAlarm(settings);
    nativeRingingIds.add(note.alarmId);
    resumeApp(tester);
    await tester.pump();

    expect(incoming, findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
      'cold notecaller://call/open succeeds via DB fallback when AlarmStorage misses entry',
      (tester) async {
    enabledDbNotes = [note];
    initialUri = openCall();
    nativeRingingIds.add(note.alarmId);
    await openApp(tester);
    expect(incoming, findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
      'resume recovers a live call via DB fallback when AlarmStorage misses entry',
      (tester) async {
    await openApp(tester);
    pauseApp(tester);
    enabledDbNotes = [note];
    nativeRingingIds.add(note.alarmId);
    resumeApp(tester);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(incoming, findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
      'warm call URI succeeds for live call whose stored dateTime is skewed into future',
      (tester) async {
    final skewedSettings = NoteAlarmService.buildAlarmSettings(
      note,
      DateTime.now().add(const Duration(minutes: 2)),
    );
    await openApp(tester);
    await AlarmStorage.saveAlarm(skewedSettings);
    nativeRingingIds.add(note.alarmId);
    await sendOpenCall(openCall());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(incoming, findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
