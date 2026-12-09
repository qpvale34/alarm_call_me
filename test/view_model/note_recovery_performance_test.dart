import 'dart:async';
import 'package:clock_analog/model/note_model.dart';
import 'package:clock_analog/services/alarm_coordinator.dart';
import 'package:clock_analog/services/home_widget_sync_helper.dart';
import 'package:clock_analog/services/trash_preferences.dart';
import 'package:clock_analog/view_model/bloc/note_bloc/note_cubit.dart';
import 'package:clock_analog/view_model/database_helper/note_db_helper.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../support/memory_trash_support.dart';

class _Db extends NoteDbHelper with MemoryTrashSupport {
  _Db() : super.forTesting();
  final live = <String, NoteModel>{};
  int reads = 0;
  Completer<void>? readGate;
  @override
  Future<List<NoteModel>> getAll() async {
    reads++;
    final snapshot = live.values.toList();
    await readGate?.future;
    return snapshot;
  }

  @override
  Future<NoteModel?> getById(String id) async => live[id];
  @override
  Future<NoteModel> insert(NoteModel note) async {
    live[note.id] = note;
    return note;
  }

  @override
  Future<int> update(NoteModel note) async {
    live[note.id] = note;
    return 1;
  }

  @override
  Future<int> updateAlarmState(NoteModel note) async {
    if (!live.containsKey(note.id)) return 0;
    live[note.id] = note;
    return 1;
  }

  @override
  Future<int> delete(String id) async => live.remove(id) == null ? 0 : 1;
}

class _Alarms extends AlarmCoordinator {
  Completer<void>? scheduleGate;
  int scheduled = 0, cancelled = 0;
  bool failCancel = false;
  @override
  Future<void> cancelNote(NoteModel note) async {
    cancelled++;
    if (failCancel) throw StateError('cancel failed');
  }

  @override
  Future<AlarmCommandResult<DateTime>> scheduleTrackedNote(NoteModel note,
      {DateTime? now, bool replaceExisting = true}) async {
    scheduled++;
    await scheduleGate?.future;
    return AlarmCommandResult(value: note.alarmTime);
  }
}

class _Widget extends HomeWidgetSyncHelper {
  List<NoteModel> published = [];
  @override
  Future<void> scheduleUpdate(List<NoteModel> Function() notes,
      [BuildContext? context, bool force = false]) async {
    published = List.of(notes());
  }
}

class _Preferences extends TrashPreferences {
  bool useTrash = true;
  @override
  Future<bool> get enabled async => useTrash;
}

