import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:clock_analog/model/note_model.dart';
import 'package:clock_analog/services/alarm_coordinator.dart';
import 'package:clock_analog/services/home_widget_sync_helper.dart';
import 'package:clock_analog/services/keep_import_service.dart';
import 'package:clock_analog/view_model/database_helper/note_db_helper.dart';
import 'package:flutter_test/flutter_test.dart';

class _InMemoryNoteDb extends NoteDbHelper {
  _InMemoryNoteDb() : super.forTesting();

  final Map<String, NoteModel> store = {};

  @override
  Future<List<NoteModel>> getAll() async => store.values.toList();

  @override
  Future<NoteModel?> getById(String id) async => store[id];

  @override
  Future<NoteModel> insert(NoteModel note) async {
    store[note.id] = note;
    return note;
  }

  @override
  Future<int> update(NoteModel note) async {
    store[note.id] = note;
    return 1;
  }

  @override
  Future<int> updateAlarmState(NoteModel note) => update(note);
}

class _RecordingAlarmCoordinator extends AlarmCoordinator {
  final scheduled = <NoteModel>[];

  @override
  Future<AlarmCommandResult<DateTime>> scheduleTrackedNote(
    NoteModel note, {
    DateTime? now,
    bool replaceExisting = true,
  }) async {
    scheduled.add(note);
    return AlarmCommandResult(value: note.alarmTime);
  }
}

