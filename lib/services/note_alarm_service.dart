import 'dart:async';
import 'dart:convert';

import 'package:alarm/alarm.dart';
import 'package:alarm/utils/alarm_exception.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:clock_analog/core/logger.dart';
import 'package:clock_analog/core/performance_trace.dart';
import 'package:clock_analog/model/note_model.dart';
import 'package:clock_analog/services/alarm_gateway.dart';
import 'package:clock_analog/services/voice_customization_service.dart';
import 'package:clock_analog/utils/localization_utils.dart';
import 'package:clock_analog/utils/repeat_utils.dart';

class NoteAlarmService {
  static const String _defaultRingtonePath = 'assets/audio/tune.mp3';
  static const Duration _startupRecentPastWindow = Duration(minutes: 15);
  static const Duration _alarmsCacheTtl = Duration(seconds: 30);
  static const int _dailyCoverageDays = 30;
  static const int _monthlyCoverageMonths = 12;
  static const int _dailyGraceDays = 2;
  static const int _alarmSetBatchSize = 2;
  static Future<void> _bulkAlarmTail = Future<void>.value();

  static const String _payloadNoteIdKey = 'noteId';
  static const String _payloadBaseAlarmIdKey = 'baseAlarmId';
  static const String _payloadAlarmIdKey = 'alarmId';
  static const String _payloadRepeatTypeKey = 'repeatType';
  static const String _payloadScheduledAtKey = 'scheduledAt';
  static const String _snoozeRepeatType = 'snooze';

  static List<AlarmSettings>? _cachedAlarms;
  static DateTime? _alarmsCacheTime;
  static final Map<String, Future<void>> _noteOperationGates = {};
  static final Map<int, DateTime> _internallyStoppedAlarmIds = {};
  static AlarmGateway _gateway = const PluginAlarmGateway();

  static void installGatewayForTesting(AlarmGateway gateway) {
    _gateway = gateway;
    invalidateAlarmsCache();
  }

  static void resetGateway() {
    _gateway = const PluginAlarmGateway();
    invalidateAlarmsCache();
  }

  /// Serializes scheduler mutations for a single note.
  ///
  /// Ringing events, notification actions, startup reconciliation and the
  /// background worker can otherwise try to mutate the same recurring alarm
  /// window concurrently.
  static Future<T> _serializeForNote<T>(
    NoteModel note,
    Future<T> Function() operation,
  ) async {
    final previous = _noteOperationGates[note.id] ?? Future<void>.value();
    final completer = Completer<void>();
    final gate = completer.future;
    _noteOperationGates[note.id] = gate;

    await previous;
    try {
      return await operation();
    } finally {
      completer.complete();
      if (identical(_noteOperationGates[note.id], gate)) {
        _noteOperationGates.remove(note.id);
      }
    }
  }

  /// Retry a transient platform write once, in the same note queue and with
  /// the same Android request ID. A second failure must reach the sync state.
  static Future<void> _registerAlarm(AlarmSettings settings) async {
    try {
      await _gateway.setAlarm(settings);
    } catch (error) {
      if (error is! AlarmException && error is! PlatformException) rethrow;
      if (settings.dateTime.difference(DateTime.now()) <
          const Duration(seconds: 1)) {
        rethrow;
      }
      invalidateAlarmsCache();
      await Future<void>.delayed(const Duration(milliseconds: 250));
      await _gateway.setAlarm(settings);
    }
  }

  static void invalidateAlarmsCache() {
    _cachedAlarms = null;
    _alarmsCacheTime = null;
  }

  /// Returns true when a stop event was initiated through this service and its
  /// repeat reconciliation is already queued here, rather than by an external
  /// alarm control action.
  static bool consumeInternallyHandledStop(int alarmId) {
    final markedAt = _internallyStoppedAlarmIds.remove(alarmId);
    if (markedAt == null) return false;
    return DateTime.now().difference(markedAt) < const Duration(seconds: 10);
  }

  static Future<List<AlarmSettings>> getAlarmsCached({
    bool forceRefresh = false,
  }) async {
    final now = DateTime.now();
    if (!forceRefresh &&
        _cachedAlarms != null &&
        _alarmsCacheTime != null &&
        now.difference(_alarmsCacheTime!) < _alarmsCacheTtl) {
      return _cachedAlarms!;
    }

    _cachedAlarms = await _gateway.getAlarms();
    _alarmsCacheTime = now;
    return _cachedAlarms!;
  }

  static Future<AlarmSettings?> getAlarm(int alarmId) {
    return _gateway.getAlarm(alarmId);
  }

