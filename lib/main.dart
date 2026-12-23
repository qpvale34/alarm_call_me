import 'dart:convert';
import 'package:clock_analog/services/legacy_voice_pack_cleanup.dart';
import 'package:clock_analog/services/premium_action_queue.dart';
import 'package:clock_analog/view/common_widget/premium_feature_gate.dart';
import 'dart:async';
import 'dart:io';
import 'package:alarm/alarm.dart';
import 'package:alarm/service/alarm_storage.dart';
import 'package:clock_analog/core/security/security_guard.dart';
import 'package:clock_analog/services/alarm_coordinator.dart';
import 'package:clock_analog/services/alarm_minute_conflict.dart';
import 'package:clock_analog/services/app_language.dart';
import 'package:clock_analog/services/call_occurrence_repository.dart';
import 'package:clock_analog/services/call_notification_service.dart';
import 'package:clock_analog/services/caller_avatar_service.dart';
import 'package:clock_analog/services/daily_alarm_maintenance_service.dart';
import 'package:clock_analog/services/deep_link_router.dart';
import 'package:clock_analog/services/shared_image_service.dart';
import 'package:clock_analog/services/home_widget_sync_helper.dart';
import 'package:clock_analog/services/note_alarm_service.dart';
import 'package:clock_analog/services/premium_service.dart';
import 'package:clock_analog/services/privacy_service.dart';
import 'package:clock_analog/services/privacy_route_observer.dart';
import 'package:clock_analog/services/backup_share_service.dart';
import 'package:clock_analog/view/common_widget/privacy_gate.dart';
import 'package:clock_analog/services/tts_service.dart';
import 'package:clock_analog/services/voice_customization_service.dart';
import 'package:clock_analog/services/sound_settings_service.dart';
import 'package:clock_analog/services/widget_navigation_queue.dart';
import 'package:clock_analog/view/call_view/active_call_screen.dart';
import 'package:clock_analog/view/call_view/incoming_call_screen.dart';
import 'package:clock_analog/view/home_view/home_view.dart';
import 'package:clock_analog/view/note_view/note_editor_view.dart';
import 'package:clock_analog/view/note_view/natural_quick_note_view.dart';
import 'package:clock_analog/view/note_view/quick_voice_note_view.dart';
import 'package:clock_analog/view/settings_view/premium_page.dart';
import 'package:clock_analog/view/settings_view/reminder_setup_page.dart';
import 'package:clock_analog/view_model/bloc/note_bloc/note_cubit.dart';
import 'package:clock_analog/core/logger.dart';
import 'package:clock_analog/core/performance_trace.dart';
import 'package:clock_analog/view_model/database_helper/note_db_helper.dart';
import 'package:clock_analog/model/note_model.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:clock_analog/res/app_themes.dart';
import 'package:home_widget/home_widget.dart';
import 'package:clock_analog/view_model/bloc/theme_bloc/theme_cubit.dart';
import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:shared_preferences/shared_preferences.dart';

@pragma('vm:entry-point')
void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  PaintingBinding.instance.imageCache.maximumSize = 100;
  PaintingBinding.instance.imageCache.maximumSizeBytes = 35 << 20;
  final startupSpan = PerformanceTrace.start('cold_start_to_first_frame');
  final initialLocale = await AppLanguage.load(initialize: true);
  await Future.wait([
    EasyLocalization.ensureInitialized(),
    initializeDateFormatting('tr_TR', null),
  ]);
  unawaited(
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]),
  );

  runApp(
    EasyLocalization(
      supportedLocales: const [
        Locale('tr'),
        Locale('en'),
      ],
      path: 'assets/translations',
      fallbackLocale: initialLocale,
      startLocale: initialLocale,
      child: const MyApp(),
    ),
  );
  WidgetsBinding.instance.addPostFrameCallback((_) {
    startupSpan.end();
    unawaited(AppLanguage.syncAndroid(initialLocale));
  });
}

class MyApp extends StatefulWidget {
  const MyApp({super.key, this.noteDbHelper});

  final NoteDbHelper? noteDbHelper;

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> with WidgetsBindingObserver {
  static const _callerAvatarMigrationKey = 'migration.caller_avatar_quality';
  static const _callerAvatarMigrationVersion = 'v1';
  StreamSubscription? _alarmSubscription;
  StreamSubscription<Uri?>? _widgetClickSubscription;
  late final NoteDbHelper _noteDbHelper = widget.noteDbHelper ?? NoteDbHelper();
  final AlarmCoordinator _alarmCoordinator = const AlarmCoordinator();
  late final CallOccurrenceRepository _callOccurrenceRepository =
      CallOccurrenceRepository(database: _noteDbHelper);
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  final _homeKey = GlobalKey<HomeScreenState>();
  final Completer<void> _navigatorReady = Completer<void>();
  final ValueNotifier<bool> _isAppInBackground = ValueNotifier<bool>(false);
  final ValueNotifier<bool> _privacyCallActive = ValueNotifier<bool>(false);
  late final _privacyCallObserver =
      PrivacyCallRouteObserver(_privacyCallActive);
  late final _privacyBackObserver =
      PrivacyBackObserver(callActive: _privacyCallActive);
  bool _alarmServicesReady = false;
  Future<void>? _alarmInitialization;
  Future<void>? _alarmStorageInitialization;
  bool _coldStartNavigationHandled = false;
  final WidgetNavigationQueue _widgetNavigationQueue = WidgetNavigationQueue();
  final PremiumActionQueue _naturalNoteQueue = PremiumActionQueue();

  final Map<int, NoteModel> _noteCache = {};
  Set<int> _previousRingingAlarmIds = <int>{};
  final Map<int, AlarmSettings> _activeRingingAlarms = <int, AlarmSettings>{};
  final Set<int> _presentedIncomingAlarmIds = <int>{};
  final Set<int> _presentedActiveAlarmIds = <int>{};

  // MethodChannel: MainActivity'den gelen widget tıklama olayları için
  static const _widgetChannel = MethodChannel('com.notecaller.app/widget');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    // MethodChannel: MainActivity'nin onNewIntent'ten gönderdiği
    // "onWidgetClicked" metodunu dinle (uygulama arkaplandayken widget tıklamaları)
    _widgetChannel.setMethodCallHandler((call) async {
      AppLogger.log("📱 MethodChannel event: ${call.method}");
      if (call.method == 'quickNotePending') {
        await _takeQuickNote();
      } else if (call.method == 'onWidgetClicked') {
        final args = call.arguments;
        final uriStr = args as String?;
        if (uriStr != null) {
          final uri = Uri.tryParse(uriStr);
          if (uri != null) _handleWidgetNavigation(uri);
        }
      }
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      final initialUri = _consumeInitialUri();
      unawaited(_bootstrapAfterFirstFrame(initialUri));
    });
  }

