import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class LegacyVoicePackCleanup {
  static const _completionKey = 'legacy_voice_pack_cleanup_v1';
  static final _previewFileName = RegExp(r'^piper_lead_[0-9]+\.wav$');

  static Future<void> remove({
    Future<Directory> Function() supportDirectory =
        getApplicationSupportDirectory,
    Future<Directory> Function() cacheDirectory = getTemporaryDirectory,
  }) async {
    await _tryRemove(() async {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(_completionKey) == true) return;

      final results = await Future.wait([
        _tryRemove(() async {
          final support = await supportDirectory();
          await _removeDirectory(p.join(support.path, 'tts_models'));
        }),
        _tryRemove(() async {
          final cache = await cacheDirectory();
          await _removeDirectory(p.join(cache.path, 'notecaller_tts'));
          await for (final entry in cache.list(followLinks: false)) {
            if (entry is File &&
                _previewFileName.hasMatch(p.basename(entry.path))) {
              await entry.delete();
            }
          }
        }),
      ]);
      var removedPreferences = true;
      for (final key in const [
        'pref_tts_engine_mode',
        'pref_tts_neural_voice_id',
        'piper_official_catalog_v1',
        'piper_last_failure',
      ]) {
        if (prefs.containsKey(key)) {
          removedPreferences = await prefs.remove(key) && removedPreferences;
        }
      }
      if (removedPreferences && results.every((removed) => removed)) {
        await prefs.setBool(_completionKey, true);
      }
    });
  }

  static Future<void> _removeDirectory(String path) async {
    if (await FileSystemEntity.type(path, followLinks: false) ==
        FileSystemEntityType.directory) {
      await Directory(path).delete(recursive: true);
    }
  }

  static Future<bool> _tryRemove(Future<void> Function() remove) async {
    try {
      await remove();
      return true;
    } catch (error) {
      debugPrint('Legacy voice pack cleanup failed: $error');
      return false;
    }
  }
}