  /// Determines whether [alarm] is actively ringing or became due within the
  /// last 2 minutes (without falsely matching future alarms scheduled within
  /// the next 2 minutes).
  static bool isAlarmCurrentlyRingingOrDue(
    AlarmSettings alarm,
    DateTime now, {
    Iterable<int>? activeRingingIds,
  }) {
    if (alarm.notificationSettings.androidNotificationOnly) return false;
    if (activeRingingIds != null && activeRingingIds.contains(alarm.id)) {
      return true;
    }
    final elapsed = now.difference(alarm.dateTime);
    return !elapsed.isNegative && elapsed < const Duration(minutes: 2);
  }

  // Share one bulk-work limit across notes. Individual urgent alarms bypass it.
  static Future<void> _runAlarmBatches<T>(
    List<T> items,
    Future<void> Function(T) apply,
  ) async {
    for (var i = 0; i < items.length; i += _alarmSetBatchSize) {
      final batch =
          items.getRange(i, (i + _alarmSetBatchSize).clamp(0, items.length));
      final work = _bulkAlarmTail.then((_) async {
        await Future<void>.delayed(Duration.zero);
        try {
          await Future.wait(batch.map(apply));
        } finally {
          invalidateAlarmsCache();
        }
      });
      _bulkAlarmTail =
          work.then<void>((_) {}, onError: (Object _, StackTrace __) {});
      await work;
    }
  }

  static Future<void> _stopAlarmsInBatches(Iterable<int> ids) =>
      _runAlarmBatches(ids.toList(growable: false), _gateway.stopAlarm);

  static String resolveRingtonePath(NoteModel note) {
    final ringtonePath = note.ringtonePath;
    if (ringtonePath == null || ringtonePath.isEmpty) {
      final saved = VoiceCustomizationService().current.defaultRingtonePath;
      return saved == null || saved.isEmpty ? _defaultRingtonePath : saved;
    }
    return ringtonePath;
  }

  static bool isDailyRepeating(NoteModel note) =>
      RepeatUtils.isDaily(note.repeatDays);

  static bool isMonthlyRepeating(NoteModel note) => note.isMonthly;

  static bool isRollingRepeating(NoteModel note) =>
      note.isDaily || note.isMonthly;

  static bool isWeeklyRepeating(NoteModel note) =>
      RepeatUtils.isWeekly(note.repeatDays);

  static DateTime? resolveScheduledTime(
    NoteModel note, {
    DateTime? now,
    bool repeatingOnly = false,
    DateTimeBuilder? calendarDate,
  }) {
    final current = now ?? DateTime.now();

    if (!note.isEnabled) {
      return null;
    }
    if (repeatingOnly && !note.isRepeating) {
      return null;
    }
    if (isDailyRepeating(note)) {
      return RepeatUtils.nextDailyOccurrence(note.alarmTime,
          now: current, calendarDate: calendarDate);
    }

    return RepeatUtils.nextOccurrence(
      note.alarmTime,
      note.repeatDays,
      now: current,
      monthlyDay: note.monthlyDay,
      calendarDate: calendarDate,
    );
  }

  static bool shouldSkipStartupSchedule(
    DateTime scheduledTime, {
    DateTime? now,
  }) {
    final current = now ?? DateTime.now();
    if (scheduledTime.isAfter(current)) {
      return false;
    }

    return scheduledTime.isAfter(current.subtract(_startupRecentPastWindow));
  }

  static String _notificationBody(NoteModel note) {
    final text = note.textContent?.trim();
    return text == null || text.isEmpty
        ? trOrFallback('note.mediaNotePreview', 'Sesli/Medya notu')
        : text;
  }

  static AlarmSettings buildAlarmSettings(
    NoteModel note,
    DateTime scheduledTime, {
    int? alarmId,
  }) {
    final resolvedAlarmId = alarmId ?? note.alarmId;
    return AlarmSettings(
      id: resolvedAlarmId,
      dateTime: scheduledTime,
      warningNotificationOnKill: false,
      assetAudioPath: resolveRingtonePath(note),
      notificationSettings: NotificationSettings(
        title: note.deliveryMode == NoteDeliveryMode.notification
            ? note.title
            : note.contactName,
        body: note.deliveryMode == NoteDeliveryMode.notification
            ? _notificationBody(note)
            : note.title,
        stopButton: trOrFallback('call.decline', 'Reddet'),
        icon: 'ic_notification_call',
        androidLargeIconPath: note.callerNotificationImagePath,
        androidNoteId: note.id,
        androidUseCallStyle: note.deliveryMode == NoteDeliveryMode.call,
        androidNotificationOnly:
            note.deliveryMode == NoteDeliveryMode.notification,
      ),
      volumeSettings: VolumeSettings.fade(
        volume: null,
        fadeDuration: const Duration(seconds: 3),
        volumeEnforced: false,
      ),
      androidFullScreenIntent: note.deliveryMode == NoteDeliveryMode.call,
      payload: buildAlarmPayload(
        note,
        scheduledTime,
        alarmId: resolvedAlarmId,
      ),
    );
  }