  Future<void> _bootstrapAfterFirstFrame(Future<void> initialUri) async {
    final span = PerformanceTrace.start('post_frame_bootstrap');
    try {
      unawaited(LegacyVoicePackCleanup.remove());
      final widgetNavigationReady = _initHomeWidgetNavigation(initialUri);
      unawaited(PremiumService.instance.initialize());
      unawaited(PrivacyService.instance.initialize());
      unawaited(
          BackupShareService().cleanupExpiredExports().catchError((Object e) {
        AppLogger.log('Expired shared backup cleanup could not finish.');
      }));
      unawaited(_noteDbHelper.pruneExpiredTrash().catchError((Object e) {
        AppLogger.log('Expired trash cleanup could not finish.');
        return 0;
      }));
      await _ensureAlarmRuntimeInitialized();
      if (Platform.isAndroid) {
        unawaited(_offerReminderSetup(initialUri, widgetNavigationReady));
      }
      await _reconcileCallerAvatars();

      unawaited(_syncAlarmsOnStartup());
      unawaited(_checkSecurity());
      unawaited(_warmNonCriticalServices());
      unawaited(_callOccurrenceRepository.pruneExpired());
    } catch (e, stackTrace) {
      AppLogger.error('Post-frame bootstrap failed', e, stackTrace);
    } finally {
      span.end();
    }
  }

  Future<void> _offerReminderSetup(
    Future<void> initialUri,
    Future<void> widgetNavigationReady,
  ) async {
    try {
      await Future.wait([
        initialUri,
        widgetNavigationReady,
        _navigatorReady.future,
      ]);
      final preferences = await SharedPreferences.getInstance();
      if (preferences.getBool(ReminderSetupPage.dismissedPreference) == true ||
          _coldStartNavigationHandled ||
          await Alarm.isRinging()) {
        return;
      }
      final navigator = _navigatorKey.currentState;
      if (!mounted ||
          navigator == null ||
          navigator.canPop() ||
          _coldStartNavigationHandled ||
          _widgetNavigationQueue.hasPending ||
          _activeRingingAlarms.isNotEmpty ||
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
        return;
      }
      await navigator.push<void>(
        MaterialPageRoute(builder: (_) => const ReminderSetupPage()),
      );
      await preferences.setBool(ReminderSetupPage.dismissedPreference, true);
    } catch (error, stackTrace) {
      AppLogger.error('Reminder setup could not open', error, stackTrace);
    }
  }

  Future<void> _reconcileCallerAvatars() async {
    final span = PerformanceTrace.start('caller_avatar_reconciliation');
    try {
      const avatarService = CallerAvatarService();
      final notes = await _noteDbHelper.getAll();
      final referencedPaths = <String>{
        for (final note in notes) ...[
          if (note.contactImagePath != null) note.contactImagePath!,
          if (note.notificationAvatarPath != null) note.notificationAvatarPath!,
        ],
      };

      if (await _noteDbHelper.getIntegrationValue(_callerAvatarMigrationKey) ==
          _callerAvatarMigrationVersion) {
        unawaited(avatarService.pruneUnreferenced(referencedPaths));
        return;
      }
      for (final note in notes) {
        final sourcePath = note.contactImagePath?.trim();
        if (sourcePath == null || sourcePath.isEmpty) {
          continue;
        }
        if (!sourcePath.startsWith('assets/') &&
            !await File(sourcePath).exists()) {
          AppLogger.log(
            'Caller avatar source is missing; keeping existing avatar for ${note.id}.',
          );
          continue;
        }
        final prepared = await avatarService.prepare(sourcePath);
        if (prepared.displayImagePath != null) {
          referencedPaths.add(prepared.displayImagePath!);
        }
        if (prepared.notificationImagePath != null) {
          referencedPaths.add(prepared.notificationImagePath!);
        }
        if (prepared.displayImagePath == note.contactImagePath &&
            prepared.notificationImagePath == note.notificationAvatarPath) {
          continue;
        }
        await _noteDbHelper.updateCallerAvatarPaths(
          noteId: note.id,
          contactImagePath: prepared.displayImagePath,
          notificationAvatarPath: prepared.notificationImagePath,
        );
      }
      await _noteDbHelper.putIntegrationValue(
        _callerAvatarMigrationKey,
        _callerAvatarMigrationVersion,
      );
      unawaited(avatarService.pruneUnreferenced(referencedPaths));
    } catch (e, stackTrace) {
      AppLogger.error('Caller avatar reconciliation failed', e, stackTrace);
    } finally {
      span.end();
    }
  }

  Future<void> _ensureAlarmRuntimeInitialized() {
    return _alarmInitialization ??= _initializeAlarmRuntime();
  }

  Future<void> _initializeAlarmStorage() {
    _setupAlarmListener();
    return Alarm.initializeStorageAndCallbacks();
  }

  Future<void> _ensureAlarmStorageReady() =>
      _alarmStorageInitialization ??= _initializeAlarmStorage();

  Future<void> _initializeAlarmRuntime() async {
    await _ensureAlarmStorageReady();
    await Alarm.checkAlarm();
    if (!mounted || _alarmServicesReady) return;
    _alarmServicesReady = true;
    await _recoverRingingAlarm();
  }

  Future<void> _warmNonCriticalServices() async {
    final span = PerformanceTrace.start('non_critical_service_warmup');
    try {
      await Future.wait([
        DailyAlarmMaintenanceService.initialize(),
        SoundSettingsService().load(),
        VoiceCustomizationService().load().then((_) => TtsService().init()),
      ]);
    } catch (e, stackTrace) {
      AppLogger.error('Non-critical service warmup failed', e, stackTrace);
    } finally {
      span.end();
    }
  }

  Future<void> _takeQuickNote() async {
    if (!Platform.isAndroid || !mounted) return;
    try {
      final pending =
          await _widgetChannel.invokeMethod<String>('takeQuickNote');
      if (pending != null && mounted) {
        _handleWidgetNavigation(Uri.parse(pending));
      }
    } on PlatformException catch (e) {
      AppLogger.log('Quick Note delivery failed: ${e.code}');
    } on MissingPluginException {
      // The Android activity is being attached again.
    }
  }

  Future<void> _consumeInitialUri() async {
    try {
      final initialUri = await _widgetChannel.invokeMethod<String>(
        'getInitialUri',
      );
      AppLogger.log('📱 Initial deep link received: ${initialUri != null}');
      if (initialUri != null) {
        final uri = Uri.tryParse(initialUri);
        if (uri != null) {
          _handleColdStartNavigation(uri);
        }
      }
    } catch (e) {
      AppLogger.error('getInitialUri error', e);
    }
  }

