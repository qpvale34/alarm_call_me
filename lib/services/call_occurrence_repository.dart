import 'package:alarm/alarm.dart';
import 'package:clock_analog/model/note_model.dart';
import 'package:clock_analog/view_model/database_helper/note_db_helper.dart';

enum CallOccurrenceDisposition { answered, declined }

/// Persists the disposition of one concrete alarm occurrence.
///
/// Alarm ids may be reused by repeating notes, so the scheduled timestamp is
/// part of the key. Values are stored in the existing encrypted app database.
class CallOccurrenceRepository {
  CallOccurrenceRepository({NoteDbHelper? database})
      : _database = database ?? NoteDbHelper();

  static const _prefix = 'handled_call_occurrence:';
  final NoteDbHelper _database;

  Future<void> mark(
    NoteModel note,
    AlarmSettings alarmSettings,
    CallOccurrenceDisposition disposition,
  ) =>
      _database.putIntegrationValue(
        _key(note, alarmSettings),
        '${disposition.name}|${DateTime.now().toUtc().toIso8601String()}',
      );

  Future<bool> isHandled(NoteModel note, AlarmSettings alarmSettings) async =>
      await _database.getIntegrationValue(_key(note, alarmSettings)) != null;

  Future<void> pruneExpired() => _database.deleteIntegrationValuesBefore(
        prefix: _prefix,
        cutoff: DateTime.now().toUtc().subtract(const Duration(days: 2)),
      );

  String _key(NoteModel note, AlarmSettings alarmSettings) =>
      '$_prefix${note.id}:${alarmSettings.id}:'
      '${alarmSettings.dateTime.toUtc().millisecondsSinceEpoch}';
}