  static String buildAlarmPayload(
    NoteModel note,
    DateTime scheduledTime, {
    int? alarmId,
    String? repeatType,
  }) {
    return jsonEncode({
      _payloadNoteIdKey: note.id,
      _payloadBaseAlarmIdKey: note.alarmId,
      _payloadAlarmIdKey: alarmId ?? note.alarmId,
      _payloadRepeatTypeKey:
          repeatType ?? RepeatUtils.repeatType(note.repeatDays),
      _payloadScheduledAtKey: scheduledTime.toIso8601String(),
    });
  }

  static Map<String, dynamic>? decodeAlarmPayload(String? payload) {
    if (payload == null || payload.isEmpty) {
      return null;
    }

    try {
      final decoded = jsonDecode(payload);
      if (decoded is Map<String, dynamic>) {
        return decoded;
      }
      if (decoded is Map) {
        return decoded.map(
          (key, value) => MapEntry(key.toString(), value),
        );
      }
    } catch (_) {}

    return null;
  }

  static String? extractNoteIdFromPayload(String? payload) {
    final decoded = decodeAlarmPayload(payload);
    final noteId = decoded?[_payloadNoteIdKey];
    return noteId is String && noteId.isNotEmpty ? noteId : null;
  }

  static String? resolveNoteIdFromAlarmSettings(AlarmSettings alarmSettings) {
    return extractNoteIdFromPayload(alarmSettings.payload);
  }

  static int? resolveBaseAlarmId(AlarmSettings alarmSettings) {
    final decoded = decodeAlarmPayload(alarmSettings.payload);
    final baseAlarmId = decoded?[_payloadBaseAlarmIdKey];
    return baseAlarmId is int ? baseAlarmId : null;
  }

  static bool isSnoozeAlarm(AlarmSettings alarmSettings) {
    return decodeAlarmPayload(alarmSettings.payload)?[_payloadRepeatTypeKey] ==
        _snoozeRepeatType;
  }

  /// Authorizes an externally reachable call-action URI against the alarm
  /// record created by this application. Future scheduled alarms cannot be
  /// answered or opened through a forged deep link.
  static bool isAuthorizedCallActionTarget(
    AlarmSettings alarmSettings, {
    required String noteId,
    DateTime? now,
  }) {
    if (alarmSettings.notificationSettings.androidNotificationOnly) {
      return false;
    }
    if (resolveNoteIdFromAlarmSettings(alarmSettings) != noteId) {
      return false;
    }
    final current = now ?? DateTime.now();
    return !alarmSettings.dateTime.isAfter(
          current.add(const Duration(seconds: 5)),
        ) &&
        current.difference(alarmSettings.dateTime) <= const Duration(hours: 24);
  }

  // Historical API name retained for callers. Monthly notes use a 12-month
  // rolling window; daily notes retain their 30-day coverage.
  static List<DateTime> dailyOccurrences(
    NoteModel note, {
    DateTime? now,
    int coverageDays = _dailyCoverageDays,
    DateTimeBuilder? calendarDate,
  }) {
    if (!note.isEnabled || coverageDays <= 0) return const <DateTime>[];
    if (note.isMonthly) {
      return RepeatUtils.monthlyOccurrences(note.alarmTime,
          now: now,
          monthlyDay: note.monthlyDay,
          months: _monthlyCoverageMonths,
          calendarDate: calendarDate);
    }
    final firstOccurrence = resolveScheduledTime(
      note,
      now: now,
      repeatingOnly: true,
      calendarDate: calendarDate,
    );

    if (firstOccurrence == null) {
      return const <DateTime>[];
    }

    return List<DateTime>.generate(coverageDays, (index) {
      // Calendar arithmetic preserves the intended wall-clock alarm hour over
      // daylight-saving transitions; Duration(days: index) may not.
      return (calendarDate ?? DateTime.new)(
        firstOccurrence.year,
        firstOccurrence.month,
        firstOccurrence.day + index,
        note.alarmTime.hour,
        note.alarmTime.minute,
        note.alarmTime.second,
      ).add(Duration(
          milliseconds: note.alarmTime.millisecond,
          microseconds: note.alarmTime.microsecond));
    });
  }

