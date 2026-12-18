import 'dart:convert';
import 'dart:io';

import 'package:clock_analog/core/performance_trace.dart';
import 'package:clock_analog/model/note_model.dart';
import 'package:clock_analog/services/alarm_coordinator.dart';
import 'package:clock_analog/services/alarm_minute_conflict.dart';
import 'package:clock_analog/services/backup_cipher_service.dart';
import 'package:clock_analog/services/backup_limits.dart';
import 'package:clock_analog/utils/imported_alarm_time.dart';
import 'package:clock_analog/utils/repeat_utils.dart';
import 'package:clock_analog/view_model/database_helper/note_db_helper.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

const _plainExport = 'plain_notes_without_media';
const _encryptedExport = 'encrypted_full_backup';
const _mediaFields = [
  'voiceNotePath',
  'audioFilePath',
  'contactImagePath',
  'notificationAvatarPath',
  'ringtonePath',
  'imagePaths',
  'videoPaths',
];

class PortableBackupService {
  PortableBackupService({
    NoteDbHelper? database,
    AlarmCoordinator? alarmCoordinator,
    Future<Directory> Function()? supportDirectoryProvider,
  })  : _database = database ?? NoteDbHelper(),
        _alarmCoordinator = alarmCoordinator ?? const AlarmCoordinator(),
        _supportDirectoryProvider =
            supportDirectoryProvider ?? getApplicationSupportDirectory;

  static const extension = 'notecaller-backup';
  static const plainJsonExtension = 'json';
  static const maxEncryptedPayloadBytes = BackupLimits.maxPlaintextBytes;

  final NoteDbHelper _database;
  final AlarmCoordinator _alarmCoordinator;
  final Future<Directory> Function() _supportDirectoryProvider;
  final BackupCipherService _cipher = BackupCipherService();

  Future<Uint8List> createEncryptedBackup(String password) async {
    if (password.length < 8) {
      throw ArgumentError('Yedek parolası en az 8 karakter olmalıdır.');
    }
    final span = PerformanceTrace.start('backup_encrypt_local');
    try {
      final plaintext = await _createPayload(includeMedia: true);
      return await _cipher.encrypt(plaintext, password);
    } finally {
      span.end();
    }
  }

  Future<RestoreResult> restoreEncryptedBackup(
    Uint8List encryptedBytes,
    String password,
  ) async {
    final span = PerformanceTrace.start('backup_restore_merge');
    try {
      final plaintext = await _cipher.decrypt(encryptedBytes, password);
      final payload = await compute(_parsePayload, (plaintext, false));
      return await _mergePayload(payload);
    } finally {
      span.end();
    }
  }

  Future<Uint8List> createPlainJsonExport() =>
      _createPayload(includeMedia: false);

  Future<RestoreResult> restorePlainJson(Uint8List jsonBytes) async {
    if (jsonBytes.length > BackupLimits.maxPlainJsonBytes) {
      throw const BackupTooLargeException();
    }
    final payload = await compute(_parsePayload, (jsonBytes, true));
    return _mergePayload(payload);
  }

  Future<Uint8List> _createPayload({required bool includeMedia}) async {
    final notes = await _database.getAll();
    if (notes.length > BackupLimits.maxNotes) {
      throw const BackupTooLargeException();
    }
    return compute(_createBackupPayload, (notes, includeMedia));
  }

