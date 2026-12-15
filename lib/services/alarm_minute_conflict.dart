import 'package:clock_analog/model/note_model.dart';
import 'package:clock_analog/utils/repeat_utils.dart';

bool _activeCall(NoteModel note) =>
    note.isEnabled &&
    !note.isMarkedForDelete &&
    note.deliveryMode == NoteDeliveryMode.call;

bool _sameClock(DateTime a, DateTime b) =>
    a.hour == b.hour && a.minute == b.minute;

bool _sameMinute(DateTime a, DateTime b) =>
    a.year == b.year &&
    a.month == b.month &&
    a.day == b.day &&
    _sameClock(a, b);

bool _occursAt(NoteModel note, DateTime time, DateTime now) {
  if (!time.isAfter(now) || !_sameClock(note.alarmTime, time)) return false;
  final before = time.subtract(Duration(
    seconds: time.second,
    milliseconds: time.millisecond,
    microseconds: time.microsecond + 1,
  ));
  final next = RepeatUtils.nextOccurrence(note.alarmTime, note.repeatDays,
      now: before.isAfter(now) ? before : now, monthlyDay: note.monthlyDay);
  return next != null && _sameMinute(next, time);
}

bool _overlap(NoteModel a, NoteModel b, DateTime now) {
  if (!_sameClock(a.alarmTime, b.alarmTime)) return false;
  if (!a.isRepeating) return _occursAt(b, a.alarmTime, now);
  if (!b.isRepeating) return _occursAt(a, b.alarmTime, now);
  if (a.isDaily || b.isDaily) return true;
  if (a.isMonthly && b.isMonthly) {
    // All days from 28 onward meet in February of a non-leap year.
    final x = (a.monthlyDay ?? a.alarmTime.day).clamp(1, 31);
    final y = (b.monthlyDay ?? b.alarmTime.day).clamp(1, 31);
    return x == y || (x >= 28 && y >= 28);
  }
  // An unbounded monthly reminder eventually meets every weekday.
  if (a.isMonthly || b.isMonthly) return true;
  return RepeatUtils.normalizeRepeatDays(a.repeatDays)
      .any(RepeatUtils.normalizeRepeatDays(b.repeatDays).contains);
}

/// Repairs pre-existing collisions once. Prefer live calls, then the oldest
/// saved call, independent of the SQL ordering and seconds in the alarm time.
List<NoteModel> existingAlarmFallbacks(
  Iterable<NoteModel> notes, {
  required DateTime now,
  Set<String> ringingNoteIds = const {},
}) {
  final calls = notes.where(_activeCall).toList()
    ..sort((a, b) {
      final liveA = ringingNoteIds.contains(a.id);
      final liveB = ringingNoteIds.contains(b.id);
      if (liveA != liveB) return liveA ? -1 : 1;
      final created = a.createdAt.compareTo(b.createdAt);
      return created != 0 ? created : a.id.compareTo(b.id);
    });
  final slots = <int, List<NoteModel>>{};
  List<NoteModel> at(DateTime time) =>
      slots.putIfAbsent(time.hour * 60 + time.minute, () => []);
  final changes = <NoteModel>[];
  for (final note in calls) {
    final regular = at(note.alarmTime);
    final live = ringingNoteIds.contains(note.id);
    final snooze = note.snoozeUntil;
    final hasSnooze =
        snooze != null && snooze.isAfter(now) && !note.snoozeAsNotification;
    if (!live &&
        regular.isNotEmpty &&
        hasAlarmMinuteConflict(
            hasSnooze ? note.copyWith(clearSnoozeUntil: true) : note, regular,
            now: now)) {
      changes.add(note.copyWith(deliveryMode: NoteDeliveryMode.notification));
      continue;
    }
    var resolved = note;
    if (hasSnooze) {
      final reserved = at(snooze);
      if (!live &&
          hasAlarmMinuteConflict(note, reserved, now: now, snoozeOnly: true)) {
        resolved = note.copyWith(snoozeAsNotification: true);
        changes.add(resolved);
      } else if (!identical(reserved, regular)) {
        reserved.add(note);
      }
    }
    if (note.isRepeating || note.alarmTime.isAfter(now) || hasSnooze) {
      regular.add(resolved);
    }
  }
  return changes;
}

bool hasAlarmMinuteConflict(NoteModel candidate, Iterable<NoteModel> others,
    {required DateTime now, bool snoozeOnly = false}) {
  if (!_activeCall(candidate)) return false;
  final snooze = candidate.snoozeAsNotification ? null : candidate.snoozeUntil;
  if (snooze != null && _occursAt(candidate, snooze, now)) return true;
  for (final other in others) {
    if (other.id == candidate.id || !_activeCall(other)) continue;
    final reserved = other.snoozeAsNotification ? null : other.snoozeUntil;
    if (!snoozeOnly &&
        (_overlap(candidate, other, now) ||
            (reserved != null && _occursAt(candidate, reserved, now)))) {
      return true;
    }
    if (snooze != null &&
        snooze.isAfter(now) &&
        (_occursAt(other, snooze, now) ||
            (reserved != null &&
                reserved.isAfter(now) &&
                _sameMinute(snooze, reserved)))) {
      return true;
    }
  }
  return false;
}
