import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:clock_analog/model/note_model.dart';
import 'package:clock_analog/services/alarm_coordinator.dart';
import 'package:clock_analog/services/backup_cipher_service.dart';
import 'package:clock_analog/services/backup_limits.dart';
import 'package:clock_analog/services/home_widget_sync_helper.dart';
import 'package:clock_analog/services/portable_backup_service.dart';
import 'package:clock_analog/view_model/database_helper/note_db_helper.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

const _password = 'backup-test-password';

class _BackupDatabase extends NoteDbHelper {
  _BackupDatabase() : super.forTesting();

  final notes = <String, NoteModel>{};
  int lookups = 0;
  int writes = 0;

  @override
  Future<List<NoteModel>> getAll() async => notes.values.toList();

  @override
  Future<NoteModel?> getById(String id) async {
    lookups++;
    return notes[id];
  }

  @override
  Future<NoteModel?> getByAlarmId(int alarmId) async => null;

  @override
  Future<NoteModel> insert(NoteModel note) async {
    writes++;
    notes[note.id] = note;
    return note;
  }

  @override
  Future<int> update(NoteModel note) async {
    writes++;
    notes[note.id] = note;
    return 1;
  }

  @override
  Future<int> updateAlarmState(NoteModel note) => update(note);
}

class _RecordingAlarmCoordinator extends AlarmCoordinator {
  final operations = <String>[];

  @override
  Future<void> cancelNote(NoteModel note) async {
    operations.add('cancel ${note.id}');
  }

  @override
  Future<AlarmCommandResult<DateTime>> scheduleTrackedNote(
    NoteModel note, {
    DateTime? now,
    bool replaceExisting = true,
  }) async {
    operations.add('schedule ${note.id}');
    return AlarmCommandResult(
      value: note.nextAlarmTime,
      deferredWork: note.isRepeating
          ? () async => operations.add('coverage ${note.id}')
          : null,
    );
  }
}

NoteModel _note(String id) => NoteModel(
      id: id,
      title: 'Saved note',
      textContent: 'Note text',
      contactId: 'assistant',
      contactName: 'Assistant',
      alarmTime: DateTime.utc(2025, 8, 1),
      alarmId: 123,
      isEnabled: false,
      links: ['https://example.com'],
      createdAt: DateTime.utc(2025, 7, 1),
      updatedAt: DateTime.utc(2025, 7, 2),
    );

Uint8List _payload(
  List<Object?> notes, {
  bool plain = true,
  Map<String, String> media = const {},
}) =>
    utf8.encode(jsonEncode({
      'exportType':
          plain ? 'plain_notes_without_media' : 'encrypted_full_backup',
      'manifest': {
        'version': 1,
        'notesCount': notes.length,
        'mediaCount': media.length,
      },
      'notes': notes,
      'media': media,
    }));