NoteModel _note({bool past = false}) => NoteModel(
      id: 'recover-me',
      title: 'Original',
      textContent: 'Keep this content',
      contactId: 'contact',
      contactName: 'Person',
      alarmId: 51,
      alarmTime: DateTime.now().add(Duration(hours: past ? -1 : 1)),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Db db;
  late _Alarms alarms;
  late _Widget widget;
  late _Preferences prefs;
  late NoteCubit cubit;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    db = _Db();
    alarms = _Alarms();
    widget = _Widget();
    prefs = _Preferences();
    cubit = NoteCubit(
        dbHelper: db,
        alarmCoordinator: alarms,
        widgetSyncHelper: widget,
        trashPreferences: prefs);
  });
  tearDown(() async {
    await cubit.close();
  });

  test('trash survives restart; restore is serialized and does not duplicate',
      () async {
    final original = _note();
    db.live[original.id] = original;
    await cubit.loadNotes();
    expect(await cubit.deleteNote(original.id), isTrue);
    expect(alarms.cancelled, 1);
    expect(db.live, isEmpty);
    expect(widget.published, isEmpty);
    expect(db.trash[original.id]!.note.textContent, original.textContent);
    final reopened = NoteCubit(
        dbHelper: db,
        alarmCoordinator: alarms,
        widgetSyncHelper: widget,
        trashPreferences: prefs);
    await reopened.loadNotes();
    expect(reopened.notes, isEmpty);
    final results = await Future.wait([
      reopened.restoreTrashedNote(original.id),
      reopened.restoreTrashedNote(original.id),
    ]);
    expect(results, [true, false]);
    expect(db.live.length, 1);
    expect(db.live[original.id]!.alarmId, original.alarmId);
    expect(alarms.scheduled, 1);
    expect(db.trash, isEmpty);
    await reopened.close();
  });

  test('restoring an expired one-time note cannot start an immediate call',
      () async {
    final original = _note(past: true);
    db.live[original.id] = original;
    await cubit.loadNotes();
    await cubit.deleteNote(original.id);
    expect(await cubit.restoreTrashedNote(original.id), isTrue);
    expect(db.live[original.id]!.isEnabled, isFalse);
    expect(alarms.scheduled, 0);
    expect(db.live[original.id]!.snoozeAlarmId, isNull);
  });

  test('failed alarm cancellation keeps live note and permits a safe retry',
      () async {
    final original = _note();
    db.live[original.id] = original;
    await cubit.loadNotes();
    alarms.failCancel = true;
    expect(await cubit.deleteNote(original.id), isFalse);
    expect(db.live.containsKey(original.id), isTrue);
    expect(db.trash, isEmpty);
    alarms.failCancel = false;
    await cubit.retryAlarmSync(original.id);
    expect(db.live, isEmpty);
    expect(db.trash.containsKey(original.id), isTrue);
  });

  test('disabled trash performs permanent deletion without Undo', () async {
    final original = _note();
    db.live[original.id] = original;
    prefs.useTrash = false;
    await cubit.loadNotes();
    expect(await cubit.deleteNote(original.id), isTrue);
    expect(db.trash, isEmpty);
    expect(cubit.canUndoDeletion(original.id), isFalse);
  });

  test('text-only save preserves ready alarms and active snooze', () async {
    final original = _note().copyWith(
        snoozeAlarmId: 88,
        snoozeUntil: DateTime.now().add(const Duration(minutes: 3)),
        snoozeDuration: 3);
    db.live[original.id] = original;
    await cubit.loadNotes();
    expect(await cubit.updateNote(original.copyWith(textContent: 'Edited')),
        isTrue);
    expect(alarms.cancelled, 0);
    expect(alarms.scheduled, 0);
    expect(db.live[original.id]!.snoozeAlarmId, 88);
    expect(db.live[original.id]!.textContent, 'Edited');
  });

  test(
      'alarm title change still updates OS presentation and preserves alarm ID',
      () async {
    final original = _note();
    db.live[original.id] = original;
    await cubit.loadNotes();
    expect(
        await cubit
            .updateNote(original.copyWith(title: 'New title', alarmId: 999)),
        isTrue);
    expect(alarms.cancelled, 1);
    expect(alarms.scheduled, 1);
    expect(db.live[original.id]!.alarmId, original.alarmId);
  });

  test('a late reload cannot resurrect a deleted note', () async {
    final original = _note();
    db.live[original.id] = original;
    await cubit.loadNotes();
    db.readGate = Completer<void>();
    final reload = cubit.loadNotes(showLoading: false);
    await Future<void>.delayed(Duration.zero);
    await cubit.deleteNote(original.id);
    db.readGate!.complete();
    await reload;
    expect(cubit.notes, isEmpty);
    expect(db.trash.length, 1);
  });

  test('a late reload cannot overwrite a text edit', () async {
    final original = _note();
    db.live[original.id] = original;
    await cubit.loadNotes();
    db.readGate = Completer<void>();
    final reload = cubit.loadNotes(showLoading: false);
    await Future<void>.delayed(Duration.zero);
    await cubit.updateNote(original.copyWith(textContent: 'Keep latest edit'));
    db.readGate!.complete();
    await reload;
    expect(cubit.notes.single.textContent, 'Keep latest edit');
  });

  test('a note restored by an importer can be edited normally', () async {
    final original = _note();
    db.live[original.id] = original;
    await cubit.loadNotes();
    await cubit.deleteNote(original.id);
    await db.restoreFromTrash(original.id, original);
    await cubit.loadNotes();
    await cubit
        .updateNote(original.copyWith(textContent: 'Imported and edited'));
    expect(cubit.notes.single.textContent, 'Imported and edited');
  });

  test('enabling then deleting cannot rearm the deleted note', () async {
    final original = _note().copyWith(isEnabled: false);
    db.live[original.id] = original;
    await cubit.loadNotes();
    alarms.scheduleGate = Completer<void>();
    final enable = cubit.toggleNoteEnabled(original.id, true);
    await Future<void>.delayed(Duration.zero);
    final remove = cubit.deleteNote(original.id);
    await Future<void>.delayed(Duration.zero);
    expect(db.trash, isEmpty);
    alarms.scheduleGate!.complete();
    await enable;
    expect(await remove, isTrue);
    expect(alarms.scheduled, 1);
    expect(alarms.cancelled, 2);
    expect(db.live, isEmpty);
    expect(db.trash.length, 1);
  });

  test('concurrent loads share a single DB query', () async {
    db.live['recover-me'] = _note();
    db.readGate = Completer<void>();
    final first = cubit.loadNotes(), second = cubit.loadNotes();
    await Future<void>.delayed(Duration.zero);
    expect(db.reads, 1);
    db.readGate!.complete();
    await Future.wait([first, second]);
    expect(cubit.notes.length, 1);
  });
}