  static int dailyOccurrenceAlarmId(NoteModel note, DateTime scheduledTime) {
    final dateKey =
        '${scheduledTime.year.toString().padLeft(4, '0')}-${scheduledTime.month.toString().padLeft(2, '0')}-${scheduledTime.day.toString().padLeft(2, '0')}';
    final seed = '${note.id}|${note.alarmId}|$dateKey|daily';
    var hash = 0x811C9DC5;

    for (final codeUnit in seed.codeUnits) {
      hash ^= codeUnit;
      hash = (hash * 0x01000193) & 0x7fffffff;
    }

    if (hash == 0 || hash == 1) {
      hash += 2;
    }

    return -hash;
  }

  static int snoozeAlarmId(NoteModel note, DateTime scheduledTime) {
    final seed = '${note.id}|${note.alarmId}|'
        '${scheduledTime.microsecondsSinceEpoch}|snooze';
    var hash = 0x811C9DC5;
    for (final codeUnit in seed.codeUnits) {
      hash ^= codeUnit;
      hash = (hash * 0x01000193) & 0x7fffffff;
    }
    if (hash == 0 || hash == 1) {
      hash += 2;
    }
    return -hash;
  }

  static AlarmSettings buildSnoozeSettings(
    NoteModel note,
    DateTime scheduledTime, {
    int? alarmId,
  }) {
    if (note.snoozeAsNotification) {
      note = note.copyWith(deliveryMode: NoteDeliveryMode.notification);
    }
    final resolvedAlarmId = alarmId ?? snoozeAlarmId(note, scheduledTime);
    final snoozedSuffix = trOrFallback('call.snoozedSuffix', '(Ertelendi)');
    return AlarmSettings(
      id: resolvedAlarmId,
      dateTime: scheduledTime,
      warningNotificationOnKill: false,
      assetAudioPath: resolveRingtonePath(note),
      notificationSettings: NotificationSettings(
        title: note.deliveryMode == NoteDeliveryMode.notification
            ? '${note.title} $snoozedSuffix'
            : '${note.contactName} $snoozedSuffix',
        body: note.deliveryMode == NoteDeliveryMode.notification
            ? _notificationBody(note)
            : note.title,
        stopButton: trOrFallback('call.decline', 'Reddet'),
        icon: 'ic_notification_call',
        androidLargeIconPath: note.callerNotificationImagePath,
        androidNoteId: note.id,
        androidUseCallStyle: note.deliveryMode == NoteDeliveryMode.call,
        androidNotificationOnly:
            note.deliveryMode == NoteDeliveryMode.notification,
      ),
      volumeSettings: VolumeSettings.fade(
        volume: null,
        fadeDuration: const Duration(seconds: 3),
        volumeEnforced: false,
      ),
      androidFullScreenIntent: note.deliveryMode == NoteDeliveryMode.call,
      payload: buildAlarmPayload(
        note,
        scheduledTime,
        alarmId: resolvedAlarmId,
        repeatType: _snoozeRepeatType,
      ),
    );
  }

  static Set<int> dailyOccurrenceAlarmIds(
    NoteModel note, {
    DateTime? now,
    int coverageDays = _dailyCoverageDays,
    int graceDays = _dailyGraceDays,
  }) {
    if (!isRollingRepeating(note)) {
      return {note.alarmId};
    }

    final reference = now ?? DateTime.now();
    final seedWindow = note.isMonthly
        ? RepeatUtils.monthlyOccurrences(note.alarmTime,
            now: reference.subtract(Duration(days: graceDays)),
            monthlyDay: note.monthlyDay,
            months: _monthlyCoverageMonths + graceDays)
        : dailyOccurrences(
            note,
            now: reference.subtract(Duration(days: graceDays)),
            coverageDays: coverageDays + graceDays,
          );

    return {
      note.alarmId,
      for (final occurrence in seedWindow)
        dailyOccurrenceAlarmId(note, occurrence),
    };
  }

  static bool ownsAlarmId(
    NoteModel note,
    int alarmId, {
    DateTime? now,
    int coverageDays = _dailyCoverageDays,
  }) {
    if (alarmId == note.alarmId) {
      return true;
    }
    if (!isRollingRepeating(note)) {
      return false;
    }

    return dailyOccurrenceAlarmIds(
      note,
      now: now,
      coverageDays: coverageDays,
    ).contains(alarmId);
  }

  static bool _alarmBelongsToNote(AlarmSettings alarm, NoteModel note) {
    if (alarm.id == note.alarmId) {
      return true;
    }

    final payloadNoteId = resolveNoteIdFromAlarmSettings(alarm);
    if (payloadNoteId != null) {
      return payloadNoteId == note.id;
    }

    return ownsAlarmId(note, alarm.id);
  }

