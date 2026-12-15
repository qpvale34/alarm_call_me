import 'dart:io';
import 'dart:ui';

import 'package:alarm/alarm.dart';
import 'package:clock_analog/core/logger.dart';
import 'package:clock_analog/model/note_model.dart';
import 'package:clock_analog/services/note_alarm_service.dart';
import 'package:clock_analog/services/alarm_health_service.dart';
import 'package:clock_analog/services/voice_customization_service.dart';
import 'package:clock_analog/view_model/database_helper/note_db_helper.dart';
import 'package:flutter/widgets.dart';
import 'package:workmanager/workmanager.dart';

class DailyAlarmMaintenanceService {
  static const String _uniqueWorkName = 'daily-alarm-coverage-refresh';
  static const String _taskName = 'refreshDailyAlarmCoverage';
  static bool _initialized = false;

  static Future<void> initialize() async {
    if (!Platform.isAndroid || _initialized) {
      return;
    }

    try {
      final workmanager = Workmanager();

      await workmanager.initialize(
        dailyAlarmMaintenanceDispatcher,
      );

      final alreadyScheduled =
          await workmanager.isScheduledByUniqueName(_uniqueWorkName);
      if (!alreadyScheduled) {
        await workmanager.registerPeriodicTask(
          _uniqueWorkName,
          _taskName,
          frequency: const Duration(hours: 12),
          initialDelay: const Duration(hours: 1),
        );
      }

      _initialized = true;
      AppLogger.log(
        '🔄 [DailyAlarmMaintenanceService] Background maintenance initialized.',
      );
    } catch (e, stackTrace) {
      AppLogger.error(
        'Failed to initialize daily alarm maintenance',
        e,
        stackTrace,
      );
    }
  }

  /// Refreshes alarm coverage for ALL repeating notes (daily + weekly).
  /// Called both by the background worker and on app startup.
  static Future<void> refreshAllCoverage() async {
    final dbHelper = NoteDbHelper();

    // Refresh missing coverage without stopping and rearming every alarm.
    await Alarm.initializeStorageAndCallbacks();
    await VoiceCustomizationService().load();
    await dbHelper.db;

    final enabledNotes = await dbHelper.getEnabled();
    final now = DateTime.now();
    final scheduledAlarms =
        await NoteAlarmService.getAlarmsCached(forceRefresh: true);
    Object? firstFailure;

    var synchronizedNotes = 0;
    for (final snapshot in enabledNotes) {
      final note = await dbHelper.getById(snapshot.id);
      if (note == null ||
          !note.isEnabled ||
          note.alarmSyncState == AlarmSyncState.pendingDelete) {
        continue;
      }
      if (!note.isRepeating) continue;

      try {
        if (NoteAlarmService.isRollingRepeating(note)) {
          if (scheduledAlarms.any((alarm) =>
              NoteAlarmService.resolveNoteIdFromAlarmSettings(alarm) ==
                  note.id &&
              NoteAlarmService.isAlarmCurrentlyRingingOrDue(alarm, now))) {
            continue;
          }
          // Ensure the 30-day daily window is filled in.
          await NoteAlarmService.ensureDailyAlarmCoverage(
            note,
            now: now,
            alarms: scheduledAlarms,
          );
        } else if (NoteAlarmService.isWeeklyRepeating(note)) {
          // For weekly alarms check if the base alarm still exists in the OS
          // scheduler. If not (e.g. after a device reboot), reschedule it.
          final existingAlarm = await NoteAlarmService.getAlarm(note.alarmId);
          if (existingAlarm != null &&
              (NoteAlarmService.isAlarmCurrentlyRingingOrDue(
                      existingAlarm, now) ||
                  await Alarm.isRinging(existingAlarm.id))) {
            continue;
          }
          final isScheduledAhead =
              existingAlarm != null && existingAlarm.dateTime.isAfter(now);
          if (!isScheduledAhead) {
            await NoteAlarmService.scheduleWeeklyAlarm(note, now: now);
          }
        }
        if (note.hasPendingSnooze) {
          await NoteAlarmService.restoreSnooze(note);
        }
        if (!await retainLiveCoverage(note, database: dbHelper)) continue;
        final current = await dbHelper.getById(note.id);
        if (current == null ||
            current.updatedAt != note.updatedAt ||
            current.alarmSyncUpdatedAt != note.alarmSyncUpdatedAt) {
          continue;
        }
        if (note.alarmSyncState != AlarmSyncState.ready) {
          await dbHelper.updateAlarmStateIfCurrent(
            note.copyWith(
              alarmSyncState: AlarmSyncState.ready,
              alarmSyncUpdatedAt: DateTime.now(),
              clearAlarmSyncError: true,
            ),
          );
        }
        synchronizedNotes++;
      } catch (error, stackTrace) {
        firstFailure ??= error;
        AppLogger.error(
          'Background coverage sync failed for note=${note.id}',
          error,
          stackTrace,
        );
        await dbHelper.updateAlarmStateIfCurrent(
          note.copyWith(
            alarmSyncState: AlarmSyncState.error,
            alarmSyncUpdatedAt: DateTime.now(),
            alarmSyncError: error.toString(),
          ),
        );
      }
    }

    if (firstFailure != null) {
      throw StateError('Alarm coverage refresh contained failures.');
    }
    if (synchronizedNotes > 0) {
      try {
        await AlarmHealthService().recordSuccess();
      } catch (_) {}
    }
  }

  /// A foreground deletion may finish while a background worker schedules an
  /// older snapshot. Recheck after all OS work and remove that stale coverage.
  static Future<bool> retainLiveCoverage(
    NoteModel scheduled, {
    NoteDbHelper? database,
    Future<void> Function(NoteModel)? cancel,
  }) async {
    final current = await (database ?? NoteDbHelper()).getById(scheduled.id);
    if (current == null ||
        !current.isEnabled ||
        current.alarmSyncState == AlarmSyncState.pendingDelete) {
      await (cancel ?? NoteAlarmService.cancelScheduledAlarms)(scheduled);
      return false;
    }
    return true;
  }

  // Keep the old name as an alias so nothing that still calls it breaks.
  static Future<void> refreshDailyCoverage() => refreshAllCoverage();
}

@pragma('vm:entry-point')
void dailyAlarmMaintenanceDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    WidgetsFlutterBinding.ensureInitialized();
    DartPluginRegistrant.ensureInitialized();

    if (task != DailyAlarmMaintenanceService._taskName) {
      return true;
    }

    try {
      await DailyAlarmMaintenanceService.refreshAllCoverage();
      AppLogger.log(
        '✅ [DailyAlarmMaintenanceService] All repeating alarm coverage refreshed in background.',
      );
      return true;
    } catch (e, stackTrace) {
      AppLogger.error(
        'Background alarm coverage refresh failed',
        e,
        stackTrace,
      );
      return false;
    }
  });
}
