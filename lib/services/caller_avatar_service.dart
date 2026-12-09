import 'dart:io';

import 'package:clock_analog/core/logger.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Persists caller avatars before scheduling so alarm delivery never depends
/// on a temporary picker file or a Flutter-only asset path.
class PreparedCallerAvatar {
  const PreparedCallerAvatar({
    required this.displayImagePath,
    required this.notificationImagePath,
  });

  final String? displayImagePath;
  final String? notificationImagePath;
}

class CallerAvatarService {
  const CallerAvatarService();

  static const String _fallbackAsset = 'assets/images/manager.webp';

  Future<PreparedCallerAvatar> prepare(
    String? sourcePath, {
    Directory? baseDirectoryOverride,
  }) async {
    final resolvedSource = (sourcePath?.trim().isNotEmpty ?? false)
        ? sourcePath!.trim()
        : _fallbackAsset;
    try {
      if (!resolvedSource.startsWith('assets/') &&
          resolvedSource.endsWith('.display.png') &&
          p.basename(p.dirname(resolvedSource)) == 'call_avatars') {
        final displayFile = File(resolvedSource);
        final prefix = resolvedSource.substring(
          0,
          resolvedSource.length - '.display.png'.length,
        );
        final avatarFile = File('$prefix.avatar.png');
        if (await displayFile.exists() && await avatarFile.exists()) {
          return PreparedCallerAvatar(
            displayImagePath: displayFile.path,
            notificationImagePath: avatarFile.path,
          );
        }
      }

      final sourceBytes = (await _readBytes(resolvedSource)) ??
          await _readAsset(_fallbackAsset);
      final directory =
          baseDirectoryOverride ?? await getApplicationSupportDirectory();
      final avatarDirectory = Directory(p.join(directory.path, 'call_avatars'));
      await avatarDirectory.create(recursive: true);
      final key = _stableKey(resolvedSource, sourceBytes);
      final notificationFile = File(
        p.join(avatarDirectory.path, '$key.avatar.png'),
      );
      final displayFile = File(
        p.join(avatarDirectory.path, '$key.display.png'),
      );
      final isAsset = resolvedSource.startsWith('assets/');
      if (await notificationFile.exists() &&
          (isAsset || await displayFile.exists())) {
        return PreparedCallerAvatar(
          displayImagePath: isAsset ? resolvedSource : displayFile.path,
          notificationImagePath: notificationFile.path,
        );
      }
      final preparedBytes = await compute(_prepareBothAvatars, sourceBytes);
      final notificationBytes = preparedBytes['notification'] ?? sourceBytes;
      final notificationPath = await _writeIfChanged(
        notificationFile,
        notificationBytes,
      );

      if (isAsset) {
        return PreparedCallerAvatar(
          displayImagePath: resolvedSource,
          notificationImagePath: notificationPath,
        );
      }

      final displayBytes = preparedBytes['display'] ?? sourceBytes;
      final displayPath = await _writeIfChanged(
        displayFile,
        displayBytes,
      );
      return PreparedCallerAvatar(
        displayImagePath: displayPath,
        notificationImagePath: notificationPath,
      );
    } catch (error) {
      AppLogger.log('Caller avatar preparation failed; using legacy source.');
      return PreparedCallerAvatar(
        displayImagePath: sourcePath,
        notificationImagePath: sourcePath,
      );
    }
  }

  Future<int> pruneUnreferenced(
    Set<String> referenced, {
    Directory? baseDirectoryOverride,
    Duration maxAge = const Duration(hours: 24),
    DateTime? now,
  }) async {
    try {
      final directory =
          baseDirectoryOverride ?? await getApplicationSupportDirectory();
      final avatarDirectory = Directory(p.join(directory.path, 'call_avatars'));
      if (!await avatarDirectory.exists()) {
        return 0;
      }

      final normalizedReferenced = referenced
          .where((path) => path.trim().isNotEmpty)
          .map((path) => p.normalize(path.trim()))
          .toSet();
      final cutoff = (now ?? DateTime.now()).subtract(maxAge);
      var deletedCount = 0;

      await for (final entity in avatarDirectory.list(followLinks: false)) {
        if (entity is! File) continue;
        final normalizedPath = p.normalize(entity.path);
        if (normalizedReferenced.contains(normalizedPath)) {
          continue;
        }
        try {
          final stat = await entity.stat();
          if (stat.modified.isBefore(cutoff)) {
            await entity.delete();
            deletedCount++;
          }
        } catch (_) {
          // Ignore individual file stat/delete errors.
        }
      }
      return deletedCount;
    } catch (error) {
      AppLogger.log('Caller avatar prune skipped: $error');
      return 0;
    }
  }

  Future<String> _writeIfChanged(File output, Uint8List bytes) async {
    if (await output.exists() && await output.length() == bytes.length) {
      final existingBytes = await output.readAsBytes();
      if (listEquals(existingBytes, bytes)) {
        return output.path;
      }
    }
    final temp = File('${output.path}.tmp');
    await temp.writeAsBytes(bytes, flush: true);
    if (await output.exists()) {
      await output.delete();
    }
    await temp.rename(output.path);
    return output.path;
  }

  Future<Uint8List?> _readBytes(String path) async {
    try {
      if (path.startsWith('assets/')) {
        final data = await rootBundle.load(path);
        return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
      }
      final source = File(path);
      return await source.exists() ? await source.readAsBytes() : null;
    } catch (_) {
      return null;
    }
  }

  Future<Uint8List> _readAsset(String path) async {
    final data = await rootBundle.load(path);
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  }

  String _stableKey(String sourcePath, Uint8List bytes) {
    var hash = 0x811c9dc5;
    for (final unit in sourcePath.codeUnits) {
      hash = ((hash ^ unit) * 0x01000193) & 0x7fffffff;
    }
    for (final unit in bytes.take(4096)) {
      hash = ((hash ^ unit) * 0x01000193) & 0x7fffffff;
    }
    hash = ((hash ^ bytes.length) * 0x01000193) & 0x7fffffff;
    return hash.toRadixString(16);
  }
}

Map<String, Uint8List> _prepareBothAvatars(Uint8List source) {
  final decoded = img.decodeImage(source);
  if (decoded == null) {
    return <String, Uint8List>{
      'notification': source,
      'display': source,
    };
  }
  final oriented = img.bakeOrientation(decoded);
  final thumbnail = img.copyResizeCropSquare(oriented, size: 256);
  final square = img.copyResizeCropSquare(oriented, size: 768);
  return <String, Uint8List>{
    'notification': Uint8List.fromList(img.encodePng(thumbnail, level: 6)),
    'display': Uint8List.fromList(img.encodePng(square, level: 6)),
  };
}