  static bool isAlarmScheduledForNoteAt(
    AlarmSettings alarm,
    NoteModel note,
    DateTime scheduledTime,
  ) {
    if (!_alarmBelongsToNote(alarm, note) || isSnoozeAlarm(alarm)) {
      return false;
    }

    return _sameDelivery(note, alarm) &&
        alarm.dateTime.millisecondsSinceEpoch ==
            scheduledTime.millisecondsSinceEpoch;
  }

  static bool _sameDelivery(NoteModel note, AlarmSettings alarm) =>
      alarm.notificationSettings.androidNotificationOnly ==
      (note.deliveryMode == NoteDeliveryMode.notification);

  static bool hasFutureAlarmForNote(
    NoteModel note,
    List<AlarmSettings> alarms, {
    DateTime? now,
  }) {
    final current = now ?? DateTime.now();
    return alarms.any((alarm) {
      if (!_alarmBelongsToNote(alarm, note) || isSnoozeAlarm(alarm)) {
        return false;
      }
      return _sameDelivery(note, alarm) && alarm.dateTime.isAfter(current);
    });
  }

  static List<AlarmSettings> missingDailyAlarmSettings(
    NoteModel note,
    List<AlarmSettings> alarms, {
    DateTime? now,
    int coverageDays = _dailyCoverageDays,
  }) {
    final scheduleWindow = dailyOccurrences(
      note,
      now: now,
      coverageDays: coverageDays,
    );
    return _missingInWindow(note, alarms, scheduleWindow);
  }

  static List<AlarmSettings> _missingInWindow(
    NoteModel note,
    List<AlarmSettings> alarms,
    List<DateTime> scheduleWindow,
  ) {
    if (scheduleWindow.isEmpty) {
      return const <AlarmSettings>[];
    }

    final scheduledKeys = <int>{};
    for (final alarm in alarms) {
      if (_alarmBelongsToNote(alarm, note) &&
          !isSnoozeAlarm(alarm) &&
          _sameDelivery(note, alarm)) {
        scheduledKeys.add(alarm.dateTime.millisecondsSinceEpoch);
      }
    }

    final pendingSettings = <AlarmSettings>[];
    for (final scheduledTime in scheduleWindow) {
      if (scheduledKeys.contains(scheduledTime.millisecondsSinceEpoch)) {
        continue;
      }

      pendingSettings.add(
        buildAlarmSettings(
          note,
          scheduledTime,
          alarmId: dailyOccurrenceAlarmId(note, scheduledTime),
        ),
      );
    }

    return pendingSettings;
  }

  static Future<void> cancelScheduledAlarms(NoteModel note) {
    return _serializeForNote(
        note, () => _cancelScheduledAlarmsUnserialized(note));
  }

  static Future<void> _cancelScheduledAlarmsUnserialized(NoteModel note) async {
    final alarms = await getAlarmsCached();
    final matchingIds = alarms
        .where((alarm) => _alarmBelongsToNote(alarm, note))
        .map((alarm) => alarm.id);

    await _stopAlarmsInBatches(matchingIds);
  }

  // Repair is also used after a process interruption during an edit. Keep the
  // valid slots, but retire old dates, delivery modes and abandoned snoozes.
  static Future<void> _retireObsoleteAlarms(
    NoteModel note,
    DateTime now,
    List<DateTime> occurrences,
  ) async {
    final expected = <int, int>{
      for (final time in occurrences)
        (isRollingRepeating(note)
            ? dailyOccurrenceAlarmId(note, time)
            : note.alarmId): time.millisecondsSinceEpoch,
    };
    final saved = await getAlarmsCached(forceRefresh: true);
    final ringing = Alarm.ringing.value.alarms.map((alarm) => alarm.id).toSet();
    final obsolete = <int>[];
    for (final alarm in saved) {
      if (!_alarmBelongsToNote(alarm, note) ||
          isAlarmCurrentlyRingingOrDue(alarm, now, activeRingingIds: ringing)) {
        continue;
      }
      if (isSnoozeAlarm(alarm)) {
        if (alarm.id == note.snoozeAlarmId &&
            note.snoozeUntil?.millisecondsSinceEpoch ==
                alarm.dateTime.millisecondsSinceEpoch &&
            alarm.dateTime.isAfter(now)) {
          continue;
        }
      } else if (expected[alarm.id] == alarm.dateTime.millisecondsSinceEpoch &&
          _sameDelivery(note, alarm)) {
        continue;
      }
      obsolete.add(alarm.id);
    }
    await _stopAlarmsInBatches(obsolete);
  }