  Future<void> _initHomeWidgetNavigation(Future<void> nativeLaunch) async {
    try {
      await _widgetClickSubscription?.cancel();
      _widgetClickSubscription = HomeWidget.widgetClicked.listen((Uri? uri) {
        if (uri != null) {
          AppLogger.log("📱 home_widget warm navigation received");
          _handleWidgetNavigation(uri);
        }
      });

      await HomeWidget.setAppGroupId('group.com.notecaller.app');

      // An Android activity intent is authoritative. Only consult the plugin
      // after getInitialUri has completed, otherwise its fallback can win.
      await nativeLaunch;
      final launchedUri = _coldStartNavigationHandled
          ? null
          : await HomeWidget.initiallyLaunchedFromHomeWidget();
      if (launchedUri != null && !_coldStartNavigationHandled) {
        AppLogger.log("📱 home_widget cold navigation received");
        _handleColdStartNavigation(launchedUri);
      }

      unawaited(_syncInitialHomeWidget());
    } catch (e) {
      AppLogger.log("HomeWidget init failed: $e");
    }
  }

  Future<void> _syncInitialHomeWidget() async {
    try {
      final navContext = _navigatorKey.currentContext;
      if (navContext != null && navContext.mounted) {
        await navContext.read<NoteCubit>().updateHomeWidget(navContext, true);
      } else {
        final notes = await _noteDbHelper.getAll();
        await HomeWidgetSyncHelper().scheduleUpdate(
          () => notes,
          mounted ? context : null,
          true,
        );
      }
    } catch (e) {
      AppLogger.log("HomeWidget initial sync failed: $e");
    }
  }

  void _handleColdStartNavigation(Uri uri) {
    if (_coldStartNavigationHandled && uri.host != 'call') return;
    _coldStartNavigationHandled = true;
    _handleWidgetNavigation(uri);
  }

  void _handleWidgetNavigation(Uri uri) {
    final route = DeepLinkRoute.parse(uri);
    final navContext = _navigatorKey.currentContext;
    if (route.type != DeepLinkRouteType.call &&
        (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
            navContext == null ||
            !navContext.mounted)) {
      _widgetNavigationQueue.enqueue(uri);
      return;
    }
    switch (route.type) {
      case DeepLinkRouteType.createNote:
        unawaited(_openCreateNote(initialAction: route.initialAction));
        break;
      case DeepLinkRouteType.call:
        unawaited(_handleCallDeepLink(route.uri));
        break;
      case DeepLinkRouteType.openNote:
        unawaited(_openNoteById(route.noteId!));
        break;
      case DeepLinkRouteType.openApp:
        _refreshNotes();
        final navContext = _navigatorKey.currentContext;
        if (navContext != null && navContext.mounted) {
          unawaited(
            navContext.read<NoteCubit>().updateHomeWidget(navContext, true),
          );
        }
        break;
      case DeepLinkRouteType.quickVoice:
        unawaited(_naturalNoteQueue.run(
            'voice', () => _openNaturalNoteDraft(null, const [], voice: true)));
        break;
      case DeepLinkRouteType.naturalNote:
        unawaited(_openNaturalNote(
          route.naturalNoteText,
          route.naturalNoteImageTokens,
        ));
        break;
      case DeepLinkRouteType.premium:
        unawaited(_openPremium());
        break;
      case DeepLinkRouteType.invalid:
        AppLogger.log('⚠️ ${route.reason ?? "Invalid deep link"}');
        break;
    }
  }

  Future<void> _openPremium() async {
    final navigator = _navigatorKey.currentState;
    if (navigator == null) return;
    if (PremiumService.instance.unlocked) {
      await PremiumPage.open(navigator);
    } else {
      await ensurePremiumAccess(navigator);
    }
  }

  Future<void> _openNaturalNote(
    String? initialText,
    List<String> imageTokens,
  ) =>
      _naturalNoteQueue.run(
        jsonEncode([initialText, imageTokens]),
        () => _openNaturalNoteDraft(initialText, List<String>.of(imageTokens)),
      );

  Future<void> _openNaturalNoteDraft(
      String? initialText, List<String> imageTokens,
      {bool voice = false}) async {
    await _navigatorReady.future;
    final nav = _navigatorKey.currentState;
    if (nav == null || !mounted) return;
    final context = _navigatorKey.currentContext;
    if (context == null || !context.mounted) return;
    if (!await ensurePremiumAccess(nav) || !mounted || !context.mounted) return;
    final imagePaths =
        await const SharedImageService().resolveTokens(imageTokens);
    if (!mounted || !context.mounted) return;
    final note = await showDialog<NoteModel>(
      context: context,
      useRootNavigator: true,
      builder: (_) => voice
          ? const QuickVoiceNoteView()
          : NaturalQuickNoteView(
              initialText: initialText,
              initialImagePaths: imagePaths,
              onDeleted: () => _homeKey.currentState?.showActiveTab(),
            ),
    );
    if (note == null || !mounted) return;
    _homeKey.currentState?.revealNote(note.id);
  }

  void _drainPendingWidgetNavigation() {
    final navContext = _navigatorKey.currentContext;
    if (navContext == null || !navContext.mounted) return;
    final uri = _widgetNavigationQueue.consumeIfResumed(
      WidgetsBinding.instance.lifecycleState,
    );
    if (uri == null) return;
    _handleWidgetNavigation(uri);
  }

  void _onNavigatorFrame(Duration _) {
    if (!mounted || _navigatorKey.currentState == null) return;
    if (!_navigatorReady.isCompleted) _navigatorReady.complete();
    _drainPendingWidgetNavigation();
  }

  Future<void> _handleCallDeepLink(Uri uri) async {
    final action = CallNotificationService.fromActionUri(uri);
    if (action == null) return;
    try {
      await _ensureAlarmStorageReady();
      await _navigatorReady.future;
      if (mounted) await _handleCallNotificationAction(action);
    } catch (error, stackTrace) {
      AppLogger.error('Call deep link failed', error, stackTrace);
    }
  }

  Future<void> _openCreateNote({String? initialAction}) async {
    await _navigatorReady.future;
    if (!mounted) return;
    final navigator = _navigatorKey.currentState;
    if (navigator == null) return;
    var deleted = false;
    final id = await NoteEditorView.open(
      navigator,
      initialAction: initialAction,
      onDeleted: () => deleted = true,
    );
    if (deleted) {
      _homeKey.currentState?.showActiveTab();
      return;
    }
    if (id != null) _homeKey.currentState?.revealNote(id);
  }