void main() {
  late Directory temporaryDirectory;
  late _BackupDatabase database;
  late PortableBackupService backup;
  late _RecordingAlarmCoordinator alarms;
  late int supportDirectoryRequests;

  setUp(() async {
    temporaryDirectory = await Directory.systemTemp.createTemp('backup_test_');
    database = _BackupDatabase();
    alarms = _RecordingAlarmCoordinator();
    supportDirectoryRequests = 0;
    backup = PortableBackupService(
      database: database,
      alarmCoordinator: alarms,
      supportDirectoryProvider: () async {
        supportDirectoryRequests++;
        return temporaryDirectory;
      },
    );
  });

  tearDown(() async {
    await temporaryDirectory.delete(recursive: true);
  });

  void expectNoRestoreSideEffects() {
    expect(database.lookups, 0);
    expect(database.writes, 0);
    expect(supportDirectoryRequests, 0);
    expect(temporaryDirectory.listSync(), isEmpty);
  }

  test('rejects a malformed later note before merging any note', () async {
    final valid = _note('valid').toMap();
    final invalid = _note('invalid').toMap()..['isEnabled'] = 2;
    await expectLater(
      backup.restorePlainJson(_payload([valid, invalid])),
      throwsA(isA<FormatException>()),
    );
    expectNoRestoreSideEffects();
  });

  test('rejects duplicate IDs before merging any note', () async {
    final duplicate = _note('duplicate').toMap();
    await expectLater(
      backup.restorePlainJson(_payload([duplicate, duplicate])),
      throwsA(isA<FormatException>()),
    );
    expectNoRestoreSideEffects();
  });

  test('rejects excessive note count before merging any note', () async {
    final notes = List<Object?>.filled(BackupLimits.maxNotes + 1, null);
    await expectLater(
      backup.restorePlainJson(_payload(notes)),
      throwsA(isA<BackupTooLargeException>()),
    );
    expectNoRestoreSideEffects();
  });

  test('rejects embedded media and attachment paths in plain JSON', () async {
    final note = _note('plain').toMap();
    await expectLater(
      backup.restorePlainJson(_payload([note], media: {'voice.aac': 'AA=='})),
      throwsA(isA<FormatException>()),
    );
    note['ringtonePath'] = '/private/device-file.mp3';
    await expectLater(
      backup.restorePlainJson(_payload([note])),
      throwsA(isA<FormatException>()),
    );
    expectNoRestoreSideEffects();
  });

  test('validates all encrypted media before any filesystem or DB writes',
      () async {
    final note = _note('with-media').toMap()
      ..['voiceNotePath'] = 'good.aac'
      ..['imagePaths'] = '["bad.jpg"]';
    final encrypted = await BackupCipherService().encrypt(
      _payload(
        [note],
        plain: false,
        media: {'good.aac': 'AA==', 'bad.jpg': '%%%%'},
      ),
      _password,
    );
    await expectLater(
      backup.restoreEncryptedBackup(encrypted, _password),
      throwsA(isA<FormatException>()),
    );
    expectNoRestoreSideEffects();
  });

  test('round-trips plain JSON without filesystem references', () async {
    final original = _note('plain').copyWith(
      voiceNotePath: '/private/voice.aac',
      contactImagePath: 'assets/images/asistant.png',
    );
    final source = _BackupDatabase()..notes[original.id] = original;
    final bytes =
        await PortableBackupService(database: source).createPlainJsonExport();
    final result = await backup.restorePlainJson(bytes);
    expect(result.added, 1);
    final restored = database.notes[original.id]!;
    expect(restored.textContent, original.textContent);
    expect(restored.links, original.links);
    expect(restored.voiceNotePath, isNull);
    expect(restored.contactImagePath, isNull);
    expect(supportDirectoryRequests, 0);
  });

  test('restores only enabled reminders with future occurrences', () async {
    final now = DateTime.now();
    final yesterday = now.subtract(const Duration(days: 1));
    final tomorrow = now.add(const Duration(days: 1));
    final elapsed = _note('elapsed').copyWith(
      alarmTime: yesterday,
      isEnabled: true,
    );
    database.notes[elapsed.id] = elapsed.copyWith(
      alarmTime: tomorrow,
      updatedAt: elapsed.updatedAt.subtract(const Duration(days: 1)),
    );
    final noAlarm = _note('undated').copyWith(
      isEnabled: true,
      repeatDays: const [-1],
      updatedAt: tomorrow,
    );
    final dateOnly = _note('date-only').copyWith(isEnabled: true);
    final future = _note('future').copyWith(
      alarmTime: tomorrow,
      isEnabled: true,
    );
    final repeating = _note('repeating').copyWith(
      alarmTime: yesterday,
      isEnabled: true,
      repeatDays: const [-1],
    );
    final result = await backup.restorePlainJson(_payload([
      elapsed.toMap(),
      noAlarm.toMap()..remove('alarmTime'),
      dateOnly.toMap()
        ..['alarmTime'] = tomorrow.toIso8601String().split('T')[0],
      future.toMap(),
      repeating.toMap(),
    ]));

    expect(result.added, 4);
    expect(result.updated, 1);
    expect(result.notificationFallbacks, 1);
    expect(database.notes['future']!.deliveryMode, NoteDeliveryMode.call);
    expect(database.notes['repeating']!.deliveryMode,
        NoteDeliveryMode.notification);
    expect(alarms.operations, [
      'cancel elapsed',
      'schedule future',
      'schedule repeating',
      'coverage repeating',
    ]);
    expect(database.notes['elapsed']!.alarmId, elapsed.alarmId);
    expect(database.notes['elapsed']!.alarmTime, yesterday);
    expect(database.notes['date-only']!.alarmTime, dateOnly.updatedAt);
    expect(database.notes['undated']!.isRepeating, isFalse);
    expect(database.notes['undated']!.updatedAt, noAlarm.updatedAt);
    expect(database.notes['future']!.alarmTime, tomorrow);
    expect(database.notes['repeating']!.repeatDays, repeating.repeatDays);
    for (final id in ['elapsed', 'date-only', 'undated']) {
      final restored = database.notes[id]!;
      expect(restored.isEnabled, isFalse);
      expect(
        HomeWidgetSyncHelper.effectiveAlarmTime(restored, DateTime.now()),
        isNull,
      );
    }
    for (final id in ['future', 'repeating']) {
      expect(database.notes[id]!.isEnabled, isTrue);
      expect(database.notes[id]!.alarmSyncState, AlarmSyncState.ready);
    }
  });

  test('round-trips encrypted media into private restore storage', () async {
    final voice = await File(p.join(temporaryDirectory.path, 'voice.aac'))
        .writeAsBytes([1, 2, 3]);
    final secondVoice =
        await File(p.join(temporaryDirectory.path, 'second.m4a'))
            .writeAsBytes([4, 5, 6]);
    final original = _note('encrypted').copyWith(
      voiceNotePaths: [secondVoice.path],
      isEnabled: true,
      voiceNotePath: voice.path,
      imagePaths: [p.join(temporaryDirectory.path, 'missing.png')],
      ringtonePath: 'assets/audio/tune.mp3',
    );
    final source = _BackupDatabase()..notes[original.id] = original;
    final bytes = await PortableBackupService(database: source)
        .createEncryptedBackup(_password);
    final result = await backup.restoreEncryptedBackup(bytes, _password);

    expect(result.added, 1);
    expect(result.missingMedia, 1);
    final restored = database.notes[original.id]!;
    expect(restored.textContent, original.textContent);
    expect(restored.isEnabled, isFalse);
    expect(alarms.operations, isEmpty);
    expect(restored.imagePaths, isEmpty);
    expect(restored.ringtonePath, original.ringtonePath);
    expect(
      p.dirname(restored.voiceNotePath!),
      p.join(temporaryDirectory.path, 'restored_media'),
    );
    expect(await File(restored.voiceNotePath!).readAsBytes(), [1, 2, 3]);
    expect(restored.allVoiceNotePaths, hasLength(2));
    expect(
        await File(restored.allVoiceNotePaths.last).readAsBytes(), [4, 5, 6]);
  });
}
