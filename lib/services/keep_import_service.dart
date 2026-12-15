import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:clock_analog/model/note_model.dart';
import 'package:clock_analog/model/template_contact.dart';
import 'package:clock_analog/services/alarm_coordinator.dart';
import 'package:clock_analog/services/alarm_minute_conflict.dart';
import 'package:clock_analog/utils/imported_alarm_time.dart';
import 'package:clock_analog/view_model/database_helper/note_db_helper.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

class KeepImportInputFile {
  final String name;
  final Uint8List bytes;

  const KeepImportInputFile({
    required this.name,
    required this.bytes,
  });
}

class KeepImportResult {
  final int notificationFallbacks;
  final int added;
  final int updated;
  final int skipped;
  final int trashedSkipped;
  final int archivedSkipped;
  final int attachedMedia;
  final int missingMedia;

  const KeepImportResult({
    this.notificationFallbacks = 0,
    required this.added,
    required this.updated,
    required this.skipped,
    required this.trashedSkipped,
    required this.archivedSkipped,
    required this.attachedMedia,
    required this.missingMedia,
  });

  int get importedTotal => added + updated;
}

class KeepImportTooLargeException implements Exception {
  final String message;

  const KeepImportTooLargeException(this.message);

  @override
  String toString() => message;
}

class KeepImportService {
  static final Uri takeoutKeepUri = Uri.parse(
    'https://takeout.google.com/settings/takeout/custom/keep',
  );

  static const int maxZipBytes = 100 * 1024 * 1024;
  static const int maxUncompressedBytes = 150 * 1024 * 1024;
  static const int maxZipEntries = 5000;
  static const int maxSingleJsonBytes = 5 * 1024 * 1024;
  static const int maxSingleMediaBytes = 25 * 1024 * 1024;

  static const Set<String> _imageExtensions = {
    '.jpg',
    '.jpeg',
    '.png',
    '.webp',
    '.gif',
    '.bmp',
  };
  static const Set<String> _audioExtensions = {
    '.mp3',
    '.m4a',
    '.aac',
    '.wav',
    '.ogg',
    '.3gp',
    '.amr',
    '.opus',
  };
  static const Set<String> _videoExtensions = {
    '.mp4',
    '.mov',
    '.mkv',
    '.webm',
  };

  final NoteDbHelper _database;
  final AlarmCoordinator _alarmCoordinator;
  final Future<Directory> Function() _mediaDirectoryProvider;

  KeepImportService({
    NoteDbHelper? database,
    AlarmCoordinator? alarmCoordinator,
    Future<Directory> Function()? mediaDirectoryProvider,
  })  : _database = database ?? NoteDbHelper(),
        _alarmCoordinator = alarmCoordinator ?? const AlarmCoordinator(),
        _mediaDirectoryProvider =
            mediaDirectoryProvider ?? _defaultMediaDirectory;

  static Future<Directory> _defaultMediaDirectory() async {
    final supportDir = await getApplicationSupportDirectory();
    return Directory(p.join(supportDir.path, 'keep_imports'));
  }

  Future<KeepImportResult> importFiles(
    List<KeepImportInputFile> files, {
    bool includeArchived = true,
    String fallbackTitle = 'Google Keep',
  }) async {
    if (files.isEmpty) {
      throw const FormatException('No Keep files selected.');
    }

    var added = 0;
    var updated = 0;
    var skipped = 0;
    var trashedSkipped = 0;
    var archivedSkipped = 0;
    var attachedMedia = 0;
    var missingMedia = 0;
    var recognizedNotes = 0;
    var notificationFallbacks = 0;

    for (final file in files) {
      final lower = file.name.toLowerCase();
      final _BatchStats stats;
      if (lower.endsWith('.zip') || _looksLikeZip(file.bytes)) {
        stats = await _importZipInternal(
          file.bytes,
          includeArchived: includeArchived,
          fallbackTitle: fallbackTitle,
        );
      } else {
        stats = await _importJsonInternal(
          file.bytes,
          includeArchived: includeArchived,
          fallbackTitle: fallbackTitle,
        );
      }
      added += stats.added;
      notificationFallbacks += stats.notificationFallbacks;
      updated += stats.updated;
      skipped += stats.skipped;
      trashedSkipped += stats.trashedSkipped;
      archivedSkipped += stats.archivedSkipped;
      attachedMedia += stats.attachedMedia;
      missingMedia += stats.missingMedia;
      recognizedNotes += stats.recognizedNotes;
    }

    if (recognizedNotes == 0) {
      throw const FormatException('No valid Google Keep notes found.');
    }

    return KeepImportResult(
      notificationFallbacks: notificationFallbacks,
      added: added,
      updated: updated,
      skipped: skipped,
      trashedSkipped: trashedSkipped,
      archivedSkipped: archivedSkipped,
      attachedMedia: attachedMedia,
      missingMedia: missingMedia,
    );
  }