  Future<RestoreResult> _mergePayload(_BackupPayload payload) async {
    final candidates = <(NoteModel, NoteModel?)>[];
    var skipped = 0;
    for (final note in payload.notes) {
      final existing = await _database.getById(note.id);
      if (existing != null && !note.updatedAt.isAfter(existing.updatedAt)) {
        skipped++;
        continue;
      }
      candidates.add((note, existing));
    }

    final referencedPaths = candidates
        .expand((entry) => _pathsFor(entry.$1))
        .whereType<String>()
        .where((path) => path.isNotEmpty && !_isBundledAsset(path))
        .toSet();
    final rewrittenPaths = await _restoreMedia(payload.media, referencedPaths);

    var added = 0;
    var updated = 0;
    var notificationFallbacks = 0;
    final schedules = {
      for (final note in await _database.getAll()) note.id: note
    };
    for (final (note, existing) in candidates) {
      final now = DateTime.now();
      final parsed = _rewritePaths(note, rewrittenPaths).copyWith(
        clearSnoozeUntil: true,
        clearSnoozeAlarmId: true,
      );
      final hasFutureOccurrence = RepeatUtils.nextOccurrence(
            parsed.alarmTime,
            parsed.repeatDays,
            now: now,
            monthlyDay: parsed.monthlyDay,
          ) !=
          null;
      final shouldSchedule = parsed.isEnabled && hasFutureOccurrence;
      final conflict = shouldSchedule &&
          hasAlarmMinuteConflict(parsed, schedules.values, now: now);
      if (conflict) notificationFallbacks++;
      final shouldSync = shouldSchedule || existing != null;
      final restored = parsed.copyWith(
        deliveryMode:
            conflict ? NoteDeliveryMode.notification : parsed.deliveryMode,
        isEnabled: shouldSchedule,
        alarmId: existing?.alarmId ?? await _newAlarmId(),
        alarmSyncState:
            shouldSync ? AlarmSyncState.pending : AlarmSyncState.ready,
        alarmSyncUpdatedAt: now,
        clearAlarmSyncError: true,
      );
      if (existing == null) {
        await _database.insert(restored);
        added++;
      } else {
        await _database.update(restored);
        updated++;
      }

      schedules[restored.id] = restored;
      if (shouldSync) {
        try {
          if (existing != null) {
            await _alarmCoordinator.cancelNote(existing);
          }
          if (shouldSchedule) {
            final operation = await _alarmCoordinator.scheduleTrackedNote(
              restored,
              replaceExisting: false,
            );
            await operation.deferredWork?.call();
          }
          await _database.updateAlarmState(
            restored.copyWith(
              alarmSyncState: AlarmSyncState.ready,
              alarmSyncUpdatedAt: DateTime.now(),
              clearAlarmSyncError: true,
            ),
          );
        } catch (error) {
          await _database.updateAlarmState(
            restored.copyWith(
              alarmSyncState: AlarmSyncState.error,
              alarmSyncUpdatedAt: DateTime.now(),
              alarmSyncError: error.toString(),
            ),
          );
        }
      }
    }
    return RestoreResult(
      notificationFallbacks: notificationFallbacks,
      added: added,
      updated: updated,
      skipped: skipped,
      missingMedia: referencedPaths.length - rewrittenPaths.length,
    );
  }

  Future<Map<String, String>> _restoreMedia(
    Map<String, Uint8List> media,
    Set<String> referencedPaths,
  ) async {
    final paths = <String, String>{};
    final available = referencedPaths.where(media.containsKey);
    if (available.isEmpty) return paths;

    final restoreDir = Directory(p.join(
      (await _supportDirectoryProvider()).path,
      'restored_media',
    ));
    await restoreDir.create(recursive: true);
    for (final original in available) {
      final basename =
          p.posix.basename(original.replaceAll('\\', '/')).replaceAll(
                RegExp(r'[^A-Za-z0-9._-]'),
                '_',
              );
      final suffix = basename.length > 150
          ? basename.substring(basename.length - 150)
          : basename;
      final output =
          File(p.join(restoreDir.path, '${const Uuid().v4()}_$suffix'));
      try {
        await output.writeAsBytes(media[original]!, flush: true);
        paths[original] = output.path;
      } on FileSystemException {
        try {
          await output.delete();
        } on FileSystemException {
          // A failed media write may have left no file to remove.
        }
      }
    }
    return paths;
  }

  @visibleForTesting
  static void enforceEncryptedPayloadSize(int payloadBytes) {
    if (payloadBytes > maxEncryptedPayloadBytes) {
      throw const BackupTooLargeException();
    }
  }

  @visibleForTesting
  static void redactMediaFromPlainExport(Map<String, dynamic> map) {
    for (final key in _mediaFields) {
      map[key] = null;
    }
  }

  Future<int> _newAlarmId() async {
    var id = const Uuid().v4().hashCode & 0x7fffffff;
    while (await _database.getByAlarmId(id) != null) {
      id = (id + 1) & 0x7fffffff;
    }
    return id;
  }
}

class RestoreResult {
  final int notificationFallbacks;
  const RestoreResult({
    this.notificationFallbacks = 0,
    required this.added,
    required this.updated,
    required this.skipped,
    required this.missingMedia,
  });

  final int added;
  final int updated;
  final int skipped;
  final int missingMedia;
}

class BackupTooLargeException implements Exception {
  const BackupTooLargeException();

  @override
  String toString() => 'Bu sürümde şifreli yedek en fazla 50 MB olabilir. '
      'Büyük video veya ses dosyalarını azaltarak tekrar deneyin.';
}

class _BackupPayload {
  const _BackupPayload(this.notes, this.media);

