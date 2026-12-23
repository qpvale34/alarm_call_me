import 'dart:ui' as ui show TextDirection;
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:clock_analog/core/performance_trace.dart';
import 'package:clock_analog/model/note_model.dart';
import 'package:clock_analog/services/alarm_health_service.dart';
import 'package:clock_analog/services/permission_service.dart';
import 'package:clock_analog/view/settings_view/reminder_setup_page.dart';
import 'package:clock_analog/view/first_run_setup.dart';
import 'package:clock_analog/view/tutorial_view/tutorial_view.dart';
import 'package:clock_analog/view/settings_view/settings_subpages.dart';
import 'package:clock_analog/view/settings_view/widgets/permission_status_card.dart';
import 'package:clock_analog/view/settings_view/alarm_health_page.dart';
import 'package:clock_analog/view_model/bloc/note_bloc/note_cubit.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Permissions implements PermissionService {
  final statuses = <String, bool>{'notification': false};
  final opened = <String>[];
  bool canOpen = true;
  ReminderCallChannelStatus? callChannelStatus;

  @override
  Future<Map<String, bool>> getPermissionStatuses() async => Map.of(statuses);

  @override
  Future<ReminderCallChannelStatus?> getReminderCallChannelStatus() async =>
      callChannelStatus;

  @override
  Future<bool> openPermissionSettings(String permissionKey) async {
    opened.add(permissionKey);
    return canOpen;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Health extends AlarmHealthService {
  _Health() : super(permissionService: _Permissions());

  _Permissions get permissions => permissionService as _Permissions;

  @override
  Future<DateTime?> lastSuccess() async => null;
}

NoteModel _note(String id, AlarmSyncState state, {DateTime? alarmTime}) =>
    NoteModel(
      id: id,
      title: 'private note title',
      contactId: 'test',
      contactName: 'private contact',
      alarmTime: alarmTime ?? DateTime(2026, 12, 15),
      alarmId: 1,
      alarmSyncState: state,
    );

class _Notes extends NoteCubit {
  List<NoteModel> _notes = [];
  int createCalls = 0;
  DateTime? requestedTime;
  final creation = Completer<NoteModel?>();

  @override
  List<NoteModel> get notes => _notes;

  void updateNotes(List<NoteModel> notes) {
    _notes = notes;
    emit(NoteLoaded(notes));
  }

  @override
  Future<NoteModel?> createNote({
    required String title,
    String? textContent,
    String? voiceNotePath,
    List<String>? voiceNotePaths,
    String? audioFilePath,
    List<String>? imagePaths,
    List<String>? videoPaths,
    List<String>? links,
    required String contactId,
    required String contactName,
    String? contactImagePath,
    String? notificationAvatarPath,
    required DateTime alarmTime,
    String? ringtonePath,
    List<int>? repeatDays,
    bool isPinned = false,
    NoteDeliveryMode deliveryMode = NoteDeliveryMode.call,
    int? monthlyDay,
    String? colorPalette,
    String? titleColorPalette,
    String? readerVoiceName,
    String? readerVoiceLocale,
  }) {
    createCalls++;
    requestedTime = alarmTime;
    return creation.future;
  }
}

class _TestLoader extends AssetLoader {
  const _TestLoader(this.translations);

  final Map<String, dynamic> translations;

  @override
  Future<Map<String, dynamic>> load(String path, Locale locale) async =>
      translations;
}

const _testButton = ValueKey('alarm-health-test-reminder');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
  });

  setUp(PerformanceTrace.reset);
  tearDown(PerformanceTrace.reset);

  Future<NavigatorState> mountHome(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    const locale = Locale('en');
    final translations = jsonDecode(
      File('assets/translations/en.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(EasyLocalization(
      supportedLocales: const [locale],
      path: 'assets/translations',
      startLocale: locale,
      assetLoader: _TestLoader(translations),
      saveLocale: false,
      child: Builder(builder: (context) {
        return MaterialApp(
          navigatorKey: navigator,
          locale: context.locale,
          supportedLocales: context.supportedLocales,
          localizationsDelegates: context.localizationDelegates,
          home: const Scaffold(),
        );
      }),
    ));
    await tester.pumpAndSettle();
    return navigator.currentState!;
  }

  Future<void> startSetup(NavigatorState navigator, _Permissions permissions,
          {Future<bool> Function()? isRinging}) =>
      showFirstRunSetup(
        navigator: navigator,
        canShow: () => true,
        isRinging: isRinging ?? () async => false,
        permissionService: permissions,
      );

  testWidgets('reminder setup opens Android settings and refreshes on return',
      (tester) async {
    final permissions = _Permissions()
      ..callChannelStatus = ReminderCallChannelStatus.notCreated;
    const keys = [
      'notification',
      'exactAlarm',
      'fullScreenIntent',
      'batteryOptimization',
    ];
    permissions.statuses.addEntries(keys.map((key) => MapEntry(key, false)));
    final navigator = await mountHome(tester);
    final finished = startSetup(navigator, permissions);
    await tester.pumpAndSettle();
    expect(permissions.opened, isEmpty);
    expect(
      find.text('Created when a call reminder first rings'),
      findsOneWidget,
    );

    for (final key in keys) {
      final card = find.byKey(ValueKey('reminder-setup-$key'));
      final action =
          find.descendant(of: card, matching: find.text('Open settings'));
      await tester.scrollUntilVisible(
        action,
        150,
        scrollable: find.byType(Scrollable),
      );
      await tester.tap(action);
      await tester.pumpAndSettle();
    }
    expect(permissions.opened, keys);
    expect(find.text('Set up later'), findsOneWidget);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    permissions.statuses.updateAll((_, __) => true);
    permissions.callChannelStatus = ReminderCallChannelStatus.blocked;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    final channel = find.byKey(
      const ValueKey('reminder-setup-reminderCallChannel'),
    );
    final channelSettings = find.descendant(
      of: channel,
      matching: find.text('Open settings'),
    );
    await tester.scrollUntilVisible(
      channelSettings,
      -150,
      scrollable: find.byType(Scrollable),
    );
    expect(find.text('Blocked'), findsOneWidget);
    expect(find.text('Set up later'), findsOneWidget);
    await tester.tap(channelSettings);
    await tester.pumpAndSettle();
    expect(permissions.opened, [...keys, 'reminderCallChannel']);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    permissions.callChannelStatus = ReminderCallChannelStatus.reduced;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Reduced priority'), findsOneWidget);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    permissions.callChannelStatus = ReminderCallChannelStatus.enabled;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Open settings'), findsNothing);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.byType(ReminderSetupPage), findsNothing);
    expect(find.byType(TutorialView), findsOneWidget);
    await tester.tap(find.byKey(const Key('tutorial_skip')));
    await tester.pumpAndSettle();
    await finished;
    expect(navigator.canPop(), isFalse);
  });

  testWidgets('setting permissions up later offers the tutorial only once',
      (tester) async {
    final navigator = await mountHome(tester);
    final permissions = _Permissions();
    final finished = startSetup(navigator, permissions);
    await tester.pumpAndSettle();
    expect(find.byType(TutorialView), findsNothing);
    await tester.tap(find.text('Set up later'));
    await tester.pumpAndSettle();
    expect(find.byType(TutorialView), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(ReminderSetupPage.dismissedPreference), isTrue);
    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();
    await finished;

    unawaited(startSetup(navigator, permissions));
    await tester.pumpAndSettle();
    expect(navigator.canPop(), isFalse);

    navigator.push<void>(MaterialPageRoute(
      builder: (_) => ReminderSetupPage(
        firstRun: false,
        permissionService: permissions,
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(navigator.canPop(), isFalse);
    expect(find.byType(TutorialView), findsNothing);
  });

  testWidgets('a ringing alarm takes priority over the tutorial',
      (tester) async {
    final navigator = await mountHome(tester);
    var ringing = false;
    final finished =
        startSetup(navigator, _Permissions(), isRinging: () async => ringing);
    await tester.pumpAndSettle();
    ringing = true;
    await tester.tap(find.text('Set up later'));
    await tester.pumpAndSettle();
    expect(find.byType(TutorialView), findsNothing);
    expect(navigator.canPop(), isFalse);
    await finished;
  });

  Future<void> openPage(
    WidgetTester tester,
    _Notes notes,
    _Health health, {
    String language = 'en',
    double textScale = 1,
  }) async {
    final translations = jsonDecode(
      File('assets/translations/$language.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final locale = Locale(language);
    await tester.pumpWidget(EasyLocalization(
      supportedLocales: [locale],
      path: 'assets/translations',
      startLocale: locale,
      assetLoader: _TestLoader(translations),
      saveLocale: false,
      child: NeumorphicTheme(
        theme: const NeumorphicThemeData(baseColor: Color(0xffe0e5ec)),
        child: Builder(builder: (context) {
          return MaterialApp(
            locale: context.locale,
            supportedLocales: context.supportedLocales,
            localizationsDelegates: context.localizationDelegates,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(textScale)),
              child: child!,
            ),
            home: AlarmHealthPage(noteCubit: notes, healthService: health),
          );
        }),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> scrollTo(WidgetTester tester, Finder target) async {
    await tester.scrollUntilVisible(
      target,
      160,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
  }

  const managePermissions = ValueKey('alarm-health-manage-permissions');
  const notificationPermission = ValueKey('permission-notification');

  Future<Finder> openNotificationSettings(WidgetTester tester) async {
    await tester.tap(find.byKey(managePermissions));
    await tester.pumpAndSettle();
    expect(find.byType(PermissionsSettingsPage), findsOneWidget);
    final card = find.byKey(notificationPermission);
    await scrollTo(tester, card);
    final action = find.descendant(
      of: card,
      matching: find.text('Open settings'),
    );
    await tester.ensureVisible(action);
    return action;
  }

  testWidgets(
      'shared permission settings reflect grants and revocations on resume',
      (tester) async {
    final notes = _Notes();
    addTearDown(notes.close);
    final health = _Health();
    await openPage(tester, notes, health);

    expect(find.text('missing'), findsOneWidget);
    expect(find.text('unknown'), findsWidgets);
    expect(find.text('Manage permissions'), findsOneWidget);
    final action = await openNotificationSettings(tester);
    final card = find.byKey(notificationPermission);

    void expectStatus(bool granted) {
      expect(tester.widget<PermissionStatusCard>(card).isGranted, granted);
    }

    expectStatus(false);
    for (final granted in [true, false]) {
      await tester.tap(action);
      await tester.pumpAndSettle();
      expectStatus(!granted);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      health.permissions.statuses['notification'] = granted;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expectStatus(granted);
    }
    expect(health.permissions.opened, ['notification', 'notification']);

    await tester.tap(find.byKey(const Key('settings_subpage_back_btn')));
    await tester.pumpAndSettle();
    expect(find.byType(AlarmHealthPage), findsOneWidget);
    expect(find.text('missing'), findsOneWidget);
  });

  testWidgets('permission failures are reported and the action can be retried',
      (tester) async {
    final notes = _Notes();
    addTearDown(notes.close);
    final health = _Health()..permissions.canOpen = false;
    await openPage(tester, notes, health);
    final action = await openNotificationSettings(tester);

    await tester.tap(action);
    await tester.pumpAndSettle();
    expect(find.text('Could not open the permission setting.'), findsOneWidget);
    health.permissions.canOpen = true;
    await tester.tap(action);
    await tester.pumpAndSettle();
    expect(health.permissions.opened, ['notification', 'notification']);
  });

  testWidgets('counts update live and narrow Turkish layout shows summaries',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(300, 540);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final notes = _Notes();
    addTearDown(notes.close);
    PerformanceTrace.record('db_write_note', 12);
    await openPage(tester, notes, _Health(), language: 'tr', textScale: 2);

    final pending = find.byKey(const ValueKey('alarm-health-pending'));
    final errors = find.byKey(const ValueKey('alarm-health-errors'));
    await scrollTo(tester, pending);
    expect(Directionality.of(tester.element(pending)), ui.TextDirection.ltr);
    expect(tester.widget<Text>(pending).data, '0');

    notes.updateNotes([
      _note('pending', AlarmSyncState.pending),
      _note('delete', AlarmSyncState.pendingDelete),
      _note('error', AlarmSyncState.error),
      _note('ready', AlarmSyncState.ready),
    ]);
    await tester.pumpAndSettle();

    expect(tester.widget<Text>(pending).data, '2');
    expect(tester.widget<Text>(errors).data, '1');
    expect(find.text('private note title'), findsNothing);
    expect(find.text('private contact'), findsNothing);

    final metric = find.textContaining('p95');
    await scrollTo(tester, metric);
    expect(metric, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('test reminder guards double taps and reports pending scheduling',
      (tester) async {
    final notes = _Notes();
    addTearDown(notes.close);
    await openPage(tester, notes, _Health());
    final target = find.byKey(_testButton);
    await scrollTo(tester, target);
    expect(notes.createCalls, 0);
    final earliest = DateTime.now().add(const Duration(minutes: 1));

    await tester.tap(target);
    await tester.tap(target);
    await tester.pumpAndSettle();
    expect(notes.createCalls, 1);
    expect(notes.requestedTime!.isBefore(earliest), isFalse);
    expect(
        notes.requestedTime!
            .isAfter(DateTime.now().add(const Duration(minutes: 1))),
        isFalse);
    expect(tester.widget<NeumorphicButton>(target).onPressed, isNull);

    notes.creation.complete(
      _note('test', AlarmSyncState.pending, alarmTime: notes.requestedTime),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Alarm scheduling is pending.'), findsOneWidget);
    expect(find.textContaining('Test alarm scheduled for'), findsNothing);
  });

  testWidgets('an error sync state reports test reminder failure',
      (tester) async {
    final notes = _Notes();
    addTearDown(notes.close);
    await openPage(tester, notes, _Health());
    final target = find.byKey(_testButton);
    await scrollTo(tester, target);
    await tester.tap(target);
    notes.creation.complete(_note('test', AlarmSyncState.error));
    await tester.pumpAndSettle();

    expect(find.text('Could not schedule the test alarm.'), findsOneWidget);
    expect(tester.widget<NeumorphicButton>(target).onPressed, isNotNull);
  });
}