  Future<void> _openNoteById(String noteId) async {
    for (var attempt = 0; attempt < 20; attempt++) {
      if (_navigatorKey.currentContext != null &&
          _navigatorKey.currentState != null) {
        break;
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    final context = _navigatorKey.currentContext;
    if (context == null || !context.mounted) return;

    final cubit = context.read<NoteCubit>();
    if (cubit.state is NoteInitial) {
      await cubit.loadNotes();
    } else if (cubit.state is NoteLoading) {
      await cubit.stream
          .firstWhere((state) => state is! NoteLoading)
          .timeout(const Duration(seconds: 5), onTimeout: () => cubit.state);
    }

    NoteModel? targetNote;
    for (final note in cubit.notes) {
      if (note.id == noteId) {
        targetNote = note;
        break;
      }
    }
    if (targetNote == null) {
      targetNote = await _noteDbHelper.getById(noteId);
      // The widget can point at a newer database snapshot than the open UI.
      if (targetNote != null) await cubit.loadNotes(showLoading: false);
    }

    if (targetNote == null) {
      AppLogger.log("Note not found: $noteId");
      return;
    }
    final navigator = _navigatorKey.currentState;
    if (navigator == null) return;
    var deleted = false;
    final id = await NoteEditorView.open(
      navigator,
      existingNote: targetNote,
      onDeleted: () => deleted = true,
    );
    if (deleted) {
      _homeKey.currentState?.showActiveTab();
      return;
    }
    if (id != null) _homeKey.currentState?.revealNote(id);
  }

  void _refreshNotes() {
    final context = _navigatorKey.currentContext;
    if (context != null) {
      unawaited(context.read<NoteCubit>().loadNotes(showLoading: false));
    }
  }

  Future<void> _syncAlarmsOnStartup() async {
    final span = PerformanceTrace.start('startup_alarm_reconcile');
    try {
      final allAlarms =
          await NoteAlarmService.getAlarmsCached(forceRefresh: true);
      final now = DateTime.now();

      final knownRingingIds = <int>{
        ..._activeRingingAlarms.keys,
        ...Alarm.ringing.value.alarms.map((alarm) => alarm.id),
      };
      final anyLiveRinging = await Alarm.isRinging();
      // [M-05] Skip sync only for notes with alarms currently ringing or due
      // within the last 2 minutes (never skip future alarms).
      final ringingAlarms = <AlarmSettings>[];
      for (final alarm in allAlarms) {
        if (NoteAlarmService.isAlarmCurrentlyRingingOrDue(
              alarm,
              now,
              activeRingingIds: knownRingingIds,
            ) ||
            (anyLiveRinging &&
                !alarm.notificationSettings.androidNotificationOnly &&
                await Alarm.isRinging(alarm.id))) {
          ringingAlarms.add(alarm);
        }
      }

      final ringingNoteIds = <String>{};
      for (final alarm in [
        ...ringingAlarms,
        ..._activeRingingAlarms.values,
        ...Alarm.ringing.value.alarms,
      ]) {
        if (alarm.notificationSettings.androidNotificationOnly) continue;
        final noteId = NoteAlarmService.resolveNoteIdFromAlarmSettings(alarm);
        if (noteId != null) {
          ringingNoteIds.add(noteId);
        }
      }
      final enabledNotes = await _noteDbHelper.getEnabled();
      if (anyLiveRinging && ringingNoteIds.isEmpty) {
        for (final note in enabledNotes) {
          if (note.deliveryMode != NoteDeliveryMode.call) continue;
          final candidateIds = <int>{
            note.alarmId,
            if (note.snoozeAlarmId != null) note.snoozeAlarmId!,
            NoteAlarmService.dailyOccurrenceAlarmId(
              note,
              now.subtract(const Duration(days: 1)),
            ),
            NoteAlarmService.dailyOccurrenceAlarmId(note, now),
            NoteAlarmService.dailyOccurrenceAlarmId(
              note,
              now.add(const Duration(days: 1)),
            ),
          };
          for (final candidateId in candidateIds) {
            if (await Alarm.isRinging(candidateId)) {
              ringingNoteIds.add(note.id);
              break;
            }
          }
        }
      }
      for (final repair in existingAlarmFallbacks(enabledNotes,
          now: now, ringingNoteIds: ringingNoteIds)) {
        await _noteDbHelper.updateAlarmStateIfCurrent(repair.copyWith(
          alarmSyncState: AlarmSyncState.pending,
          alarmSyncUpdatedAt: DateTime.now(),
          clearAlarmSyncError: true,
        ));
      }

      // Each pending note is already fully reconciled, including its snooze.
      // Never re-schedule a deleted note or mask a retry failure with stale data.
      final handled = await _reconcilePersistedAlarmStates(ringingNoteIds);
      final current = await _noteDbHelper.getEnabled();
      final skip = {...ringingNoteIds, ...handled};
      _noteCache.clear();
      for (final note in current) {
        if (note.alarmSyncState != AlarmSyncState.ready) skip.add(note.id);
        if (!note.isMarkedForDelete) _noteCache[note.alarmId] = note;
      }
      final failures = await NoteAlarmService.syncEnabledNotesOnStartup(
        current,
        now: DateTime.now(),
        ringingNoteIds: skip,
      );
      for (final note in current) {
        final failure = failures[note.id];
        if (failure == null) continue;
        await _noteDbHelper.updateAlarmStateIfCurrent(note.copyWith(
          alarmSyncState: AlarmSyncState.error,
          alarmSyncUpdatedAt: DateTime.now(),
          alarmSyncError: failure.toString(),
        ));
      }
      await _restorePersistedSnoozes(skip);
      _refreshNotes();
    } catch (e) {
      AppLogger.error("Error during alarm sync", e);
    } finally {
      span.end();
    }
  }

  Future<Set<String>> _reconcilePersistedAlarmStates(
      Set<String> ringingNoteIds) async {
    final pendingNotes = await _noteDbHelper.getAwaitingAlarmSync();
    for (final note in pendingNotes) {
      if (ringingNoteIds.contains(note.id)) {
        continue;
      }
      try {
        if (note.alarmSyncState == AlarmSyncState.pendingDelete) {
          await _alarmCoordinator.cancelNote(note);
          await _noteDbHelper.delete(note.id);
          continue;
        }

        if (note.isEnabled) {
          final operation = await _alarmCoordinator.scheduleTrackedNote(note);
          final deferredWork = operation.deferredWork;
          if (deferredWork != null) {
            await deferredWork();
          }
          if (note.hasPendingSnooze) {
            await _alarmCoordinator.restoreSnooze(note);
          }
        } else {
          await _alarmCoordinator.cancelNote(note);
        }
        await _noteDbHelper.updateAlarmStateIfCurrent(
          note.copyWith(
            alarmSyncState: AlarmSyncState.ready,
            alarmSyncUpdatedAt: DateTime.now(),
            clearAlarmSyncError: true,
          ),
        );
      } catch (error, stackTrace) {
        AppLogger.error(
          'Persistent alarm reconciliation failed for note=${note.id}',
          error,
          stackTrace,
        );
        await _noteDbHelper.updateAlarmStateIfCurrent(
          note.copyWith(
            alarmSyncState: note.alarmSyncState == AlarmSyncState.pendingDelete
                ? AlarmSyncState.pendingDelete
                : AlarmSyncState.error,
            alarmSyncUpdatedAt: DateTime.now(),
            alarmSyncError: error.toString(),
          ),
        );
      }
    }
    return pendingNotes.map((note) => note.id).toSet();
  }

  Future<void> _restorePersistedSnoozes(Set<String> skip) async {
    final snoozedNotes = await _noteDbHelper.getNotesWithSnooze();
    for (final note in snoozedNotes) {
      if (skip.contains(note.id)) continue;
      if (!note.isEnabled || !note.hasPendingSnooze) {
        await _noteDbHelper.updateAlarmStateIfCurrent(
          note.copyWith(
            clearSnoozeDuration: true,
            clearSnoozeUntil: true,
            clearSnoozeAlarmId: true,
          ),
        );
        continue;
      }
      try {
        await _alarmCoordinator.restoreSnooze(note);
      } catch (error, stackTrace) {
        AppLogger.error(
          'Persisted snooze restore failed for note=${note.id}',
          error,
          stackTrace,
        );
        await _noteDbHelper.updateAlarmStateIfCurrent(
          note.copyWith(
            alarmSyncState: AlarmSyncState.error,
            alarmSyncUpdatedAt: DateTime.now(),
            alarmSyncError: error.toString(),
          ),
        );
      }
    }
  }

  Future<void> _recoverRingingAlarm() async {
    try {
      if (!await Alarm.isRinging() || !mounted) return;
      await AlarmStorage.reload();
      final alarms = await NoteAlarmService.getAlarmsCached(forceRefresh: true);
      var recoveredAny = false;
      for (final alarm in alarms) {
        if (alarm.notificationSettings.androidNotificationOnly) continue;
        if (await Alarm.isRinging(alarm.id) && mounted) {
          recoveredAny = true;
          if (!Alarm.ringing.value.containsId(alarm.id)) {
            Alarm.alarmRang(alarm);
          } else if (!_presentedIncomingAlarmIds.contains(alarm.id) &&
              !_presentedActiveAlarmIds.contains(alarm.id)) {
            final note = await _resolveNoteForAlarmSettings(alarm);
            if (note != null && mounted) {
              unawaited(_showIncomingCallScreen(note, alarm));
            }
          }
        }
      }
      if (!recoveredAny && mounted) {
        final now = DateTime.now();
        final enabledNotes = await _noteDbHelper.getEnabled();
        for (final note in enabledNotes) {
          if (note.deliveryMode != NoteDeliveryMode.call) continue;
          if (note.snoozeAlarmId != null &&
              await Alarm.isRinging(note.snoozeAlarmId!)) {
            Alarm.alarmRang(
              NoteAlarmService.buildSnoozeSettings(
                note,
                note.snoozeUntil ?? now,
                alarmId: note.snoozeAlarmId!,
              ),
            );
            return;
          }
          final candidateIds = <int>{
            note.alarmId,
            NoteAlarmService.dailyOccurrenceAlarmId(
              note,
              now.subtract(const Duration(days: 1)),
            ),
            NoteAlarmService.dailyOccurrenceAlarmId(note, now),
            NoteAlarmService.dailyOccurrenceAlarmId(
              note,
              now.add(const Duration(days: 1)),
            ),
          };
          for (final candidateId in candidateIds) {
            if (await Alarm.isRinging(candidateId) && mounted) {
              Alarm.alarmRang(
                NoteAlarmService.buildAlarmSettings(
                  note,
                  now,
                  alarmId: candidateId,
                ),
              );
              return;
            }
          }
        }
      }
    } catch (error) {
      AppLogger.error('Ringing alarm recovery failed', error);
    }
  }

  Future<void> _ensureCachePopulated() async {
    if (_noteCache.isEmpty) {
      try {
        final enabledNotes = await _noteDbHelper.getEnabled();
        for (final note in enabledNotes) {
          _noteCache[note.alarmId] = note;
        }
      } catch (e) {
        AppLogger.error("Failed to populate note cache", e);
      }
    }
  }

  Future<void> _checkSecurity() async {
    try {
      final result = await SecurityGuard.checkDeviceSecurity();
      if (result.hasThreat) {
        AppLogger.log('⚠️ Security Warning: ${result.threats.join(', ')}');
      }
    } catch (e) {
      AppLogger.error("Security check failed", e);
    }
  }

  @override
  void didHaveMemoryPressure() {
    super.didHaveMemoryPressure();
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final nextInBackground = state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached;
    if (_isAppInBackground.value != nextInBackground) {
      _isAppInBackground.value = nextInBackground;
    }
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      final navContext = _navigatorKey.currentContext;
      if (state == AppLifecycleState.paused &&
          navContext != null &&
          navContext.mounted) {
        unawaited(
          navContext.read<NoteCubit>().updateHomeWidget(navContext, true),
        );
      }
      PaintingBinding.instance.imageCache.clear();
    }
    if (state == AppLifecycleState.resumed) {
      _drainPendingWidgetNavigation();
      unawaited(_takeQuickNote());
      if (_alarmServicesReady && _alarmSubscription == null) {
        _setupAlarmListener();
      }
      if (_alarmServicesReady) unawaited(_recoverRingingAlarm());
      final navContext = _navigatorKey.currentContext;
      if (navContext != null && navContext.mounted) {
        unawaited(
          navContext.read<NoteCubit>().updateHomeWidget(navContext, true),
        );
      }
      // NOT: Widget tıklama olayları artık MethodChannel üzerinden
      // _widgetChannel.setMethodCallHandler içinde yakalanıyor.
      // onNewIntent → MainActivity → invokeMethod("onWidgetClicked") → Flutter
    }
  }

  void _setupAlarmListener() {
    unawaited(_alarmSubscription?.cancel());
    _alarmSubscription = Alarm.ringing.listen((alarmSet) async {
      final ringingAlarms = alarmSet.alarms.where(
        (alarm) => !alarm.notificationSettings.androidNotificationOnly,
      );
      final currentRingingIds = ringingAlarms.map((alarm) => alarm.id).toSet();
      _activeRingingAlarms
        ..removeWhere((id, _) => !currentRingingIds.contains(id))
        ..addEntries(ringingAlarms.map((alarm) => MapEntry(alarm.id, alarm)));
      final hadActiveRinging = _previousRingingAlarmIds.isNotEmpty;
      final stoppedRingingIds =
          _previousRingingAlarmIds.difference(currentRingingIds);
      _previousRingingAlarmIds = currentRingingIds;

      if (stoppedRingingIds.isNotEmpty) {
        final externallyStoppedIds = stoppedRingingIds
            .where((id) => !NoteAlarmService.consumeInternallyHandledStop(id))
            .toSet();
        if (externallyStoppedIds.isNotEmpty) {
          await _rescheduleStoppedRepeatingAlarms(externallyStoppedIds);
        }
      }

      if (ringingAlarms.isEmpty) {
        if (hadActiveRinging &&
            stoppedRingingIds.isNotEmpty &&
            !await Alarm.isRinging() &&
            mounted &&
            _activeRingingAlarms.isEmpty) {
          _popIncomingCallIfOpen();
        }
        return;
      }
      final alarmSettings =
          await _selectRingingAlarmAndStopDuplicates(ringingAlarms);
      if (alarmSettings == null) {
        return;
      }
      final incomingSpan = PerformanceTrace.start(
        NoteAlarmService.isSnoozeAlarm(alarmSettings)
            ? 'snooze_alarm_event_to_incoming_frame'
            : 'alarm_event_to_incoming_frame',
        arguments: {'alarm_id': alarmSettings.id},
      );
      NoteModel? note = await _resolveNoteForAlarmSettings(alarmSettings);
      if (note != null) {
        note = _clearTriggeredSnooze(note, alarmSettings);
        _noteCache[note.alarmId] = note;
        _noteCache[alarmSettings.id] = note;
        // The foreground alarm service now renders the only visible call
        // notification. Clear only notifications from the former second-card
        // renderer; never replace the foreground notification here.
        unawaited(
            CallNotificationService.cleanupLegacyForAlarm(alarmSettings.id));
        await _showIncomingCallScreen(
          note,
          alarmSettings,
          incomingSpan: incomingSpan,
        );
      } else {
        incomingSpan.end(arguments: {'result': 'note_not_found'});
      }
    });
  }

  Future<AlarmSettings?> _selectRingingAlarmAndStopDuplicates(
    Iterable<AlarmSettings> ringingAlarms,
  ) async {
    if (ringingAlarms.isEmpty) return null;
    if (ringingAlarms.length == 1) return ringingAlarms.first;

    var selected = ringingAlarms.first;
    final grouped = <String, List<(NoteModel, AlarmSettings)>>{};
    for (final settings in ringingAlarms) {
      final note = await _resolveNoteForAlarmSettings(settings);
      if (note == null) continue;
      grouped.putIfAbsent(note.id, () => []).add((note, settings));
    }

    for (final entries in grouped.values.where((group) => group.length > 1)) {
      final keeper = entries.firstWhere(
        (entry) => entry.$1.snoozeAlarmId == entry.$2.id,
        orElse: () => entries.first,
      );
      if (entries.any((entry) => entry.$2.id == selected.id) &&
          selected.id != keeper.$2.id) {
        selected = keeper.$2;
      }
      for (final entry in entries) {
        if (entry.$2.id == keeper.$2.id) continue;
        AppLogger.log(
          'Removing duplicate ringing alarm for note=${entry.$1.id}, '
          'alarm=${entry.$2.id}, kept=${keeper.$2.id}',
        );
        await NoteAlarmService.stopAlarmAndHandleRepeat(
          entry.$1,
          alarmId: entry.$2.id,
          rescheduleAfterStop: false,
        );
        unawaited(CallNotificationService.cleanupLegacyForAlarm(entry.$2.id));
      }
    }
    return selected;
  }

  NoteModel _clearTriggeredSnooze(
    NoteModel note,
    AlarmSettings alarmSettings,
  ) {
    if (!NoteAlarmService.isSnoozeAlarm(alarmSettings) ||
        note.snoozeAlarmId != alarmSettings.id) {
      return note;
    }
    return _clearPersistedSnooze(note);
  }

  NoteModel _clearPersistedSnooze(NoteModel note) {
    final cleared = note.copyWith(
      clearSnoozeDuration: true,
      clearSnoozeUntil: true,
      clearSnoozeAlarmId: true,
    );
    unawaited(
      _noteDbHelper
          .clearSnoozeState(cleared.id)
          .then<void>((_) => _refreshNotes())
          .catchError((Object error, StackTrace stackTrace) {
        AppLogger.error(
          'Triggered snooze state could not be cleared for note=${note.id}',
          error,
          stackTrace,
        );
      }),
    );
    return cleared;
  }

  Future<void> _handleCallNotificationAction(
    CallNotificationAction action,
  ) async {
    final actionSpan = PerformanceTrace.start(
      'call_action_to_screen',
      arguments: {'action': action.action, 'alarm_id': action.alarmId},
    );
    final alarmSettings = await _validateCallNotificationAction(action);
    if (alarmSettings == null) {
      AppLogger.log('Call notification action rejected: validation failed');
      actionSpan.end(arguments: {'result': 'rejected'});
      return;
    }
    var note = await _resolveNoteForAlarmSettings(alarmSettings);
    if (note == null) {
      AppLogger.log('Call notification action ignored: note not found');
      actionSpan.end(arguments: {'result': 'note_not_found'});
      return;
    }

    if (NoteAlarmService.isSnoozeAlarm(alarmSettings) &&
        note.snoozeAlarmId == action.alarmId) {
      note = _clearPersistedSnooze(note);
    }

    _noteCache[note.alarmId] = note;
    _noteCache[action.alarmId] = note;

    unawaited(CallNotificationService.cleanupLegacyForAlarm(action.alarmId));

    if (action.isDecline) {
      await _callOccurrenceRepository.mark(
        note,
        alarmSettings,
        CallOccurrenceDisposition.declined,
      );
      unawaited(_stopNotificationAlarmAndTrack(note, action.alarmId));
      _popIncomingCallIfOpen();
      actionSpan.end(arguments: {'result': 'declined'});
      return;
    }

    if (action.action == CallNotificationService.actionOpen) {
      await _showIncomingCallScreen(
        note,
        alarmSettings,
        incomingSpan: actionSpan,
        fromNotification: true,
      );
      return;
    }

    if (mounted &&
        !_presentedIncomingAlarmIds.contains(action.alarmId) &&
        !_presentedActiveAlarmIds.contains(action.alarmId) &&
        note.hasTextToRead &&
        VoiceCustomizationService().current.autoStartReadingOnAnswer) {
      unawaited(TtsService()
          .prepareCall(
              text: note.textContent,
              localeCode: context.locale.languageCode,
              noteVoice: note.readerVoice)
          .catchError((Object error, StackTrace stack) {
        AppLogger.error('Call TTS preparation failed', error, stack);
      }));
    }
    _showActiveCallScreen(note, alarmSettings, actionSpan: actionSpan);
  }

  /// Notification deep links are externally reachable. Accept them only when
  /// they target a currently due alarm whose stored payload identifies the note.
  Future<AlarmSettings?> _validateCallNotificationAction(
    CallNotificationAction action,
  ) async {
    if (!await Alarm.isRinging(action.alarmId)) {
      return null;
    }

    final candidate = _activeRingingAlarms[action.alarmId] ??
        await NoteAlarmService.getAlarm(action.alarmId);
    if (candidate != null) {
      return !candidate.notificationSettings.androidNotificationOnly &&
              NoteAlarmService.resolveNoteIdFromAlarmSettings(candidate) ==
                  action.noteId
          ? candidate
          : null;
    }

    for (final active in _activeRingingAlarms.values) {
      if (NoteAlarmService.isAuthorizedCallActionTarget(
        active,
        noteId: action.noteId,
      )) {
        return active;
      }
    }

    final note = await _noteDbHelper.getById(action.noteId);
    if (note != null &&
        note.isEnabled &&
        note.deliveryMode == NoteDeliveryMode.call &&
        (NoteAlarmService.ownsAlarmId(note, action.alarmId) ||
            note.snoozeAlarmId == action.alarmId)) {
      final now = DateTime.now();
      return note.snoozeAlarmId == action.alarmId
          ? NoteAlarmService.buildSnoozeSettings(
              note,
              note.snoozeUntil ?? now,
              alarmId: action.alarmId,
            )
          : NoteAlarmService.buildAlarmSettings(
              note,
              now,
              alarmId: action.alarmId,
            );
    }

    return null;
  }

  Future<void> _rescheduleStoppedRepeatingAlarms(Set<int> alarmIds) async {
    for (final alarmId in alarmIds) {
      final note = await _resolveNoteForAlarmId(alarmId);
      if (note == null) {
        continue;
      }

      _noteCache[note.alarmId] = note;
      if (note.isEnabled && note.isRepeating) {
        await _persistDeferredReconciliation(
          note,
          () => _alarmCoordinator
              .rescheduleRepeatingNote(note)
              .then<void>((_) {}),
        );
      } else {
        _refreshNotes();
      }
    }
  }

  Future<void> _stopNotificationAlarmAndTrack(
    NoteModel note,
    int alarmId,
  ) async {
    try {
      final operation =
          await _alarmCoordinator.stopTracked(note, alarmId: alarmId);
      final deferredWork = operation.deferredWork;
      if (deferredWork != null) {
        await _persistDeferredReconciliation(note, deferredWork);
      } else {
        _refreshNotes();
      }
    } catch (error, stackTrace) {
      AppLogger.error(
        'Notification alarm stop/reconcile failed for note=${note.id}',
        error,
        stackTrace,
      );
      await _persistAlarmFailure(note, error);
    }
  }

  Future<void> _persistDeferredReconciliation(
    NoteModel sourceNote,
    Future<void> Function() deferredWork,
  ) async {
    final current = await _noteDbHelper.getById(sourceNote.id);
    if (current == null || !_sameAlarmDefinition(current, sourceNote)) {
      return;
    }

    final pending = current.copyWith(
      alarmSyncState: AlarmSyncState.pending,
      alarmSyncUpdatedAt: DateTime.now(),
      clearAlarmSyncError: true,
    );
    await _noteDbHelper.updateAlarmState(pending);
    _refreshNotes();

    try {
      await deferredWork();
      final latest = await _noteDbHelper.getById(pending.id);
      if (latest == null ||
          latest.alarmSyncState != AlarmSyncState.pending ||
          latest.alarmSyncUpdatedAt != pending.alarmSyncUpdatedAt) {
        return;
      }
      await _noteDbHelper.updateAlarmState(
        pending.copyWith(
          alarmSyncState: AlarmSyncState.ready,
          alarmSyncUpdatedAt: DateTime.now(),
          clearAlarmSyncError: true,
        ),
      );
      _refreshNotes();
    } catch (error, stackTrace) {
      AppLogger.error(
        'Recurring reconciliation failed for note=${pending.id}',
        error,
        stackTrace,
      );
      await _persistAlarmFailure(pending, error);
    }
  }

  Future<void> _persistAlarmFailure(NoteModel sourceNote, Object error) async {
    final current = await _noteDbHelper.getById(sourceNote.id);
    if (current == null ||
        !_sameAlarmDefinition(current, sourceNote) ||
        (sourceNote.alarmSyncState == AlarmSyncState.pending &&
            current.alarmSyncUpdatedAt != sourceNote.alarmSyncUpdatedAt)) {
      return;
    }
    await _noteDbHelper.updateAlarmState(
      current.copyWith(
        alarmSyncState: AlarmSyncState.error,
        alarmSyncUpdatedAt: DateTime.now(),
        alarmSyncError: error.toString(),
      ),
    );
    _refreshNotes();
  }

  bool _sameAlarmDefinition(NoteModel left, NoteModel right) {
    return left.alarmId == right.alarmId &&
        left.isEnabled == right.isEnabled &&
        left.deliveryMode == right.deliveryMode &&
        left.monthlyDay == right.monthlyDay &&
        left.alarmTime == right.alarmTime &&
        left.repeatDays?.join(',') == right.repeatDays?.join(',');
  }

  Future<NoteModel?> _resolveNoteForAlarmSettings(
    AlarmSettings alarmSettings,
  ) async {
    final noteId = NoteAlarmService.resolveNoteIdFromAlarmSettings(
      alarmSettings,
    );
    if (noteId != null) {
      final byId = await _noteDbHelper.getById(noteId);
      if (byId != null) {
        return byId;
      }
    }

    return _resolveNoteForAlarmId(alarmSettings.id);
  }

  Future<NoteModel?> _resolveNoteForAlarmId(int alarmId) async {
    final directCacheHit = _noteCache[alarmId];
    if (directCacheHit != null) {
      return directCacheHit;
    }

    final directDbHit = await _noteDbHelper.getByAlarmId(alarmId);
    if (directDbHit != null) {
      return directDbHit;
    }

    final alarmSettings = await NoteAlarmService.getAlarm(alarmId);
    if (alarmSettings != null) {
      final noteId = NoteAlarmService.resolveNoteIdFromAlarmSettings(
        alarmSettings,
      );
      if (noteId != null) {
        return await _noteDbHelper.getById(noteId);
      }

      final baseAlarmId = NoteAlarmService.resolveBaseAlarmId(alarmSettings);
      if (baseAlarmId != null) {
        return await _noteDbHelper.getByAlarmId(baseAlarmId);
      }
    }

    await _ensureCachePopulated();
    for (final note in _noteCache.values) {
      if (NoteAlarmService.ownsAlarmId(
        note,
        alarmId,
        now: DateTime.now(),
      )) {
        return note;
      }
    }

    return null;
  }

  Future<void> _showIncomingCallScreen(
    NoteModel note,
    AlarmSettings alarmSettings, {
    PerformanceSpan? incomingSpan,
    bool fromNotification = false,
  }) async {
    if (!note.isEnabled ||
        note.deliveryMode != NoteDeliveryMode.call ||
        alarmSettings.notificationSettings.androidNotificationOnly) {
      incomingSpan?.end(arguments: {'result': 'not_call_delivery'});
      return;
    }
    if (!_navigatorReady.isCompleted) {
      await _navigatorReady.future;
      if (!mounted || !await Alarm.isRinging(alarmSettings.id)) {
        incomingSpan
            ?.end(arguments: {'result': 'call_ended_before_navigation'});
        return;
      }
    }
    final alreadyHandled =
        await _callOccurrenceRepository.isHandled(note, alarmSettings);
    if (!fromNotification &&
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      incomingSpan?.end(arguments: {'result': 'waiting_for_resume'});
      return;
    }
    if (_presentedActiveAlarmIds.contains(alarmSettings.id)) {
      incomingSpan?.end(arguments: {'result': 'already_answered'});
      return;
    }
    if (alreadyHandled) {
      incomingSpan?.end(arguments: {'result': 'already_handled'});
      unawaited(
          CallNotificationService.cleanupLegacyForAlarm(alarmSettings.id));
      unawaited(_stopNotificationAlarmAndTrack(note, alarmSettings.id));
      return;
    }
    final navigator = _navigatorKey.currentState;
    if (navigator == null) {
      incomingSpan?.end(arguments: {'result': 'navigator_unavailable'});
      return;
    }
    if (!_presentedIncomingAlarmIds.add(alarmSettings.id)) {
      incomingSpan?.end(arguments: {'result': 'deduplicated'});
      return;
    }

    // Android may already be ringing the next call when the previous stop
    // reaches Flutter. Do not leave the expired answer screen underneath it.
    if (_presentedIncomingAlarmIds.any((id) =>
        id != alarmSettings.id && !_activeRingingAlarms.containsKey(id))) {
      _popIncomingCallIfOpen();
    }

    navigator
        .push(
          PageRouteBuilder<void>(
            transitionDuration: Duration.zero,
            reverseTransitionDuration: Duration.zero,
            settings: RouteSettings(
              name: 'IncomingCallScreen',
              arguments: alarmSettings.id,
            ),
            pageBuilder: (context, animation, secondaryAnimation) =>
                IncomingCallScreen(
              note: note,
              alarmSettings: alarmSettings,
              onAnswer: (span) =>
                  _showActiveCallScreen(note, alarmSettings, actionSpan: span),
            ),
          ),
        )
        .whenComplete(
            () => _presentedIncomingAlarmIds.remove(alarmSettings.id));
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => incomingSpan?.end(arguments: {'result': 'shown'}),
    );
  }