  final List<NoteModel> notes;
  final Map<String, Uint8List> media;
}

Future<Uint8List> _createBackupPayload((List<NoteModel>, bool) input) async {
  final (notes, includeMedia) = input;
  final media = <String, String>{};
  final checkedPaths = <String>{};
  var missingMedia = 0;
  var encodedMediaBytes = 0;
  var mediaBytes = 0;

  if (includeMedia) {
    for (final note in notes) {
      for (final path in _pathsFor(note).whereType<String>()) {
        if (path.isEmpty || _isBundledAsset(path) || !checkedPaths.add(path)) {
          continue;
        }
        final file = File(path);
        if (!await file.exists()) {
          missingMedia++;
          continue;
        }
        final size = await file.length();
        if (size > BackupLimits.maxMediaEntryBytes ||
            media.length >= BackupLimits.maxMediaEntries ||
            mediaBytes + size > BackupLimits.maxMediaBytes) {
          throw const BackupTooLargeException();
        }
        mediaBytes += size;
        encodedMediaBytes += ((size + 2) ~/ 3) * 4;
        PortableBackupService.enforceEncryptedPayloadSize(encodedMediaBytes);

        final handle = await file.open();
        try {
          final bytes = await handle.read(size + 1);
          if (bytes.length != size) {
            throw const FileSystemException(
                'Backup media changed while reading');
          }
          media[path] = base64Encode(bytes);
        } finally {
          await handle.close();
        }
      }
    }
  }

  final serializedNotes = notes.map((note) {
    final row = note.toMap();
    if (!includeMedia) PortableBackupService.redactMediaFromPlainExport(row);
    return row;
  }).toList(growable: false);
  final bytes = utf8.encode(jsonEncode({
    'exportType': includeMedia ? _encryptedExport : _plainExport,
    'manifest': {
      'version': 1,
      'createdAtUtc': DateTime.now().toUtc().toIso8601String(),
      'sourceDbVersion': NoteDbHelper.schemaVersion,
      'notesCount': notes.length,
      'mediaCount': media.length,
      'missingMedia': missingMedia,
    },
    'notes': serializedNotes,
    'media': media,
  }));
  PortableBackupService.enforceEncryptedPayloadSize(bytes.length);
  return bytes;
}

_BackupPayload _parsePayload((Uint8List, bool) input) {
  final (bytes, plain) = input;
  final Object? payload;
  try {
    payload = jsonDecode(utf8.decode(bytes));
  } on FormatException {
    throw const FormatException('Yedek içeriği geçersiz.');
  }
  if (payload is! Map<String, dynamic> ||
      payload['exportType'] != (plain ? _plainExport : _encryptedExport)) {
    throw const FormatException('Desteklenmeyen yedek içeriği.');
  }
  final manifest = payload['manifest'];
  final rawNotes = payload['notes'];
  final rawMedia = payload['media'];
  if (rawNotes is! List ||
      rawMedia is! Map<String, dynamic> ||
      (plain && rawMedia.isNotEmpty)) {
    throw const FormatException('Yedek içeriği geçersiz.');
  }
  if (rawNotes.length > BackupLimits.maxNotes ||
      rawMedia.length > BackupLimits.maxMediaEntries) {
    throw const BackupTooLargeException();
  }
  if (manifest is! Map<String, dynamic> ||
      manifest['version'] is! int ||
      manifest['version'] != 1 ||
      manifest['notesCount'] is! int ||
      manifest['notesCount'] != rawNotes.length ||
      manifest['mediaCount'] is! int ||
      manifest['mediaCount'] != rawMedia.length) {
    throw const FormatException('Yedek manifesti geçersiz.');
  }

  final notes = <NoteModel>[];
  final ids = <String>{};
  for (final row in rawNotes) {
    if (row is! Map<String, dynamic> ||
        (plain && _mediaFields.any((key) => row[key] != null))) {
      throw const FormatException('Yedek notu geçersiz.');
    }
    final note = _parseBackupNote(row);
    if (!ids.add(note.id)) {
      throw const FormatException('Yedek not kimliği yineleniyor.');
    }
    notes.add(note);
  }

  // Preflight all decoded sizes before allocating any media buffers.
  var totalMediaBytes = 0;
  for (final entry in rawMedia.entries) {
    final encoded = entry.value;
    if (entry.key.isEmpty || encoded is! String) {
      throw const FormatException('Yedek medyası geçersiz.');
    }
    final size = BackupLimits.decodedBase64Length(encoded);
    if (size > BackupLimits.maxMediaEntryBytes ||
        totalMediaBytes + size > BackupLimits.maxMediaBytes) {
      throw const BackupTooLargeException();
    }
    totalMediaBytes += size;
  }

  final media = <String, Uint8List>{};
  for (final entry in rawMedia.entries) {
    final encoded = entry.value as String;
    try {
      final decoded = base64Decode(encoded);
      if (decoded.length != BackupLimits.decodedBase64Length(encoded)) {
        throw const FormatException();
      }
      media[entry.key] = decoded;
    } on FormatException {
      throw const FormatException('Yedek medyası geçersiz.');
    }
  }
  return _BackupPayload(notes, media);
}

