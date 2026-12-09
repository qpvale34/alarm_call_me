import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:uuid/uuid.dart';

class BackupShareService {
  static const _folderName = 'share_exports';
  static const _androidShareFolder = 'share_plus';
  static const _filePrefix = 'notecaller_backup_';
  static const _retention = Duration(hours: 24);

  Future<void> cleanupExpiredExports() async {
    final Directory temporaryDirectory;
    try {
      temporaryDirectory = await getTemporaryDirectory();
    } on Exception {
      // Temporary storage may be unavailable during startup.
      return;
    }
    final cutoff = DateTime.now().subtract(_retention);
    await _removeExpired(
      Directory(p.join(temporaryDirectory.path, _folderName)),
      cutoff,
    );
    if (Platform.isAndroid) {
      await _removeExpired(
        Directory(p.join(temporaryDirectory.path, _androidShareFolder)),
        cutoff,
        backupFilesOnly: true,
      );
    }
  }

  Future<ShareResult> shareBytes({
    required Uint8List bytes,
    required String fileName,
    required String mimeType,
    required String title,
  }) async {
    await cleanupExpiredExports();
    final temporaryDirectory = await getTemporaryDirectory();
    final directory = Directory(p.join(temporaryDirectory.path, _folderName));
    await directory.create(recursive: true);
    final requested =
        p.basename(fileName).replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final safeName = '$_filePrefix${const Uuid().v4()}_$requested';
    final file = File(p.join(directory.path, safeName));
    final androidCopy =
        File(p.join(temporaryDirectory.path, _androidShareFolder, safeName));

    try {
      await file.writeAsBytes(bytes, flush: true);
      final result = await SharePlus.instance.share(
        ShareParams(
          title: title,
          files: [XFile(file.path, mimeType: mimeType)],
        ),
      );
      if (result.status == ShareResultStatus.dismissed) {
        await _tryDelete(file);
        if (Platform.isAndroid) await _tryDelete(androidCopy);
      } else if (Platform.isAndroid) {
        // SharePlus copies into its FileProvider cache before opening the
        // chooser. The chosen app may read that copy after this call returns.
        await _tryDelete(file);
      }
      return result;
    } catch (_) {
      await _tryDelete(file);
      if (Platform.isAndroid) await _tryDelete(androidCopy);
      rethrow;
    }
  }

  Future<void> _removeExpired(
    Directory directory,
    DateTime cutoff, {
    bool backupFilesOnly = false,
  }) async {
    try {
      if (!await directory.exists()) return;
      await for (final entity in directory.list(followLinks: false)) {
        if (entity is! File ||
            (backupFilesOnly &&
                !p.basename(entity.path).startsWith(_filePrefix))) {
          continue;
        }
        try {
          if ((await entity.lastModified()).isBefore(cutoff)) {
            await _tryDelete(entity);
          }
        } on FileSystemException {
          // A concurrent share or cache cleanup can remove an entry.
        }
      }
    } on FileSystemException {
      // An inaccessible cache must not prevent startup or a new export.
    }
  }

  Future<void> _tryDelete(File file) async {
    try {
      await file.delete();
    } on FileSystemException {
      // Missing or locked cache entries can be retried on the next sweep.
    }
  }
}