  Future<KeepImportResult> importZipBytes(
    Uint8List zipBytes, {
    bool includeArchived = true,
    String fallbackTitle = 'Google Keep',
  }) async {
    final stats = await _importZipInternal(
      zipBytes,
      includeArchived: includeArchived,
      fallbackTitle: fallbackTitle,
    );
    if (stats.recognizedNotes == 0) {
      throw const FormatException('No valid Google Keep notes found in ZIP.');
    }
    return stats.toResult();
  }

  Future<KeepImportResult> importJsonBytes(
    Uint8List jsonBytes, {
    bool includeArchived = true,
    String fallbackTitle = 'Google Keep',
  }) async {
    final stats = await _importJsonInternal(
      jsonBytes,
      includeArchived: includeArchived,
      fallbackTitle: fallbackTitle,
    );
    if (stats.recognizedNotes == 0) {
      throw const FormatException('No valid Google Keep notes found in JSON.');
    }
    return stats.toResult();
  }

  Future<_BatchStats> _importZipInternal(
    Uint8List zipBytes, {
    required bool includeArchived,
    required String fallbackTitle,
  }) async {
    if (zipBytes.length > maxZipBytes) {
      throw const KeepImportTooLargeException(
        'Google Keep ZIP archive exceeds the 100 MB limit.',
      );
    }

    final Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(zipBytes);
    } catch (error) {
      throw FormatException('Invalid ZIP archive: $error');
    }

    if (archive.length > maxZipEntries) {
      throw const KeepImportTooLargeException(
        'Google Keep ZIP archive contains too many entries.',
      );
    }

    final mediaByNormalizedPath = <String, ArchiveFile>{};
    final mediaByBasename = <String, ArchiveFile>{};
    final mediaByStem = <String, ArchiveFile>{};
    final jsonEntries = <ArchiveFile>[];
    var totalUncompressed = 0;

    for (final entry in archive) {
      if (!entry.isFile) {
        continue;
      }
      final normalized = _normalizeZipPath(entry.name);
      if (normalized.isEmpty || normalized.startsWith('__macosx/')) {
        continue;
      }
      final entrySize = entry.size;
      if (entrySize < 0) {
        continue;
      }
      totalUncompressed += entrySize;
      if (totalUncompressed > maxUncompressedBytes) {
        throw const KeepImportTooLargeException(
          'Uncompressed ZIP content exceeds the 150 MB safety limit.',
        );
      }

      if (normalized.toLowerCase().endsWith('.json')) {
        if (entrySize <= maxSingleJsonBytes) {
          jsonEntries.add(entry);
        }
      } else if (entrySize <= maxSingleMediaBytes) {
        final lowerPath = normalized.toLowerCase();
        final baseName = p.posix.basename(lowerPath);
        final stem = p.posix.withoutExtension(baseName);
        mediaByNormalizedPath.putIfAbsent(lowerPath, () => entry);
        mediaByBasename.putIfAbsent(baseName, () => entry);
        if (stem.isNotEmpty) {
          mediaByStem.putIfAbsent(stem, () => entry);
        }
      }
    }

    final parsedItems = <_PendingKeepNote>[];
    for (final entry in jsonEntries) {
      final bytes = _readArchiveEntryBytes(entry);
      if (bytes == null || bytes.isEmpty || bytes.length > maxSingleJsonBytes) {
        continue;
      }
      final decoded = _tryDecodeJson(bytes);
      if (decoded == null) {
        continue;
      }
      final dirPath = p.posix.dirname(_normalizeZipPath(entry.name));
      final maps = _extractKeepMaps(decoded);
      for (final map in maps) {
        parsedItems.add(_PendingKeepNote(map: map, zipDirPath: dirPath));
      }
    }

