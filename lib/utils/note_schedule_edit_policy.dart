import 'package:flutter/foundation.dart';

import '../model/note_model.dart';
import 'repeat_utils.dart';

/// Editing content alone must not reactivate an imported or paused reminder.
bool shouldEnableEditedNote(
  NoteModel original, {
  required DateTime alarmTime,
  List<int>? repeatDays,
  int? monthlyDay,
  DateTime? now,
}) {
  if (original.isEnabled) return true;
  final scheduleChanged = alarmTime != original.alarmTime ||
      (RepeatUtils.isMonthly(repeatDays) &&
          (monthlyDay ?? alarmTime.day).clamp(1, 31) !=
              (original.monthlyDay ?? original.alarmTime.day).clamp(1, 31)) ||
      !listEquals(RepeatUtils.normalizeRepeatDays(original.repeatDays),
          RepeatUtils.normalizeRepeatDays(repeatDays));
  if (!scheduleChanged) return false;
  return RepeatUtils.nextOccurrence(alarmTime, repeatDays,
          monthlyDay: monthlyDay, now: now) !=
      null;
}