NoteModel _parseBackupNote(Map<String, dynamic> row) {
  try {
    final alarmTime = parseImportedAlarmTime(row['alarmTime'] as String?);
    final updatedAt = DateTime.parse(row['updatedAt'] as String);
    final now = DateTime.now();
    final noteTimestamp = updatedAt.isAfter(now) ? now : updatedAt;
    final note = NoteModel.fromMap({
      ...row,
      'alarmTime': (alarmTime ?? noteTimestamp).toIso8601String(),
    });
    final pinned = row['isPinned'];
    final enabled = row['isEnabled'];
    final monthlyDay = row['monthlyDay'];
    final delivery = row['deliveryMode'];
    final syncState = row['alarmSyncState'];
    if (note.id.trim().isEmpty ||
        note.contactId.trim().isEmpty ||
        (enabled != 0 && enabled != 1) ||
        (pinned != null && pinned != 0 && pinned != 1) ||
        (delivery != null &&
            !NoteDeliveryMode.values.any((m) => m.name == delivery)) ||
        (monthlyDay != null &&
            (monthlyDay is! int || monthlyDay < 1 || monthlyDay > 31)) ||
        (syncState != null &&
            syncState != note.alarmSyncState.storageValue &&
            syncState != note.alarmSyncState.name) ||
        (row['alarmSyncUpdatedAt'] != null &&
            note.alarmSyncUpdatedAt == null) ||
        (row['snoozeUntil'] != null && note.snoozeUntil == null) ||
        (row['snoozeAlarmId'] != null && row['snoozeAlarmId'] is! int) ||
        (note.repeatDays
                ?.any((day) => day < RepeatUtils.monthlySentinel || day > 6) ??
            false)) {
      throw const FormatException();
    }
    return alarmTime == null
        ? note.copyWith(
            isEnabled: false,
            clearRepeatDays: true,
            clearMonthlyDay: true,
          )
        : note;
  } on FormatException {
    throw const FormatException('Yedek notu geçersiz.');
  } on TypeError {
    throw const FormatException('Yedek notu geçersiz.');
  }
}

Iterable<String?> _pathsFor(NoteModel note) sync* {
  yield* note.allVoiceNotePaths;
  yield note.audioFilePath;
  yield note.contactImagePath;
  yield note.notificationAvatarPath;
  yield note.ringtonePath;
  yield* note.imagePaths ?? const [];
  yield* note.videoPaths ?? const [];
}

final _assetPath =
    RegExp(r'^assets/(?:audio|images)/[A-Za-z0-9_-][A-Za-z0-9._-]*$');

bool _isBundledAsset(String path) => _assetPath.hasMatch(path);

NoteModel _rewritePaths(NoteModel note, Map<String, String> paths) {
  String? restored(String? path) =>
      path != null && _isBundledAsset(path) ? path : paths[path];

  final voices =
      note.allVoiceNotePaths.map(restored).whereType<String>().toList();
  final voice = voices.isEmpty ? null : voices.first;
  final audio = restored(note.audioFilePath);
  final contactImage = restored(note.contactImagePath);
  final avatar = restored(note.notificationAvatarPath);
  final ringtone = restored(note.ringtonePath);
  return note.copyWith(
    voiceNotePath: voice,
    voiceNotePaths: voices.skip(1).toList(),
    clearVoiceNotePath: voice == null,
    audioFilePath: audio,
    clearAudioFilePath: audio == null,
    contactImagePath: contactImage,
    clearContactImagePath: contactImage == null,
    notificationAvatarPath: avatar,
    clearNotificationAvatarPath: avatar == null,
    ringtonePath: ringtone,
    clearRingtonePath: ringtone == null,
    imagePaths: note.imagePaths?.map(restored).whereType<String>().toList(),
    videoPaths: note.videoPaths?.map(restored).whereType<String>().toList(),
  );
}