    return _persistKeepNotes(
      parsedItems,
      includeArchived: includeArchived,
      fallbackTitle: fallbackTitle,
      mediaResolver: _ZipMediaResolver(
        mediaDirectoryProvider: _mediaDirectoryProvider,
        byNormalizedPath: mediaByNormalizedPath,
        byBasename: mediaByBasename,
        byStem: mediaByStem,
      ),
    );
  }

  Future<_BatchStats> _importJsonInternal(
    Uint8List jsonBytes, {
    required bool includeArchived,
    required String fallbackTitle,
  }) async {
    if (jsonBytes.length > maxSingleJsonBytes) {
      throw const KeepImportTooLargeException(
        'Google Keep JSON file exceeds the 5 MB limit.',
      );
    }

    final decoded = _tryDecodeJson(jsonBytes);
    if (decoded == null) {
      throw const FormatException('Invalid JSON file.');
    }

    final maps = _extractKeepMaps(decoded);
    final items =
        maps.map((map) => _PendingKeepNote(map: map)).toList(growable: false);

    return _persistKeepNotes(
      items,
      includeArchived: includeArchived,
      fallbackTitle: fallbackTitle,
    );
  }

  Future<_BatchStats> _persistKeepNotes(
    List<_PendingKeepNote> items, {
    required bool includeArchived,
    required String fallbackTitle,
    _ZipMediaResolver? mediaResolver,
  }) async {
    var added = 0;
    var updated = 0;
    var skipped = 0;
    var trashedSkipped = 0;
    var archivedSkipped = 0;
    var attachedMedia = 0;
    var missingMedia = 0;
    final recognizedNotes = items.length;

    if (items.isEmpty) {
      return const _BatchStats();
    }

    final existingNotes = await _database.getAll();
    final calls = existingNotes
        .where((n) => n.isEnabled && n.deliveryMode == NoteDeliveryMode.call)
        .toList();
    var notificationFallbacks = 0;
    final usedAlarmIds = existingNotes.map((note) => note.alarmId).toSet();
    final seenIdsInBatch = <String>{};

    for (final item in items) {
      final map = item.map;
      if (map['isTrashed'] == true) {
        trashedSkipped++;
        continue;
      }
      if (!includeArchived && map['isArchived'] == true) {
        archivedSkipped++;
        continue;
      }

      final textContent = buildNoteText(map);
      final links = extractLinks(map);
      final rawTitle = (map['title'] as String?)?.trim() ?? '';
      final rawAttachments = map['attachments'];
      final hasAttachments =
          rawAttachments is List && rawAttachments.isNotEmpty;

      if (rawTitle.isEmpty &&
          (textContent == null || textContent.isEmpty) &&
          links.isEmpty &&
          !hasAttachments) {
        skipped++;
        continue;
      }

      final resolvedTitle = resolveTitle(map, fallbackTitle: fallbackTitle);
      final createdAt = _extractTimestamp(map['createdTimestampUsec']);
      final editedAt = _extractTimestamp(map['userEditedTimestampUsec']);
      final effectiveCreatedAt = createdAt ?? editedAt ?? DateTime.now();
      final effectiveUpdatedAt = editedAt ?? effectiveCreatedAt;

      var noteId = buildDeterministicId(map);
      if (!seenIdsInBatch.add(noteId)) {
        noteId = buildDeterministicId(
          map,
          disambiguator:
              '$resolvedTitle|${textContent ?? ''}|${seenIdsInBatch.length}',
        );
        seenIdsInBatch.add(noteId);
      }

      final existing = await _database.getById(noteId);
      if (existing != null && !effectiveUpdatedAt.isAfter(existing.updatedAt)) {
        skipped++;
        continue;
      }

      final mediaOutcome = await _resolveAttachments(
        rawAttachments,
        zipDirPath: item.zipDirPath,
        resolver: mediaResolver,
      );
      attachedMedia += mediaOutcome.attachedCount;
      missingMedia += mediaOutcome.missingCount;

      final isPinned = map['isPinned'] == true;
      final defaultContact = TemplateContacts.defaultContact;

      if (existing != null) {
        final mergedImages = mediaOutcome.imagePaths.isNotEmpty
            ? mediaOutcome.imagePaths
            : existing.imagePaths;
        final mergedVideos = mediaOutcome.videoPaths.isNotEmpty
            ? mediaOutcome.videoPaths
            : existing.videoPaths;
        final mergedAudio =
            mediaOutcome.audioFilePath ?? existing.audioFilePath;
        final mergedVoice =
            mediaOutcome.voiceNotePath ?? existing.voiceNotePath;

        final updatedNote = existing.copyWith(
          title: resolvedTitle,
          contactName: resolvedTitle,
          textContent: textContent,
          clearTextContent: textContent == null,
          links: links.isNotEmpty ? links : null,
          clearLinks: links.isEmpty,
          imagePaths: mergedImages,
          videoPaths: mergedVideos,
          audioFilePath: mergedAudio,
          voiceNotePath: mergedVoice,
          isPinned: isPinned,
          updatedAt: effectiveUpdatedAt,
        );
        await _database.update(updatedNote);
        updated++;
      } else {
        final now = DateTime.now();
        final reminderTime = _extractReminderTime(map);
        final shouldSchedule = reminderTime?.isAfter(now) ?? false;
        final noteTimestamp =
            effectiveUpdatedAt.isAfter(now) ? now : effectiveUpdatedAt;
        final alarmId = _allocateAlarmId(usedAlarmIds);
        var note = NoteModel(
          id: noteId,
          title: resolvedTitle,
          textContent: textContent,
          voiceNotePath: mediaOutcome.voiceNotePath,
          audioFilePath: mediaOutcome.audioFilePath,
          imagePaths: mediaOutcome.imagePaths.isNotEmpty
              ? mediaOutcome.imagePaths
              : null,
          videoPaths: mediaOutcome.videoPaths.isNotEmpty
              ? mediaOutcome.videoPaths
              : null,
          links: links.isNotEmpty ? links : null,
          contactId: defaultContact.id,
          contactName: resolvedTitle,
          contactImagePath: defaultContact.imagePath,
          alarmTime: reminderTime ?? noteTimestamp,
          isEnabled: shouldSchedule,
          alarmId: alarmId,
          alarmSyncState:
              shouldSchedule ? AlarmSyncState.pending : AlarmSyncState.ready,
          alarmSyncUpdatedAt: shouldSchedule ? now : null,
          createdAt: effectiveCreatedAt,
          updatedAt: effectiveUpdatedAt,
          isPinned: isPinned,
        );
        if (shouldSchedule && hasAlarmMinuteConflict(note, calls, now: now)) {
          note = note.copyWith(deliveryMode: NoteDeliveryMode.notification);
          notificationFallbacks++;
        } else if (shouldSchedule) {
          calls.add(note);
        }
        await _database.insert(note);
        added++;
        if (shouldSchedule) {
          await _scheduleImportedReminder(note);
        }
      }
    }

    return _BatchStats(
      notificationFallbacks: notificationFallbacks,
      added: added,
      updated: updated,
      skipped: skipped,
      trashedSkipped: trashedSkipped,
      archivedSkipped: archivedSkipped,
      attachedMedia: attachedMedia,
      missingMedia: missingMedia,
      recognizedNotes: recognizedNotes,
    );
  }

  Future<void> _scheduleImportedReminder(NoteModel note) async {
    try {
      final operation = await _alarmCoordinator.scheduleTrackedNote(
        note,
        replaceExisting: false,
      );
      await operation.deferredWork?.call();
    } catch (error) {
      await _database.updateAlarmState(note.copyWith(
        alarmSyncState: AlarmSyncState.error,
        alarmSyncUpdatedAt: DateTime.now(),
        alarmSyncError: error.toString(),
      ));
      return;
    }
    await _database.updateAlarmState(note.copyWith(
      alarmSyncState: AlarmSyncState.ready,
      alarmSyncUpdatedAt: DateTime.now(),
    ));
  }

  Future<_ResolvedAttachments> _resolveAttachments(
    dynamic rawAttachments, {
    required String? zipDirPath,
    required _ZipMediaResolver? resolver,
  }) async {
    if (rawAttachments is! List || rawAttachments.isEmpty) {
      return const _ResolvedAttachments();
    }

    final imagePaths = <String>[];
    final videoPaths = <String>[];
    String? audioFilePath;
    String? voiceNotePath;
    var attachedCount = 0;
    var missingCount = 0;

    for (final raw in rawAttachments) {
      if (raw is! Map) {
        continue;
      }
      final filePath = (raw['filePath'] as String?)?.trim();
      if (filePath == null || filePath.isEmpty) {
        continue;
      }
      final mimeType = (raw['mimetype'] as String?)?.toLowerCase().trim() ?? '';
      if (resolver == null) {
        missingCount++;
        continue;
      }

      final extractedPath = await resolver.extract(
        filePath,
        siblingDir: zipDirPath,
      );
      if (extractedPath == null) {
        missingCount++;
        continue;
      }

      final ext = p.extension(extractedPath).toLowerCase();
      if (mimeType.startsWith('image/') || _imageExtensions.contains(ext)) {
        imagePaths.add(extractedPath);
        attachedCount++;
      } else if (mimeType.startsWith('audio/') ||
          _audioExtensions.contains(ext)) {
        if (audioFilePath == null) {
          audioFilePath = extractedPath;
          attachedCount++;
        } else if (voiceNotePath == null) {
          voiceNotePath = extractedPath;
          attachedCount++;
        }
      } else if (mimeType.startsWith('video/') ||
          _videoExtensions.contains(ext)) {
        videoPaths.add(extractedPath);
        attachedCount++;
      }
    }

    return _ResolvedAttachments(
      imagePaths: imagePaths,
      videoPaths: videoPaths,
      audioFilePath: audioFilePath,
      voiceNotePath: voiceNotePath,
      attachedCount: attachedCount,
      missingCount: missingCount,
    );
  }

  static bool isKeepNoteMap(Map<String, dynamic> map) {
    if (map.containsKey('exportType') || map.containsKey('alarmId')) {
      return false;
    }
    const keepSignatureKeys = {
      'userEditedTimestampUsec',
      'createdTimestampUsec',
      'textContent',
      'textContentHtml',
      'listContent',
      'isTrashed',
      'isArchived',
      'isPinned',
      'attachments',
      'annotations',
      'labels',
      'color',
    };
    return map.keys.any(keepSignatureKeys.contains);
  }

  static String resolveTitle(
    Map<String, dynamic> map, {
    required String fallbackTitle,
  }) {
    final rawTitle = (map['title'] as String?)?.trim();
    if (rawTitle != null && rawTitle.isNotEmpty) {
      return rawTitle;
    }

    final textContent = _extractPlainText(
      map['textContent'],
      map['textContentHtml'],
    );
    if (textContent != null && textContent.isNotEmpty) {
      final firstLine = textContent
          .split(RegExp(r'\r?\n'))
          .map((line) => line.trim())
          .firstWhere((line) => line.isNotEmpty, orElse: () => '');
      if (firstLine.isNotEmpty) {
        return _truncate(firstLine, 60);
      }
    }

    final listContent = map['listContent'];
    if (listContent is List) {
      for (final item in listContent) {
        if (item is Map) {
          final itemText =
              _extractPlainText(item['text'], item['textHtml']) ?? '';
          if (itemText.isNotEmpty) {
            return _truncate(itemText, 60);
          }
        }
      }
    }

    return fallbackTitle;
  }

  static String? buildNoteText(Map<String, dynamic> map) {
    final sections = <String>[];

    final textContent = _extractPlainText(
      map['textContent'],
      map['textContentHtml'],
    );
    if (textContent != null && textContent.isNotEmpty) {
      sections.add(textContent);
    }

    final listContent = map['listContent'];
    if (listContent is List && listContent.isNotEmpty) {
      final lines = <String>[];
      for (final rawItem in listContent) {
        if (rawItem is! Map) {
          continue;
        }
        final itemText =
            _extractPlainText(rawItem['text'], rawItem['textHtml']) ?? '';
        if (itemText.isEmpty) {
          continue;
        }
        final isChecked = rawItem['isChecked'] == true;
        lines.add('${isChecked ? '☑' : '☐'} $itemText');
      }
      if (lines.isNotEmpty) {
        sections.add(lines.join('\n'));
      }
    }

    final labels = map['labels'];
    if (labels is List && labels.isNotEmpty) {
      final tags = <String>[];
      for (final rawLabel in labels) {
        if (rawLabel is Map) {
          final name = (rawLabel['name'] as String?)?.trim() ?? '';
          if (name.isNotEmpty) {
            tags.add('#${name.replaceAll(RegExp(r'\s+'), '_')}');
          }
        }
      }
      if (tags.isNotEmpty) {
        sections.add(tags.join(' '));
      }
    }

    if (sections.isEmpty) {
      return null;
    }
    return sections.join('\n\n');
  }

  static List<String> extractLinks(Map<String, dynamic> map) {
    final rawAnnotations = map['annotations'];
    if (rawAnnotations is! List || rawAnnotations.isEmpty) {
      return const [];
    }

    final seen = <String>{};
    final result = <String>[];
    for (final raw in rawAnnotations) {
      if (raw is! Map) {
        continue;
      }
      final url = (raw['url'] as String?)?.trim();
      if (url == null || url.isEmpty) {
        continue;
      }
      final uri = Uri.tryParse(url);
      if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
        continue;
      }
      if (seen.add(url)) {
        result.add(url);
      }
    }
    return result;
  }

  static String buildDeterministicId(
    Map<String, dynamic> map, {
    String? disambiguator,
  }) {
    final createdUsec = _asInt(map['createdTimestampUsec']);
    if (createdUsec != null && createdUsec > 0) {
      if (disambiguator == null) {
        return 'keep_$createdUsec';
      }
      return 'keep_${createdUsec}_${_fnv1aHex(disambiguator)}';
    }

    final seed = [
      (map['title'] as String?)?.trim() ?? '',
      buildNoteText(map) ?? '',
      extractLinks(map).join('|'),
      disambiguator ?? '',
    ].join('\u001f');
    return 'keep_h_${_fnv1aHex(seed)}_${_fnv1aHex('alt:$seed')}';
  }

  static DateTime? _extractTimestamp(dynamic value) {
    final usec = _asInt(value);
    if (usec == null || usec <= 0) {
      return null;
    }
    try {
      return DateTime.fromMicrosecondsSinceEpoch(usec);
    } catch (_) {
      return null;
    }
  }

  static DateTime? _extractReminderTime(Map<String, dynamic> map) {
    final timestamp = _extractTimestamp(map['reminderTimestampUsec']);
    if (timestamp != null) return timestamp;
    final reminder = map['reminderTime'];
    if (reminder is! String) return null;
    try {
      return parseImportedAlarmTime(reminder);
    } on FormatException {
      return null;
    }
  }

  static int? _asInt(dynamic value) {
    if (value is int) {
      return value;
    }
    if (value is num) {
      return value.toInt();
    }
    if (value is String) {
      return int.tryParse(value.trim());
    }
    return null;
  }

  static String _fnv1aHex(String input) {
    var hash = 0x811C9DC5;
    for (final unit in utf8.encode(input)) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    return hash.toRadixString(16).padLeft(8, '0');
  }

  static String _truncate(String text, int maxLength) {
    if (text.length <= maxLength) {
      return text;
    }
    return '${text.substring(0, maxLength - 1).trimRight()}…';
  }

  static bool _looksLikeZip(Uint8List bytes) {
    return bytes.length >= 4 &&
        bytes[0] == 0x50 &&
        bytes[1] == 0x4B &&
        (bytes[2] == 0x03 || bytes[2] == 0x05 || bytes[2] == 0x07);
  }

  static String _normalizeZipPath(String rawPath) {
    final replaced = rawPath.replaceAll('\\', '/').trim();
    final segments = replaced
        .split('/')
        .where((segment) =>
            segment.isNotEmpty && segment != '.' && segment != '..')
        .toList(growable: false);
    return segments.join('/');
  }

  static String? _extractPlainText(dynamic rawPlain, dynamic rawHtml) {
    final plain = (rawPlain as String?)?.trim();
    if (plain != null && plain.isNotEmpty) {
      return plain;
    }
    final html = (rawHtml as String?)?.trim();
    if (html == null || html.isEmpty) {
      return null;
    }
    final text = html
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'</(p|div|li|h[1-6])>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'<[^>]+>'), '')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();
    return text.isEmpty ? null : text;
  }

  static Uint8List? _readArchiveEntryBytes(ArchiveFile entry) {
    return entry.readBytes();
  }

  static dynamic _tryDecodeJson(Uint8List bytes) {
    try {
      final text = utf8.decode(bytes, allowMalformed: false);
      return jsonDecode(text);
    } catch (_) {
      return null;
    }
  }

  static List<Map<String, dynamic>> _extractKeepMaps(dynamic decoded) {
    if (decoded is Map) {
      final map = Map<String, dynamic>.from(decoded);
      if (isKeepNoteMap(map)) {
        return [map];
      }
      final nestedNotes = map['notes'];
      if (nestedNotes is List && !map.containsKey('exportType')) {
        return nestedNotes
            .whereType<Map>()
            .map((entry) => Map<String, dynamic>.from(entry))
            .where(isKeepNoteMap)
            .toList(growable: false);
      }
      return const [];
    }

    if (decoded is List) {
      return decoded
          .whereType<Map>()
          .map((entry) => Map<String, dynamic>.from(entry))
          .where(isKeepNoteMap)
          .toList(growable: false);
    }

    return const [];
  }

  int _allocateAlarmId(Set<int> usedAlarmIds) {
    var candidate =
        (DateTime.now().microsecondsSinceEpoch.remainder(900000) + 100000);
    while (usedAlarmIds.contains(candidate) || candidate <= 1) {
      candidate = (candidate % 999998) + 2;
    }
    usedAlarmIds.add(candidate);
    return candidate;
  }
}

