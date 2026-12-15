import 'package:shared_preferences/shared_preferences.dart';
import '../support/memory_trash_support.dart';
import 'dart:convert';
import 'dart:io';

import 'dart:async';

import 'package:alarm/alarm.dart';
import 'package:clock_analog/model/note_model.dart';
import 'package:clock_analog/services/app_cleanup_service.dart';
import 'package:clock_analog/services/alarm_coordinator.dart';
import 'package:clock_analog/services/home_widget_sync_helper.dart';
import 'package:clock_analog/services/note_alarm_service.dart';
import 'package:clock_analog/view_model/bloc/note_bloc/note_cubit.dart';
import 'package:clock_analog/view_model/database_helper/note_db_helper.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

class _InMemoryNoteDbHelper extends NoteDbHelper with MemoryTrashSupport {
  _InMemoryNoteDbHelper() : super.forTesting();

  final Map<String, NoteModel> _store = <String, NoteModel>{};
  bool missUpdate = false;

  @override
  Future<List<NoteModel>> getAll() async => _store.values.toList();

  @override
  Future<NoteModel?> getById(String id) async => _store[id];

  @override
  Future<NoteModel?> getByAlarmId(int alarmId) async {
    for (final note in _store.values) {
      if (note.alarmId == alarmId || note.snoozeAlarmId == alarmId) {
        return note;
      }
    }
    return null;
  }

  @override
  Future<NoteModel> insert(NoteModel note) async {
    _store[note.id] = note;
    return note;
  }

  @override
  Future<int> update(NoteModel note) async {
    if (missUpdate) return 0;
    _store[note.id] = note;
    return 1;
  }

  @override
  Future<int> updateAlarmState(NoteModel note) async {
    _store[note.id] = note;
    return 1;
  }

  @override
  Future<int> clearSnoozeState(String id) async {
    final current = _store[id];
    if (current != null) {
      _store[id] = current.copyWith(
        clearSnoozeDuration: true,
        clearSnoozeUntil: true,
        clearSnoozeAlarmId: true,
      );
    }
    return 1;
  }

  @override
  Future<int> delete(String id) async {
    _store.remove(id);
    return 1;
  }
}

class _NoOpHomeWidgetSyncHelper extends HomeWidgetSyncHelper {
  List<NoteModel>? lastSyncedNotes;

  @override
  Future<void> scheduleUpdate(
    List<NoteModel> Function() notesProvider, [
    BuildContext? context,
    bool force = false,
  ]) async {
    lastSyncedNotes = List<NoteModel>.from(notesProvider());
  }
}

class _FakeAlarmCoordinator extends AlarmCoordinator {
  bool shouldFailSchedule = false;
  bool shouldFailCancel = false;
  Completer<void>? cancellation;
  Future<void> Function()? deferredCoverage;
  final List<String> scheduledIds = <String>[];
  final List<String> canceledIds = <String>[];
  final List<String> snoozedIds = <String>[];

  @override
  Future<AlarmCommandResult<DateTime>> scheduleTrackedNote(
    NoteModel note, {
    DateTime? now,
    bool replaceExisting = true,
  }) async {
    if (shouldFailSchedule) {
      throw StateError('schedule failed');
    }
    scheduledIds.add(note.id);
    return AlarmCommandResult<DateTime>(
      value: note.alarmTime,
      deferredWork: deferredCoverage,
    );
  }

  @override
  Future<void> cancelNote(NoteModel note) async {
    await cancellation?.future;
    if (shouldFailCancel) {
      throw StateError('cancel failed');
    }
    canceledIds.add(note.id);
  }