  void _showActiveCallScreen(
    NoteModel note,
    AlarmSettings alarmSettings, {
    PerformanceSpan? actionSpan,
  }) {
    if (!note.isEnabled ||
        note.deliveryMode != NoteDeliveryMode.call ||
        alarmSettings.notificationSettings.androidNotificationOnly) {
      actionSpan?.end(arguments: {'result': 'not_call_delivery'});
      return;
    }
    final navigator = _navigatorKey.currentState;
    if (navigator == null) {
      actionSpan?.end(arguments: {'result': 'navigator_unavailable'});
      return;
    }
    if (!_presentedActiveAlarmIds.add(alarmSettings.id)) {
      actionSpan?.end(arguments: {'result': 'deduplicated'});
      return;
    }

    Route<dynamic>? currentRoute;
    navigator.popUntil((route) {
      currentRoute = route;
      return true;
    });
    final activeRoute = PageRouteBuilder<void>(
      transitionDuration: Duration.zero,
      reverseTransitionDuration: Duration.zero,
      settings: const RouteSettings(name: 'ActiveCallScreen'),
      pageBuilder: (context, animation, secondaryAnimation) =>
          ActiveCallScreen(note: note, alarmSettings: alarmSettings),
    );
    final shown = currentRoute?.settings.name == 'IncomingCallScreen' &&
            currentRoute?.settings.arguments == alarmSettings.id
        ? navigator.pushReplacement<void, void>(activeRoute)
        : navigator.push(activeRoute);
    unawaited(shown.whenComplete(
      () => _presentedActiveAlarmIds.remove(alarmSettings.id),
    ));
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => actionSpan?.end(arguments: {'result': 'shown'}),
    );
  }

  void _popIncomingCallIfOpen() {
    bool isInIncomingCall = false;
    _navigatorKey.currentState?.popUntil((route) {
      if (route.settings.name == 'IncomingCallScreen') {
        isInIncomingCall = true;
      }
      return true;
    });

    final navigator = _navigatorKey.currentState;
    if (isInIncomingCall && navigator != null && navigator.canPop()) {
      navigator.pop();
    }
  }

  @override
  void dispose() {
    if (!_navigatorReady.isCompleted) _navigatorReady.complete();
    WidgetsBinding.instance.removeObserver(this);
    _widgetChannel.setMethodCallHandler(null);
    _alarmSubscription?.cancel();
    _widgetClickSubscription?.cancel();
    _isAppInBackground.dispose();
    _privacyCallObserver.dispose();
    _privacyBackObserver.dispose();
    _privacyCallActive.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      providers: [
        BlocProvider<NoteCubit>(
          create: (context) => NoteCubit(dbHelper: _noteDbHelper),
        ),
        BlocProvider<ThemeCubit>(create: (context) => ThemeCubit()),
      ],
      child: BlocBuilder<ThemeCubit, AppThemeType>(
        builder: (context, _) {
          final appTheme = AppThemes.getTheme(AppThemeType.light);
          return NeumorphicTheme(
            theme: NeumorphicThemeData(
              baseColor: appTheme.backgroundColor,
              lightSource: LightSource.topLeft,
              depth: appTheme.depth,
              intensity: appTheme.intensity,
              accentColor: appTheme.accentColor,
              variantColor: appTheme.variantColor,
              shadowLightColor:
                  appTheme.shadowLightColor ?? appTheme.surfaceColor,
              shadowDarkColor:
                  appTheme.shadowDarkColor ?? appTheme.backgroundColor,
              shadowLightColorEmboss:
                  appTheme.shadowLightColor ?? appTheme.surfaceColor,
              shadowDarkColorEmboss:
                  appTheme.shadowDarkColor ?? appTheme.backgroundColor,
              defaultTextColor: appTheme.textColor,
            ),
            child: MaterialApp(
              navigatorKey: _navigatorKey,
              navigatorObservers: [_privacyCallObserver, _privacyBackObserver],
              debugShowCheckedModeBanner: false,
              onGenerateTitle: (context) => context.tr('homeHeader.brandTitle'),
              localizationsDelegates: context.localizationDelegates,
              supportedLocales: context.supportedLocales,
              locale: context.locale,
              theme: ThemeData(
                useMaterial3: true,
                scaffoldBackgroundColor: appTheme.backgroundColor,
                colorScheme: ColorScheme.fromSeed(
                  seedColor: appTheme.accentColor,
                  brightness: appTheme.brightness,
                ).copyWith(
                  surface: appTheme.surfaceColor,
                  onSurface: appTheme.textColor,
                  primary: appTheme.accentColor,
                  secondary: appTheme.variantColor,
                ),
              ),
              builder: (context, child) {
                if (!_navigatorReady.isCompleted) {
                  WidgetsBinding.instance
                      .addPostFrameCallback(_onNavigatorFrame);
                }
                return ValueListenableBuilder<bool>(
                  valueListenable: _isAppInBackground,
                  builder: (context, isInBackground, _) {
                    return Stack(
                      children: [
                        BlocListener<NoteCubit, NoteState>(
                          listenWhen: (_, state) =>
                              state is NoteLoaded && state.notificationFallback,
                          listener: (context, _) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                  content: Text(
                                      'note.alarmNotificationFallback'.tr())),
                            );
                          },
                          child: PrivacyGate(
                              callActive: _privacyCallActive, child: child!),
                        ),
                        if (isInBackground)
                          Container(
                            color: appTheme.backgroundColor,
                            child: Center(
                              child: Icon(
                                Icons.lock_outline,
                                size: 80,
                                color:
                                    appTheme.accentColor.withValues(alpha: 0.5),
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                );
              },
              home: HomeScreen(key: _homeKey),
            ),
          );
        },
      ),
    );
  }
}