class _PendingKeepNote {
  final Map<String, dynamic> map;
  final String? zipDirPath;

  const _PendingKeepNote({
    required this.map,
    this.zipDirPath,
  });
}

class _BatchStats {
  final int notificationFallbacks;
  final int added;
  final int updated;
  final int skipped;
  final int trashedSkipped;
  final int archivedSkipped;
  final int attachedMedia;
  final int missingMedia;
  final int recognizedNotes;

  const _BatchStats({
    this.notificationFallbacks = 0,
    this.added = 0,
    this.updated = 0,
    this.skipped = 0,
    this.trashedSkipped = 0,
    this.archivedSkipped = 0,
    this.attachedMedia = 0,
    this.missingMedia = 0,
    this.recognizedNotes = 0,
  });

  KeepImportResult toResult() {
    return KeepImportResult(
      notificationFallbacks: notificationFallbacks,
      added: added,
      updated: updated,
      skipped: skipped,
      trashedSkipped: trashedSkipped,
      archivedSkipped: archivedSkipped,
      attachedMedia: attachedMedia,
      missingMedia: missingMedia,
    );
  }
}

class _ResolvedAttachments {
  final List<String> imagePaths;
  final List<String> videoPaths;
  final String? audioFilePath;
  final String? voiceNotePath;
  final int attachedCount;
  final int missingCount;

