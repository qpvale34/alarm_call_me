import 'package:clock_analog/model/note_model.dart';
import 'package:clock_analog/services/daily_alarm_maintenance_service.dart';
import 'package:clock_analog/view_model/database_helper/note_db_helper.dart';
import 'package:flutter_test/flutter_test.dart';

class _Db extends NoteDbHelper {
  _Db(this.current) : super.forTesting();
  NoteModel? current;
  @override
  Future<NoteModel?> getById(String id) async => current;
}

void main() {
  final scheduled = NoteModel(
      id: 'worker-snapshot',
      title: 'Reminder',
      contactId: '',
      contactName: '',
      alarmId: 51,
      repeatDays: [-1],
      alarmTime: DateTime(2030));
  for (final current in [
    null,
    scheduled.copyWith(isEnabled: false),
    scheduled.copyWith(alarmSyncState: AlarmSyncState.pendingDelete)
  ]) {
    test(
        'background coverage cannot rearm a discarded note: ${current?.alarmSyncState}',
        () async {
      final cancelled = <String>[];
      final retained = await DailyAlarmMaintenanceService.retainLiveCoverage(
        scheduled,
        database: _Db(current),
        cancel: (note) async {
          cancelled.add(note.id);
        },
      );
      expect(retained, isFalse);
      expect(cancelled, [scheduled.id]);
    });
  }
  test('a live note keeps its completed coverage', () async {
    var cancellations = 0;
    expect(
        await DailyAlarmMaintenanceService.retainLiveCoverage(
          scheduled,
          database: _Db(scheduled),
          cancel: (_) async {
            cancellations++;
          },
        ),
        isTrue);
    expect(cancellations, 0);
  });
}