  static Future<void> _pruneStaleDailyAlarms(
    NoteModel note, {
    required DateTime now,
    required List<AlarmSettings> alarms,
    required List<DateTime> window,
    required int coverageDays,
  }) async {
    final windowStart = window.first.subtract(Duration(days: _dailyGraceDays));
    final windowEnd = window.last;
    final validOccurrenceIds = dailyOccurrenceAlarmIds(
      note,
      now: now,
      coverageDays: coverageDays,
    );
    final validScheduledKeys =
        window.map((time) => time.toIso8601String()).toSet();

    final staleIds = <int>[];

    for (final alarm in alarms) {
      if (!_alarmBelongsToNote(alarm, note)) {
        continue;
      }
      if (isSnoozeAlarm(alarm) ||
          isAlarmCurrentlyRingingOrDue(alarm, now,
              activeRingingIds: Alarm.ringing.value.alarms.map((a) => a.id))) {
        continue;
      }

      if (validOccurrenceIds.contains(alarm.id) &&
          validScheduledKeys.contains(alarm.dateTime.toIso8601String())) {
        continue;
      }

      if (alarm.dateTime.isBefore(windowStart) ||
          alarm.dateTime.isAfter(windowEnd)) {
        staleIds.add(alarm.id);
        continue;
      }

      if (!validOccurrenceIds.contains(alarm.id)) {
        staleIds.add(alarm.id);
      }
    }

    await _stopAlarmsInBatches(staleIds);
  }

  static Future<List<DateTime>> ensureDailyAlarmCoverage(
    NoteModel note, {
    DateTime? now,
    bool replaceExisting = false,
    int coverageDays = _dailyCoverageDays,
    List<AlarmSettings>? alarms,
  }) {
    return _serializeForNote(
      note,
      () => _ensureDailyAlarmCoverageUnserialized(
        note,
        now: now,
        replaceExisting: replaceExisting,
        coverageDays: coverageDays,
        alarms: alarms,
      ),
    );
  }

  static Future<List<DateTime>> _ensureDailyAlarmCoverageUnserialized(
    NoteModel note, {
    DateTime? now,
    bool replaceExisting = false,
    int coverageDays = _dailyCoverageDays,
    List<AlarmSettings>? alarms,
  }) async {
    final span = PerformanceTrace.start(
      'daily_coverage_reconcile',
      arguments: {'note_id': note.id, 'coverage_days': coverageDays},
    );
    final current = now ?? DateTime.now();
    try {
      final scheduleWindow = dailyOccurrences(
        note,
        now: current,
        coverageDays: coverageDays,
      );

      if (scheduleWindow.isEmpty) {
        return const <DateTime>[];
      }

      if (replaceExisting) {
        await _cancelScheduledAlarmsUnserialized(note);
      }

      final allAlarms =
          alarms ?? await getAlarmsCached(forceRefresh: replaceExisting);
      final pendingSettings = _missingInWindow(note, allAlarms, scheduleWindow);

      await _runAlarmBatches(pendingSettings, _registerAlarm);

      if (!replaceExisting && allAlarms.isNotEmpty) {
        await _pruneStaleDailyAlarms(
          note,
          now: current,
          alarms: allAlarms,
          window: scheduleWindow,
          coverageDays: coverageDays,
        );
      }

      return scheduleWindow;
    } finally {
      span.end();
    }
  }

