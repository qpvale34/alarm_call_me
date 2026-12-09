import 'package:alarm/alarm.dart';
import 'package:clock_analog/model/note_model.dart';
import 'package:clock_analog/services/note_alarm_service.dart';

/// A platform mutation that is already sufficient for immediate UI feedback,
/// plus optional durability work that must be observed and persisted by the
/// caller without extending the visible response path.
class AlarmCommandResult<T> {
  const AlarmCommandResult({
    this.value,
    this.deferredWork,
  });

  final T? value;
  final Future<void> Function()? deferredWork;

  bool get hasDeferredCompletion => deferredWork != null;
}

/// Application-facing alarm command surface.
///
/// Views and cubits issue intent through this coordinator rather than
/// mutating the alarm plugin directly. NoteAlarmService remains responsible
/// for deterministic planning and serialized platform writes.
class AlarmCoordinator {
  const AlarmCoordinator();

  /// Installs the nearest user-visible alarm immediately and exposes rolling
  /// daily-coverage completion so the Cubit can persist pending/error state.
  Future<AlarmCommandResult<DateTime>> scheduleTrackedNote(
    NoteModel note, {
    DateTime? now,
    bool replaceExisting = true,
  }) async {
    final current = now ?? DateTime.now();
    final scheduledTime = await NoteAlarmService.scheduleNote(
      note,
      now: current,
      replaceExisting: replaceExisting,
    );
    final deferredWork = scheduledTime != null &&
            NoteAlarmService.isRollingRepeating(note)
        ? () => NoteAlarmService.ensureDailyAlarmCoverage(note, now: current)
            .then<void>((_) {})
        : null;
    return AlarmCommandResult<DateTime>(
      value: scheduledTime,
      deferredWork: deferredWork,
    );
  }

  Future<void> cancelNote(NoteModel note) {
    return NoteAlarmService.cancelScheduledAlarms(note);
  }

  /// Makes the temporary snooze actionable before recurring-window
  /// reconciliation completes. The caller records any deferred failure.
  Future<AlarmCommandResult<AlarmSettings>> snoozeTracked(
    NoteModel note,
    AlarmSettings ringingSettings,
    DateTime snoozeUntil,
  ) async {
    final settings = await NoteAlarmService.scheduleSnooze(
      note,
      ringingSettings: ringingSettings,
      snoozeUntil: snoozeUntil,
      reconcileRepeatingNote: false,
    );
    final deferredWork = note.isRepeating
        ? () =>
            NoteAlarmService.rescheduleRepeatingNote(note).then<void>((_) {})
        : null;
    return AlarmCommandResult<AlarmSettings>(
      value: settings,
      deferredWork: deferredWork,
    );
  }

  Future<void> restoreSnooze(NoteModel note) {
    return NoteAlarmService.restoreSnooze(note);
  }

  Future<DateTime?> rescheduleRepeatingNote(NoteModel note) {
    return NoteAlarmService.rescheduleRepeatingNote(note);
  }

  /// Stops audible ringing before recurring reschedule work; views wait only
  /// for the stop, while state owners track the deferred completion.
  Future<AlarmCommandResult<void>> stopTracked(
    NoteModel note, {
    int? alarmId,
  }) async {
    await NoteAlarmService.stopAlarmAndHandleRepeat(
      note,
      alarmId: alarmId,
      rescheduleAfterStop: false,
    );
    final deferredWork = note.isEnabled && note.isRepeating
        ? () =>
            NoteAlarmService.rescheduleRepeatingNote(note).then<void>((_) {})
        : null;
    return AlarmCommandResult<void>(
      deferredWork: deferredWork,
    );
  }
}