Uint8List _buildZipBytes(Map<String, List<int>> files) {
  final archive = Archive();
  for (final entry in files.entries) {
    archive.addFile(ArchiveFile(entry.key, entry.value.length, entry.value));
  }
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

void main() {
  late _InMemoryNoteDb db;
  late Directory tempMediaDir;
  late KeepImportService service;

  setUp(() async {
    db = _InMemoryNoteDb();
    tempMediaDir = await Directory.systemTemp.createTemp('keep_import_test_');
    service = KeepImportService(
      database: db,
      mediaDirectoryProvider: () async => tempMediaDir,
    );
  });

  tearDown(() async {
    if (await tempMediaDir.exists()) {
      await tempMediaDir.delete(recursive: true);
    }
  });

  group('KeepImportService ZIP & JSON import', () {
    test('a shared reminder minute preserves both notes and one call',
        () async {
      final time =
          DateTime.now().add(const Duration(days: 1)).toIso8601String();
      final alarms = _RecordingAlarmCoordinator();
      service = KeepImportService(database: db, alarmCoordinator: alarms);
      final result = await service.importJsonBytes(utf8.encode(jsonEncode([
        for (final name in ['A', 'B'])
          {'title': name, 'textContent': name, 'reminderTime': time},
      ])));
      expect(result.added, 2);
      expect(result.notificationFallbacks, 1);
      expect(alarms.scheduled.map((n) => n.deliveryMode),
          [NoteDeliveryMode.call, NoteDeliveryMode.notification]);
    });

    test('only explicit future reminders are scheduled', () async {
      final now = DateTime.now();
      final yesterday = now.subtract(const Duration(days: 1));
      final tomorrow = now.add(const Duration(days: 1));
      final futureDateOnly = tomorrow.toIso8601String().split('T').first;
      final alarms = _RecordingAlarmCoordinator();
      service = KeepImportService(database: db, alarmCoordinator: alarms);

      final result = await service.importJsonBytes(utf8.encode(jsonEncode([
        {
          'title': 'No alarm',
          'textContent': 'Tomorrow at 10',
          'userEditedTimestampUsec': tomorrow.microsecondsSinceEpoch,
        },
        {
          'title': 'Date only',
          'textContent': 'Review',
          'reminderTime': futureDateOnly,
        },
        {
          'title': 'Elapsed alarm',
          'textContent': 'Past reminder',
          'reminderTimestampUsec': yesterday.microsecondsSinceEpoch,
        },
        {
          'title': 'Future alarm',
          'textContent': 'Upcoming reminder',
          'reminderTime': tomorrow.toIso8601String(),
        },
      ])));

      expect(result.added, 4);
      expect(alarms.scheduled.single.title, 'Future alarm');
      expect(alarms.scheduled.single.alarmSyncState, AlarmSyncState.pending);
      expect(alarms.scheduled.single.alarmTime, tomorrow);
      final notes = {for (final note in db.store.values) note.title: note};
      expect(notes['Elapsed alarm']!.alarmTime, yesterday);
      expect(notes['Future alarm']!.alarmSyncState, AlarmSyncState.ready);
      expect(notes['No alarm']!.textContent, 'Tomorrow at 10');
      for (final title in ['No alarm', 'Date only', 'Elapsed alarm']) {
        final note = notes[title]!;
        expect(note.isEnabled, isFalse);
        expect(HomeWidgetSyncHelper.effectiveAlarmTime(note, DateTime.now()),
            isNull);
      }
    });

    test('imports Takeout ZIP with text, checklist, labels, links, and media',
        () async {
      final keepNoteJson = utf8.encode(
        jsonEncode({
          'title': 'Alışveriş ve Plan',
          'textContent': 'Akşam markete uğra',
          'listContent': [
            {'text': 'Süt', 'isChecked': false},
            {'text': 'Ekmek', 'isChecked': true},
          ],
          'labels': [
            {'name': 'Ev İşleri'},
            {'name': 'Acil'},
          ],
          'annotations': [
            {
              'url': 'https://example.com/liste',
              'source': 'WEBLINK',
              'title': 'Liste',
            },
            {
              'url': 'javascript:alert(1)',
              'source': 'WEBLINK',
            },
          ],
          'attachments': [
            {'filePath': 'photo_1.jpeg', 'mimetype': 'image/jpeg'},
            {'filePath': '../../voice_memo.m4a', 'mimetype': 'audio/mp4'},
          ],
          'isPinned': true,
          'isArchived': false,
          'isTrashed': false,
          'createdTimestampUsec': 1700000000000000,
          'userEditedTimestampUsec': 1700003600000000,
        }),
      );

      final trashedJson = utf8.encode(
        jsonEncode({
          'title': 'Çöp Notu',
          'textContent': 'Silinmiş',
          'isTrashed': true,
          'createdTimestampUsec': 1700001000000000,
          'userEditedTimestampUsec': 1700001000000000,
        }),
      );

      final nonKeepMetadata = utf8.encode(
        jsonEncode({'archive_browser': 'Takeout metadata'}),
      );

      final zipBytes = _buildZipBytes({
        'Takeout/Keep/alisveris.json': keepNoteJson,
        // Keep Takeout often uses .jpg on disk while JSON says .jpeg
        'Takeout/Keep/photo_1.jpg': [0xFF, 0xD8, 0xFF, 0xD9],
        'Takeout/Keep/voice_memo.m4a': [0x00, 0x00, 0x00, 0x18],
        'Takeout/Keep/trashed.json': trashedJson,
        'Takeout/archive_browser.json': nonKeepMetadata,
      });

      final result = await service.importZipBytes(zipBytes);

      expect(result.added, 1);
      expect(result.updated, 0);
      expect(result.trashedSkipped, 1);
      expect(result.attachedMedia, 2);
      expect(result.missingMedia, 0);

      final note = db.store['keep_1700000000000000'];
      expect(note, isNotNull);
      expect(note!.title, 'Alışveriş ve Plan');
      expect(note.contactName, 'Alışveriş ve Plan');
      expect(note.isEnabled, isFalse);
      expect(note.isPinned, isTrue);
      expect(note.textContent, contains('Akşam markete uğra'));
      expect(note.textContent, contains('☐ Süt'));
      expect(note.textContent, contains('☑ Ekmek'));
      expect(note.textContent, contains('#Ev_İşleri #Acil'));
      expect(note.links, ['https://example.com/liste']);
      expect(note.imagePaths, hasLength(1));
      expect(File(note.imagePaths!.first).existsSync(), isTrue);
      expect(note.audioFilePath, isNotNull);
      expect(File(note.audioFilePath!).existsSync(), isTrue);
      // Verify ZIP-slip sanitization kept file strictly inside tempMediaDir
      expect(
        note.audioFilePath!.startsWith(tempMediaDir.path),
        isTrue,
      );
    });

    test('respects includeArchived flag (true imports, false skips)', () async {
      final archivedJson = Uint8List.fromList(
        utf8.encode(
          jsonEncode({
            'title': 'Arşivli Not',
            'textContent': 'Eski bilgi',
            'isArchived': true,
            'isTrashed': false,
            'createdTimestampUsec': 1700010000000000,
            'userEditedTimestampUsec': 1700010000000000,
          }),
        ),
      );

      final skippedResult = await service.importJsonBytes(
        archivedJson,
        includeArchived: false,
      );
      expect(skippedResult.added, 0);
      expect(skippedResult.archivedSkipped, 1);
      expect(db.store, isEmpty);

      final includedResult = await service.importJsonBytes(
        archivedJson,
        includeArchived: true,
      );
      expect(includedResult.added, 1);
      expect(includedResult.archivedSkipped, 0);
      expect(db.store, hasLength(1));
    });

    test(
        'deduplicates re-imports and preserves user alarm settings on newer edit',
        () async {
      final v1Bytes = Uint8List.fromList(
        utf8.encode(
          jsonEncode({
            'title': 'İlaç Listesi',
            'textContent': 'Sabah 1 adet',
            'createdTimestampUsec': 1700020000000000,
            'userEditedTimestampUsec': 1700020000000000,
          }),
        ),
      );

      final first = await service.importJsonBytes(v1Bytes);
      expect(first.added, 1);

      // Re-importing same version skips it
      final duplicate = await service.importJsonBytes(v1Bytes);
      expect(duplicate.added, 0);
      expect(duplicate.updated, 0);
      expect(duplicate.skipped, 1);

      // User sets an active alarm on the imported note
      final customAlarmTime = DateTime(2027, 5, 10, 9, 30);
      final imported = db.store['keep_1700020000000000']!;
      db.store[imported.id] = imported.copyWith(
        isEnabled: true,
        alarmTime: customAlarmTime,
        deliveryMode: NoteDeliveryMode.notification,
        repeatDays: const [-2],
        monthlyDay: 31,
        ringtonePath: 'assets/audio/custom.mp3',
      );

      // Newer Keep export updates content without erasing user alarm config
      final v2Bytes = Uint8List.fromList(
        utf8.encode(
          jsonEncode({
            'title': 'İlaç Listesi',
            'textContent': 'Sabah ve akşam 1 adet',
            'createdTimestampUsec': 1700020000000000,
            'userEditedTimestampUsec': 1700025000000000,
          }),
        ),
      );

      final second = await service.importJsonBytes(v2Bytes);
      expect(second.updated, 1);

      final updated = db.store['keep_1700020000000000']!;
      expect(updated.textContent, 'Sabah ve akşam 1 adet');
      expect(updated.isEnabled, isTrue);
      expect(updated.alarmTime, customAlarmTime);
      expect(updated.deliveryMode, NoteDeliveryMode.notification);
      expect(updated.repeatDays, [-2]);
      expect(updated.monthlyDay, 31);
      expect(updated.ringtonePath, 'assets/audio/custom.mp3');
      expect(updated.alarmId, imported.alarmId);
    });

    test('supports JSON array of multiple Keep notes and fallback titles',
        () async {
      final arrayBytes = Uint8List.fromList(
        utf8.encode(
          jsonEncode([
            {
              'title': '',
              'textContent': 'Başlıksız ilk satır\nİkinci satır',
              'createdTimestampUsec': 1700030000000000,
            },
            {
              'title': '',
              'listContent': [
                {'text': 'Pasaport yenile', 'isChecked': false},
              ],
              'createdTimestampUsec': 1700031000000000,
            },
          ]),
        ),
      );

      final result = await service.importFiles([
        KeepImportInputFile(name: 'keep_notes.json', bytes: arrayBytes),
      ]);

      expect(result.added, 2);
      expect(db.store['keep_1700030000000000']!.title, 'Başlıksız ilk satır');
      expect(db.store['keep_1700031000000000']!.title, 'Pasaport yenile');
    });

    test(
      'extracts HTML-only Keep text, JPEG/JPG stem fallback, and 2nd audio clip into voiceNotePath',
      () async {
        final htmlKeepJson = utf8.encode(
          jsonEncode({
            'title': '',
            'textContentHtml':
                '<p>Doktor <b>Randevusu</b></p><p>Saat 14:00 &amp; rapor</p>',
            'isArchived': true,
            'isTrashed': false,
            'createdTimestampUsec': 1700040000000000,
            'userEditedTimestampUsec': 1700040000000000,
            'attachments': [
              {'filePath': 'scan_01.jpeg', 'mimetype': 'image/jpeg'},
              {'filePath': 'clip_1.m4a', 'mimetype': 'audio/mp4'},
              {'filePath': 'clip_2.amr', 'mimetype': 'audio/amr'},
            ],
          }),
        );

        final zipBytes = _buildZipBytes({
          'Takeout/Keep/html_note.json': htmlKeepJson,
          // Keep Takeout often saves .jpg on disk while JSON says .jpeg
          'Takeout/Keep/scan_01.jpg': [0xFF, 0xD8, 0xFF, 0xD9],
          'Takeout/Keep/clip_1.m4a': [0x00, 0x00, 0x00, 0x18],
          'Takeout/Keep/clip_2.amr': [0x23, 0x21, 0x41, 0x4D, 0x52],
        });

        final result = await service.importZipBytes(zipBytes);
        expect(result.added, 1);
        expect(result.attachedMedia, 3);
        expect(result.missingMedia, 0);

        final note = db.store['keep_1700040000000000']!;
        expect(note.title, 'Doktor Randevusu');
        expect(note.textContent, 'Doktor Randevusu\nSaat 14:00 & rapor');
        expect(note.imagePaths, hasLength(1));
        expect(note.audioFilePath, isNotNull);
        expect(note.voiceNotePath, isNotNull);
      },
    );

    test('rejects invalid ZIP, non-Keep JSON, and NoteCaller plain backup JSON',
        () async {
      await expectLater(
        () => service.importZipBytes(Uint8List.fromList([1, 2, 3, 4])),
        throwsFormatException,
      );

      final noteCallerPlainBackup = Uint8List.fromList(
        utf8.encode(
          jsonEncode({
            'exportType': 'plain_notes_without_media',
            'notes': [
              {'id': 'n1', 'title': 'App note', 'alarmId': 42},
            ],
          }),
        ),
      );

      await expectLater(
        () => service.importJsonBytes(noteCallerPlainBackup),
        throwsFormatException,
      );
    });
  });
}