  /// Incremental startup sync: fill gaps without stopping all alarms first.
  static Future<Map<String, Object>> syncEnabledNotesOnStartup(
    List<NoteModel> enabledNotes, {
    DateTime? now,
    Set<String>? ringingNoteIds,
  }) async {
    final current = now ?? DateTime.now();
    final skipNoteIds = ringingNoteIds ?? {};
    final allAlarms = await getAlarmsCached(forceRefresh: true);
    final failures = <String, Object>{};
    final byNoteId = <String, List<AlarmSettings>>{};
    final byAlarmId = <int, AlarmSettings>{};
    final legacyById = <int, AlarmSettings>{};
    for (final alarm in allAlarms) {
      byAlarmId[alarm.id] = alarm;
      final owner = resolveNoteIdFromAlarmSettings(alarm);
      if (owner == null) {
        legacyById[alarm.id] = alarm;
      } else {
        (byNoteId[owner] ??= []).add(alarm);
      }
    }

    // Reserve note gates before yielding so a later deletion stays last.
    // Stagger planning across event turns; OS writes may still overlap.
    var planningTurn = Future<void>.value();
    Future<void> reconcile(NoteModel note) async {
      try {
        planningTurn =
            planningTurn.then((_) => Future<void>.delayed(Duration.zero));
        await planningTurn;

        final base = byAlarmId[note.alarmId];
        final owned = <AlarmSettings>{
          ...?byNoteId[note.id],
          if (base != null) base,
          if (legacyById.isNotEmpty && isRollingRepeating(note))
            for (final id in dailyOccurrenceAlarmIds(note))
              if (legacyById[id] case final alarm?) alarm,
        }.toList(growable: false);

        if (isRollingRepeating(note)) {
          await _ensureDailyAlarmCoverageUnserialized(
            note,
            now: current,
            replaceExisting: false,
            alarms: owned,
          );
          return;
        }

        if (owned
            .any((alarm) => isAlarmCurrentlyRingingOrDue(alarm, current))) {
          return;
        }

        final scheduledTime = resolveScheduledTime(note, now: current);
        if (scheduledTime == null) {
          return;
        }
        if (shouldSkipStartupSchedule(scheduledTime, now: current)) {
          return;
        }

        // A snooze or a stale call at another time cannot cover this reminder.
        if (owned.any((alarm) =>
            alarm.id == note.alarmId &&
            isAlarmScheduledForNoteAt(alarm, note, scheduledTime))) {
          return;
        }

        // Normal startup only fills a missing base alarm. An independent snooze
        // can already be armed while its persistence is still in flight.
        await _scheduleNoteUnserialized(note,
            now: current, replaceExisting: false);
      } catch (error, stackTrace) {
        failures[note.id] = error;
        AppLogger.error(
          'Startup alarm sync failed for note=${note.id}',
          error,
          stackTrace,
        );
      }
    }

    await Future.wait([
      for (final note in enabledNotes)
        if (note.isEnabled &&
            !note.isMarkedForDelete &&
            !skipNoteIds.contains(note.id))
          _serializeForNote(note, () => reconcile(note)),
    ]);
    invalidateAlarmsCache();
    return failures;
  }

  /// Schedules a weekly alarm. Always replaces the existing one to ensure
  /// it points to the next correct occurrence.
  static Future<DateTime?> scheduleWeeklyAlarm(
    NoteModel note, {
    DateTime? now,
  }) {
    return _serializeForNote(
      note,
      () => _scheduleWeeklyAlarmUnserialized(note, now: now),
    );
  }

  static Future<DateTime?> _scheduleWeeklyAlarmUnserialized(
    NoteModel note, {
    DateTime? now,
  }) async {
    final current = now ?? DateTime.now();
    final scheduledTime = resolveScheduledTime(note, now: current);
    if (scheduledTime == null) {
      AppLogger.log(
        '⏭️ [NoteAlarmService] No upcoming weekly slot for note=${note.id}',
      );
      return null;
    }

    await _registerAlarm(buildAlarmSettings(note, scheduledTime));
    invalidateAlarmsCache();

    AppLogger.log(
      '✅ [NoteAlarmService] Weekly alarm scheduled: note=${note.id}, id=${note.alarmId}, time=$scheduledTime',
    );
    return scheduledTime;
  }

  static Future<DateTime?> scheduleNote(
    NoteModel note, {
    DateTime? now,
    bool replaceExisting = true,
  }) {
    return _serializeForNote(
      note,
      () => _scheduleNoteUnserialized(
        note,
        now: now,
        replaceExisting: replaceExisting,
      ),
    );
  }

  static Future<DateTime?> _scheduleNoteUnserialized(
    NoteModel note, {
    DateTime? now,
    required bool replaceExisting,
  }) async {
    final current = now ?? DateTime.now();

    final rolling = isRollingRepeating(note);
    final scheduleWindow =
        rolling ? dailyOccurrences(note, now: current) : null;
    final next = rolling ? null : resolveScheduledTime(note, now: current);
    if (replaceExisting) {
      await _retireObsoleteAlarms(
        note,
        current,
        scheduleWindow ?? [if (next != null) next],
      );
    }
    if (scheduleWindow != null) {
      if (scheduleWindow.isEmpty) {
        AppLogger.log(
          '⏭️ [NoteAlarmService] Skipping daily schedule for note=${note.id}',
        );
        return null;
      }

      // Install only the nearest alarm on the response path. Daily callers
      // must invoke and observe ensureDailyAlarmCoverage after this succeeds;
      // AlarmCoordinator.scheduleTrackedNote exposes that work safely.
      final firstOccurrence = scheduleWindow.first;
      await _registerAlarm(
        buildAlarmSettings(
          note,
          firstOccurrence,
          alarmId: dailyOccurrenceAlarmId(note, firstOccurrence),
        ),
      );
      invalidateAlarmsCache();

      AppLogger.log(
        '✅ [NoteAlarmService] Daily primary alarm scheduled: note=${note.id}, next=$firstOccurrence; rolling coverage exposed to caller.',
      );
      return firstOccurrence;
    }

    final scheduledTime = next;
    if (scheduledTime == null) {
      AppLogger.log(
        '⏭️ [NoteAlarmService] Skipping schedule for alarm ID: ${note.alarmId}',
      );
      return null;
    }

    await _registerAlarm(buildAlarmSettings(note, scheduledTime));
    invalidateAlarmsCache();

    AppLogger.log(
      '✅ [NoteAlarmService] Alarm scheduled: note=${note.id}, id=${note.alarmId}, time=$scheduledTime',
    );
    return scheduledTime;
  }