  const _ResolvedAttachments({
    this.imagePaths = const [],
    this.videoPaths = const [],
    this.audioFilePath,
    this.voiceNotePath,
    this.attachedCount = 0,
    this.missingCount = 0,
  });
}

class _ZipMediaResolver {
  final Future<Directory> Function() mediaDirectoryProvider;
  final Map<String, ArchiveFile> byNormalizedPath;
  final Map<String, ArchiveFile> byBasename;
  final Map<String, ArchiveFile> byStem;
  final Map<String, String> _extractedPaths = {};
  Directory? _targetDir;

  _ZipMediaResolver({
    required this.mediaDirectoryProvider,
    required this.byNormalizedPath,
    required this.byBasename,
    required this.byStem,
  });

  Future<String?> extract(
    String rawAttachmentPath, {
    String? siblingDir,
  }) async {
    final normalized = KeepImportService._normalizeZipPath(rawAttachmentPath);
    if (normalized.isEmpty) {
      return null;
    }

    ArchiveFile? matched;
    if (siblingDir != null && siblingDir.isNotEmpty && siblingDir != '.') {
      final siblingPath = p.posix.join(siblingDir, normalized).toLowerCase();
      matched = byNormalizedPath[siblingPath];
    }
    matched ??= byNormalizedPath[normalized.toLowerCase()];

    final baseName = p.posix.basename(normalized).toLowerCase();
    matched ??= byBasename[baseName];

    if (matched == null) {
      final stem = p.posix.withoutExtension(baseName);
      if (stem.isNotEmpty) {
        matched = byStem[stem];
      }
    }

    if (matched == null) {
      return null;
    }

    final cacheKey = KeepImportService._normalizeZipPath(matched.name);
    final cached = _extractedPaths[cacheKey];
    if (cached != null) {
      return cached;
    }

    final bytes = KeepImportService._readArchiveEntryBytes(matched);
    if (bytes == null ||
        bytes.isEmpty ||
        bytes.length > KeepImportService.maxSingleMediaBytes) {
      return null;
    }

    _targetDir ??= await mediaDirectoryProvider();
    await _targetDir!.create(recursive: true);

    final rawBase = p.posix.basename(cacheKey);
    final sanitizedName = rawBase.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final safeName = '${const Uuid().v4()}_$sanitizedName';
    final outFile = File(p.join(_targetDir!.path, safeName));
    await outFile.writeAsBytes(bytes, flush: true);

    _extractedPaths[cacheKey] = outFile.path;
    return outFile.path;
  }
}