  @override
  Future<AlarmCommandResult<AlarmSettings>> snoozeTracked(
    NoteModel note,
    AlarmSettings ringingSettings,
    DateTime snoozeUntil,
  ) async {
    if (shouldFailSchedule) {
      throw StateError('snooze failed');
    }
    snoozedIds.add(note.id);
    return AlarmCommandResult<AlarmSettings>(
      value: NoteAlarmService.buildSnoozeSettings(note, snoozeUntil),
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  group('NoteCubit CRUD, pin, toggle, snooze, and retry flows', () {
    late _InMemoryNoteDbHelper dbHelper;
    late _FakeAlarmCoordinator coordinator;
    late NoteCubit cubit;

    setUp(() {
      dbHelper = _InMemoryNoteDbHelper();
      coordinator = _FakeAlarmCoordinator();
      cubit = NoteCubit(
        dbHelper: dbHelper,
        alarmCoordinator: coordinator,
        widgetSyncHelper: _NoOpHomeWidgetSyncHelper(),
      );
    });

    tearDown(() async {
      await cubit.close();
    });

    test('createNote persists note, schedules alarm, and marks state ready',
        () async {
      final futureTime = DateTime.now().add(const Duration(hours: 2));
      final created = await cubit.createNote(
        title: 'Toplantı',
        textContent: 'Proje sunumu',
        contactId: 'manager',
        contactName: 'Müdür',
        alarmTime: futureTime,
      );

      expect(created, isNotNull);
      expect(created!.alarmSyncState, AlarmSyncState.ready);
      expect(coordinator.scheduledIds, [created.id]);
      expect(cubit.activeNotes.map((n) => n.id), [created.id]);
      expect(cubit.pastNotes, isEmpty);
    });

    test('create-only cubit is not considered a fully loaded note list',
        () async {
      await cubit.createNote(
        title: 'Created before list load',
        contactId: 'assistant',
        contactName: 'Assistant',
        alarmTime: DateTime.now().add(const Duration(hours: 1)),
      );

      expect(cubit.hasLoadedNotes, isFalse);
      final result = await AppCleanupService().deleteAllNotes(cubit);
      expect(result.deletedCount, 0);
      expect(result.failedCount, 1);
      expect(dbHelper.getById((cubit.notes.single).id), completion(isNotNull));
    });

    test('concurrent calls keep first call and downgrade collision', () async {
      final time =
          DateTime.now().add(const Duration(days: 1)).copyWith(second: 0);
      Future<NoteModel?> create(int second) => cubit.createNote(
          title: 'Call $second',
          contactId: 'assistant',
          contactName: 'Assistant',
          alarmTime: time.copyWith(second: second));
      final results = await Future.wait([create(1), create(59)]);
      expect(results.whereType<NoteModel>(), hasLength(2));
      final saved = await dbHelper.getAll();
      expect(saved, hasLength(2));
      expect(saved.where((note) => note.deliveryMode == NoteDeliveryMode.call),
          hasLength(1));
      expect(
          saved.where(
              (note) => note.deliveryMode == NoteDeliveryMode.notification),
          hasLength(1));
      expect(results[0]!.deliveryMode, NoteDeliveryMode.call);
      expect(results[1]!.deliveryMode, NoteDeliveryMode.notification);
      expect(coordinator.scheduledIds, hasLength(2));
      expect(coordinator.canceledIds, isEmpty);
    });

    test('an edit colliding with call downgrades to notification', () async {
      final time = DateTime.now().add(const Duration(days: 1));
      final first = (await cubit.createNote(
          title: 'A', contactId: 'a', contactName: 'A', alarmTime: time))!;
      final second = (await cubit.createNote(
          title: 'B',
          contactId: 'b',
          contactName: 'B',
          alarmTime: time.add(const Duration(minutes: 1))))!;
      expect(
          await cubit.updateNote(second.copyWith(alarmTime: first.alarmTime),
              waitForAlarmSync: false),
          isTrue);
      final edited = (await dbHelper.getById(second.id))!;
      expect(edited.alarmTime, first.alarmTime);
      expect(edited.deliveryMode, NoteDeliveryMode.notification);
      expect((await dbHelper.getById(first.id))!.deliveryMode,
          NoteDeliveryMode.call);
    });

    for (final trash in [false, true]) {
      test(
          'collision on ${trash ? 'restore' : 'enable'} keeps the existing call',
          () async {
        final time = DateTime.now().add(const Duration(days: 1));
        Future<NoteModel?> create(String name) => cubit.createNote(
              title: name,
              contactId: 'assistant',
              contactName: 'Assistant',
              alarmTime: time,
            );
        final old = (await create('Old'))!;
        if (trash) {
          expect(await cubit.deleteNote(old.id), isTrue);
        } else {
          await cubit.toggleNoteEnabled(old.id, false);
        }
        final first = (await create('First'))!;
        if (trash) {
          expect(await cubit.restoreTrashedNote(old.id), isTrue);
        } else {
          await cubit.toggleNoteEnabled(old.id, true);
        }
        expect((await dbHelper.getById(first.id))!.deliveryMode,
            NoteDeliveryMode.call);
        final restored = (await dbHelper.getById(old.id))!;
        expect(restored.isEnabled, isTrue);
        expect(restored.deliveryMode, NoteDeliveryMode.notification);
        expect(restored.alarmSyncState, AlarmSyncState.ready);
        expect(await cubit.setDeliveryMode(restored, NoteDeliveryMode.call),
            isTrue);
        expect((await dbHelper.getById(old.id))!.deliveryMode,
            NoteDeliveryMode.notification);
      });
    }

    test('only the conflicting snooze uses notification delivery', () async {
      final origin = DateTime.now();
      final source = (await cubit.createNote(
        title: 'Repeating',
        contactId: 'assistant',
        contactName: 'Assistant',
        alarmTime: origin.add(const Duration(hours: 1)),
        repeatDays: const [-1],
      ))!;
      // Reserve both sides of a possible clock minute rollover during the test.
      for (final minutes in [10, 11]) {
        await cubit.createNote(
            title: 'Other',
            contactId: 'assistant',
            contactName: 'Assistant',
            alarmTime: origin.add(Duration(minutes: minutes)));
      }
      final ringing = NoteAlarmService.buildAlarmSettings(source, origin);
      final snooze = await cubit.snoozeAlarm(source, ringing, 10);
      expect(snooze!.notificationSettings.androidNotificationOnly, isTrue);
      expect(snooze.androidFullScreenIntent, isFalse);
      final stored =
          NoteModel.fromMap((await dbHelper.getById(source.id))!.toMap());
      expect(stored.snoozeAsNotification, isTrue);
      expect(stored.deliveryMode, NoteDeliveryMode.call);
      expect(
          NoteAlarmService.buildAlarmSettings(stored, stored.alarmTime)
              .notificationSettings
              .androidNotificationOnly,
          isFalse);
      await cubit.clearSnoozeForAlarm(source.id, snooze.id);
      expect(
          (await dbHelper.getById(source.id))!.snoozeAsNotification, isFalse);
    });

    test('togglePin reorders activeNotes with pinned notes first', () async {
      final base = DateTime.now().add(const Duration(hours: 1));
      final first = await cubit.createNote(
        title: 'First',
        contactId: 'assistant',
        contactName: 'Asistan',
        alarmTime: base,
      );
      final second = await cubit.createNote(
        title: 'Second',
        contactId: 'doctor',
        contactName: 'Doktor',
        alarmTime: base.add(const Duration(hours: 1)),
      );

      expect(cubit.activeNotes.map((n) => n.id), [first!.id, second!.id]);

      await cubit.togglePin(second.id);
      expect(cubit.activeNotes.first.id, second.id);
      expect(cubit.activeNotes.first.isPinned, isTrue);
    });

    test(
        'explicit delivery switch enables notification scheduling and preserves ID',
        () async {
      final created = await cubit.createNote(
        title: 'Monthly',
        contactId: 'assistant',
        contactName: 'Assistant',
        alarmTime: DateTime.now().add(const Duration(hours: 1)),
        repeatDays: const [-2],
        monthlyDay: 31,
        isPinned: true,
        deliveryMode: NoteDeliveryMode.notification,
      );
      expect(created!.deliveryMode, NoteDeliveryMode.notification);
      expect(created.monthlyDay, 31);
      expect(created.isPinned, isTrue);
      await cubit.toggleNoteEnabled(created.id, false);
      expect(cubit.notes.single.isEnabled, isFalse);
      expect(
          await cubit.setDeliveryMode(created, NoteDeliveryMode.call), isTrue);
      final changed = cubit.notes.single;
      expect(changed.isEnabled, isTrue);
      expect(changed.deliveryMode, NoteDeliveryMode.call);
      expect(changed.alarmId, created.alarmId);
      expect(changed.monthlyDay, 31);
      expect(coordinator.canceledIds, contains(created.id));
      expect(changed.alarmSyncState, AlarmSyncState.ready);
    });

    test('toggleNoteEnabled cancels alarm when disabled and re-schedules',
        () async {
      final futureTime = DateTime.now().add(const Duration(hours: 3));
      final note = await cubit.createNote(
        title: 'Toggle Test',
        contactId: 'assistant',
        contactName: 'Asistan',
        alarmTime: futureTime,
      );

      await cubit.toggleNoteEnabled(note!.id, false);
      final disabled = cubit.notes.single;
      expect(disabled.isEnabled, isFalse);
      expect(disabled.alarmSyncState, AlarmSyncState.ready);
      expect(coordinator.canceledIds, contains(note.id));

      await cubit.toggleNoteEnabled(note.id, true);
      final enabled = cubit.notes.single;
      expect(enabled.isEnabled, isTrue);
      expect(enabled.alarmSyncState, AlarmSyncState.ready);
    });

    test('updateNote preserves alarmId and updates content', () async {
      final futureTime = DateTime.now().add(const Duration(hours: 2));
      final note = await cubit.createNote(
        title: 'İlk Başlık',
        textContent: 'İlk içerik',
        contactId: 'assistant',
        contactName: 'Asistan',
        alarmTime: futureTime,
      );

      final updated = note!.copyWith(
        title: 'Yeni Başlık',
        textContent: 'Yeni içerik',
      );
      final ok = await cubit.updateNote(updated);

      expect(ok, isTrue);
      expect(cubit.notes.single.title, 'Yeni Başlık');
      expect(cubit.notes.single.alarmId, note.alarmId);
      expect(cubit.notes.single.alarmSyncState, AlarmSyncState.ready);
    });

    test('snoozeAlarm records snooze state and clearSnoozeForAlarm clears it',
        () async {
      final futureTime = DateTime.now().add(const Duration(minutes: 30));
      final note = await cubit.createNote(
        title: 'Snooze Note',
        contactId: 'assistant',
        contactName: 'Asistan',
        alarmTime: futureTime,
      );
      final ringingSettings = NoteAlarmService.buildAlarmSettings(
        note!,
        futureTime,
      );

      final snoozedSettings = await cubit.snoozeAlarm(
        note,
        ringingSettings,
        10,
      );
      expect(snoozedSettings, isNotNull);
      final snoozedNote = cubit.notes.single;
      expect(snoozedNote.hasPendingSnooze, isTrue);
      expect(snoozedNote.snoozeDuration, 10);

      await cubit.clearSnoozeForAlarm(
        snoozedNote.id,
        snoozedNote.snoozeAlarmId!,
      );
      expect(cubit.notes.single.hasPendingSnooze, isFalse);
    });

    test('retryAlarmSync recovers a note from AlarmSyncState.error', () async {
      coordinator.shouldFailSchedule = true;
      final futureTime = DateTime.now().add(const Duration(hours: 2));
      final failed = await cubit.createNote(
        title: 'Retry Note',
        contactId: 'assistant',
        contactName: 'Asistan',
        alarmTime: futureTime,
      );
      expect(failed!.alarmSyncState, AlarmSyncState.error);

      coordinator.shouldFailSchedule = false;
      await cubit.retryAlarmSync(failed.id);
      expect(coordinator.canceledIds, isEmpty);
      expect(cubit.notes.single.alarmSyncState, AlarmSyncState.ready);
    });

    test('editor save acknowledges durable update before alarm replacement',
        () async {
      final note = (await cubit.createNote(
        title: 'Caller',
        textContent: 'Original',
        contactId: 'manager',
        contactName: 'Caller',
        alarmTime: DateTime.now().add(const Duration(hours: 2)),
        deliveryMode: NoteDeliveryMode.notification,
      ))!;
      final cancellation = coordinator.cancellation = Completer<void>();
      final coverage = Completer<void>();
      coordinator.deferredCoverage = () => coverage.future;
      final savedPending = cubit.stream.firstWhere(
        (state) =>
            state is NoteSaved &&
            state.note.alarmSyncState == AlarmSyncState.pending,
      );

      final updated = note.copyWith(textContent: 'New notification body');
      expect(await cubit.updateNote(updated, waitForAlarmSync: false), isTrue);
      expect(
          (await dbHelper.getById(note.id))?.textContent, updated.textContent);
      expect((await dbHelper.getById(note.id))?.alarmSyncState,
          AlarmSyncState.pending);
      expect(coordinator.scheduledIds, [note.id]);

      final pin = cubit.togglePin(note.id);
      expect((await dbHelper.getById(note.id))?.isPinned, isFalse);
      cancellation.complete();
      await savedPending;
      await pin;
      expect(coordinator.canceledIds, [note.id]);
      expect(coordinator.scheduledIds, [note.id, note.id]);
      expect((await dbHelper.getById(note.id))?.alarmSyncState,
          AlarmSyncState.pending);

      final ready = cubit.stream.firstWhere(
        (state) =>
            state is NoteLoaded &&
            cubit.notes.single.alarmSyncState == AlarmSyncState.ready,
      );
      coverage.complete();
      await ready;
      expect((await dbHelper.getById(note.id))?.isPinned, isTrue);
      expect((await dbHelper.getById(note.id))?.alarmId, note.alarmId);
    });

    test('editor does not acknowledge a write that changed no rows', () async {
      final note = (await cubit.createNote(
        title: 'Caller',
        contactId: 'manager',
        contactName: 'Caller',
        alarmTime: DateTime.now().add(const Duration(hours: 2)),
      ))!;
      dbHelper.missUpdate = true;
      final updated = note.copyWith(title: 'Never persisted');

      expect(await cubit.updateNote(updated, waitForAlarmSync: false), isFalse);
      expect(coordinator.canceledIds, isEmpty);
      expect((await dbHelper.getById(note.id))?.title, note.title);
    });

    test('editor update keeps saved note and surfaces later alarm failure',
        () async {
      final note = (await cubit.createNote(
        title: 'Caller',
        contactId: 'manager',
        contactName: 'Caller',
        alarmTime: DateTime.now().add(const Duration(hours: 2)),
      ))!;
      final cancellation = coordinator.cancellation = Completer<void>();
      coordinator.shouldFailCancel = true;
      final reportedFailure =
          cubit.stream.firstWhere((state) => state is NoteError);
      final updated = note.copyWith(title: 'Changed caller');

      expect(await cubit.updateNote(updated, waitForAlarmSync: false), isTrue);
      cancellation.complete();
      await reportedFailure;

      final saved = await dbHelper.getById(note.id);
      expect(saved?.title, updated.title);
      expect(saved?.alarmSyncState, AlarmSyncState.error);
      expect(saved?.alarmSyncError, contains('cancel failed'));
      expect(coordinator.scheduledIds, [note.id]);
    });

    test('same-note delete waits for the acknowledged edit alarm work',
        () async {
      final note = (await cubit.createNote(
        title: 'Caller',
        contactId: 'manager',
        contactName: 'Caller',
        alarmTime: DateTime.now().add(const Duration(hours: 2)),
      ))!;
      final cancellation = coordinator.cancellation = Completer<void>();
      await cubit.updateNote(note.copyWith(title: 'Saved caller'),
          waitForAlarmSync: false);
      final deletion = cubit.deleteNotePermanently(note.id);

      expect((await dbHelper.getById(note.id))?.alarmSyncState,
          AlarmSyncState.pending);
      cancellation.complete();
      expect(await deletion, isTrue);
      expect(coordinator.canceledIds, [note.id, note.id]);
      expect(await dbHelper.getById(note.id), isNull);
      expect(cubit.notes, isEmpty);
    });

    test('delete stays pending until cancellation and persists a failure',
        () async {
      final note = (await cubit.createNote(
        title: 'Caller',
        contactId: 'manager',
        contactName: 'Caller',
        alarmTime: DateTime.now().add(const Duration(hours: 2)),
      ))!;
      final cancellation = coordinator.cancellation = Completer<void>();
      coordinator.shouldFailCancel = true;
      final pending = cubit.stream.firstWhere(
        (state) => state is NoteLoaded && cubit.activeNotes.isEmpty,
      );
      final deletion = cubit.deleteNotePermanently(note.id);
      await pending;
      expect((await dbHelper.getById(note.id))?.alarmSyncState,
          AlarmSyncState.pendingDelete);

      cancellation.complete();
      expect(await deletion, isFalse);
      expect(cubit.activeNotes.single.id, note.id);
      expect((await dbHelper.getById(note.id))?.alarmSyncError,
          contains('cancel failed'));
    });

    test('deleteNote cancels alarm and removes note from store', () async {
      final futureTime = DateTime.now().add(const Duration(hours: 2));
      final note = await cubit.createNote(
        title: 'Silinecek',
        contactId: 'assistant',
        contactName: 'Asistan',
        alarmTime: futureTime,
      );

      final deleted = await cubit.deleteNote(note!.id);
      expect(deleted, isTrue);
      expect(cubit.notes, isEmpty);
    });

    test('updateHomeWidget hydrates notes from db before initial sync',
        () async {
      final seeded = NoteModel(
        id: 'seeded-widget-note',
        title: 'Widget Notu',
        textContent: 'İçerik',
        contactId: 'assistant',
        contactName: 'Asistan',
        alarmTime: DateTime.now().add(const Duration(hours: 3)),
        alarmId: 12345,
      );
      await dbHelper.insert(seeded);

      final freshWidgetHelper = _NoOpHomeWidgetSyncHelper();
      final freshCubit = NoteCubit(
        dbHelper: dbHelper,
        alarmCoordinator: coordinator,
        widgetSyncHelper: freshWidgetHelper,
      );
      addTearDown(freshCubit.close);

      await freshCubit.updateHomeWidget(null, true);
      expect(freshWidgetHelper.lastSyncedNotes, isNotNull);
      expect(freshWidgetHelper.lastSyncedNotes!.map((n) => n.id),
          contains(seeded.id));
    });

    test(
        'updateNoteColorPalette updates single note color independently without touching alarms',
        () async {
      final futureTime = DateTime.now().add(const Duration(hours: 2));
      final first = await cubit.createNote(
        title: 'Birinci Not',
        contactId: 'assistant',
        contactName: 'Asistan',
        alarmTime: futureTime,
      );
      final second = await cubit.createNote(
        title: 'İkinci Not',
        contactId: 'doctor',
        contactName: 'Doktor',
        alarmTime: futureTime.add(const Duration(hours: 1)),
        colorPalette: 'ocean',
      );
      final schedulesBefore = coordinator.scheduledIds.length;
      final cancelsBefore = coordinator.canceledIds.length;

      final ok = await cubit.updateNoteColorPalette(first!.id, 'amber');
      expect(ok, isTrue);
      expect(
        cubit.notes.firstWhere((n) => n.id == first.id).colorPalette,
        'amber',
      );
      expect(
        cubit.notes.firstWhere((n) => n.id == second!.id).colorPalette,
        'ocean',
      );
      expect(coordinator.scheduledIds.length, schedulesBefore);
      expect(coordinator.canceledIds.length, cancelsBefore);

      // Clearing back to default (null) works cleanly
      final cleared = await cubit.updateNoteColorPalette(first.id, null);
      expect(cleared, isTrue);
      expect(
        cubit.notes.firstWhere((n) => n.id == first.id).colorPalette,
        isNull,
      );
    });
  });

  group('Localization JSON parity (tr, en)', () {
    Set<String> flattenKeys(Map<String, dynamic> map, [String prefix = '']) {
      final result = <String>{};
      for (final entry in map.entries) {
        final key = prefix.isEmpty ? entry.key : '$prefix.${entry.key}';
        if (entry.value is Map<String, dynamic>) {
          result.addAll(
            flattenKeys(entry.value as Map<String, dynamic>, key),
          );
        } else {
          result.add(key);
        }
      }
      return result;
    }

    test('tr.json and en.json have 100% identical key sets', () {
      final trMap = jsonDecode(
        File('assets/translations/tr.json').readAsStringSync(),
      ) as Map<String, dynamic>;
      final enMap = jsonDecode(
        File('assets/translations/en.json').readAsStringSync(),
      ) as Map<String, dynamic>;
      final trKeys = flattenKeys(trMap);
      final enKeys = flattenKeys(enMap);

      expect(enKeys.difference(trKeys), isEmpty);
      expect(trKeys.difference(enKeys), isEmpty);
    });
  });
}
