import 'package:clock_analog/model/note_model.dart';
import 'package:clock_analog/services/alarm_minute_conflict.dart';
import 'package:clock_analog/view_model/bloc/note_bloc/note_cubit.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Mirrors the save-time check, which remains authoritative for concurrent edits.
class AlarmConflictNotice extends StatelessWidget {
  const AlarmConflictNotice({
    super.key,
    required this.alarmTime,
    this.noteId,
    this.repeatDays,
    this.monthlyDay,
  });

  final DateTime alarmTime;
  final String? noteId;
  final List<int>? repeatDays;
  final int? monthlyDay;

  @override
  Widget build(BuildContext context) {
    final notes = context.watch<NoteCubit?>()?.notes;
    if (notes == null || notes.isEmpty) return const SizedBox.shrink();
    final draft = NoteModel(
      id: noteId ?? '',
      title: '',
      contactId: '',
      contactName: '',
      alarmId: 0,
      alarmTime: alarmTime,
      repeatDays: repeatDays,
      monthlyDay: monthlyDay,
    );
    if (!hasAlarmMinuteConflict(draft, notes, now: DateTime.now())) {
      return const SizedBox.shrink();
    }
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      liveRegion: true,
      child: Container(
        key: const Key('alarm-conflict-notice'),
        margin: const EdgeInsets.only(top: 12),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          color: colors.primary.withValues(alpha: 0.09),
        ),
        child: Row(
          children: [
            Icon(Icons.notifications_active_rounded,
                color: colors.primary, size: 21),
            const SizedBox(width: 10),
            Expanded(child: Text('note.alarmNotificationPreview'.tr())),
          ],
        ),
      ),
    );
  }
}
