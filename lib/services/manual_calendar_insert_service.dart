import 'package:clock_analog/model/note_model.dart';
import 'package:clock_analog/utils/localization_utils.dart';
import 'package:clock_analog/utils/repeat_utils.dart';
import 'package:flutter/services.dart';

class ManualCalendarInsertResult {
  const ManualCalendarInsertResult({
    required this.opened,
    required this.saved,
    this.message,
  });

  final bool opened;
  final bool saved;
  final String? message;
}

class ManualCalendarInsertService {
  const ManualCalendarInsertService();

  static const MethodChannel _channel =
      MethodChannel('com.notecaller.app/calendar_insert');

  Future<ManualCalendarInsertResult> openForNote(NoteModel note) async {
    final start = _effectiveStart(note);
    final end = start.add(const Duration(minutes: 5));
    final description = _descriptionFor(note);
    try {
      final result = await _channel.invokeMapMethod<String, dynamic>(
        'openCalendarInsert',
        {
          'title': note.title.trim().isNotEmpty
              ? note.title.trim()
              : trOrFallback('note.calendarTitle', 'Not Asistanı Hatırlatması'),
          'description': description,
          'beginMillis': start.millisecondsSinceEpoch,
          'endMillis': end.millisecondsSinceEpoch,
        },
      );
      return ManualCalendarInsertResult(
        opened: result?['opened'] == true,
        saved: result?['saved'] == true,
        message: result?['message'] as String?,
      );
    } on PlatformException catch (error) {
      return ManualCalendarInsertResult(
        opened: false,
        saved: false,
        message: error.message,
      );
    }
  }

  DateTime _effectiveStart(NoteModel note) {
    if (note.hasPendingSnooze) return note.snoozeUntil!;
    if (RepeatUtils.isRepeating(note.repeatDays)) {
      return note.nextAlarmTime ?? note.alarmTime;
    }
    return note.alarmTime;
  }

  String _descriptionFor(NoteModel note) {
    final content = note.textContent?.trim();
    if (content != null && content.isNotEmpty) return content;
    return "${trOrFallback('note.calendarDescription', 'Not Asistanı notu')}: ${note.contactName}";
  }
}