  static Future<DateTime?> rescheduleRepeatingNote(NoteModel note) {
    return _serializeForNote(
      note,
      () => _rescheduleRepeatingNoteUnserialized(note),
    );
  }

  static Future<DateTime?> _rescheduleRepeatingNoteUnserialized(
    NoteModel note,
  ) async {
    final now = DateTime.now();

    if (!note.isEnabled || !note.isRepeating) {
      return null;
    }

    if (isRollingRepeating(note)) {
      final scheduleWindow = await _ensureDailyAlarmCoverageUnserialized(
        note,
        now: now,
        replaceExisting: false,
      );
      AppLogger.log(
        '🔁 [NoteAlarmService] Daily coverage refreshed: note=${note.id}, count=${scheduleWindow.length}',
      );
      return scheduleWindow.isEmpty ? null : scheduleWindow.first;
    }

    if (isWeeklyRepeating(note)) {
      return _scheduleWeeklyAlarmUnserialized(note, now: now);
    }

    return null;
  }

  static Future<AlarmSettings> scheduleSnooze(
    NoteModel note, {
    required AlarmSettings ringingSettings,
    required DateTime snoozeUntil,
    bool reconcileRepeatingNote = true,
  }) {
    return _serializeForNote(note, () async {
      if (!snoozeUntil.isAfter(DateTime.now())) {
        throw ArgumentError.value(
          snoozeUntil,
          'snoozeUntil',
          'Snooze time must be in the future.',
        );
      }
      final sourceAlarmId = ringingSettings.id;
      _internallyStoppedAlarmIds[sourceAlarmId] = DateTime.now();
      try {
        await _gateway.stopAlarm(sourceAlarmId);
      } catch (_) {
        _internallyStoppedAlarmIds.remove(sourceAlarmId);
        rethrow;
      }
      invalidateAlarmsCache();

      final snoozeSettings = buildSnoozeSettings(
        note,
        snoozeUntil,
        alarmId: note.snoozeAlarmId,
      );
      await _registerAlarm(snoozeSettings);
      invalidateAlarmsCache();

      if (reconcileRepeatingNote && note.isRepeating) {
        await _rescheduleRepeatingNoteUnserialized(note);
      }
      return snoozeSettings;
    });
  }

  static Future<void> restoreSnooze(NoteModel note) {
    return _serializeForNote(note, () async {
      final snoozeUntil = note.snoozeUntil;
      final snoozeId = note.snoozeAlarmId;
      if (snoozeUntil == null ||
          snoozeId == null ||
          !snoozeUntil.isAfter(DateTime.now())) {
        return;
      }
      final existing = await _gateway.getAlarm(snoozeId);
      if (existing != null &&
          existing.dateTime == snoozeUntil &&
          existing.notificationSettings.androidNotificationOnly ==
              (note.snoozeAsNotification ||
                  note.deliveryMode == NoteDeliveryMode.notification)) {
        return;
      }
      await _registerAlarm(
        buildSnoozeSettings(note, snoozeUntil, alarmId: snoozeId),
      );
      invalidateAlarmsCache();
    });
  }

  static Future<DateTime?> stopAlarmAndHandleRepeat(
    NoteModel note, {
    int? alarmId,
    int? ringingAlarmId,
    bool rescheduleAfterStop = false,
  }) {
    return _serializeForNote(note, () async {
      final stoppedAlarmId = ringingAlarmId ?? alarmId ?? note.alarmId;
      final span = PerformanceTrace.start(
        'ringtone_stop',
        arguments: {'note_id': note.id},
      );
      try {
        _internallyStoppedAlarmIds[stoppedAlarmId] = DateTime.now();
        await _gateway.stopAlarm(stoppedAlarmId);
        invalidateAlarmsCache();
      } catch (_) {
        _internallyStoppedAlarmIds.remove(stoppedAlarmId);
        rethrow;
      } finally {
        span.end();
      }

      if (!rescheduleAfterStop) {
        return null;
      }

      // Non-blocking UI callers use AlarmCoordinator.stopTracked and observe
      // its deferred work through persisted pending/error state.
      return _rescheduleRepeatingNoteUnserialized(note);
    });
  }
}
