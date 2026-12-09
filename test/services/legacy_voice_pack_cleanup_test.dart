import 'dart:io';

import 'package:clock_analog/services/legacy_voice_pack_cleanup.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('removes only legacy speech files and preferences once', () async {
    final root = await Directory.systemTemp.createTemp('legacy_voice_cleanup');
    addTearDown(() => root.delete(recursive: true));
    final support = await Directory(p.join(root.path, 'support')).create();
    final cache = await Directory(p.join(root.path, 'cache')).create();
    const legacyKeys = [
      'pref_tts_engine_mode',
      'pref_tts_neural_voice_id',
      'piper_official_catalog_v1',
      'piper_last_failure',
    ];
    SharedPreferences.setMockInitialValues({
      for (final key in legacyKeys) key: 'legacy-value',
      'pref_tts_system_voice_name': 'tr-tr-x-tmc-local',
    });
    final legacyFiles = [
      File(p.join(support.path, 'tts_models', 'voice.model')),
      File(p.join(cache.path, 'notecaller_tts', 'chunk.wav')),
      File(p.join(cache.path, 'piper_lead_1760000000000.wav')),
    ];
    final retainedFiles = [
      File(p.join(support.path, 'notes.db')),
      File(p.join(cache.path, 'notes.notecaller-backup')),
      File(p.join(cache.path, 'piper_lead_recording.wav')),
    ];
    for (final file in [...legacyFiles, ...retainedFiles]) {
      await file.create(recursive: true);
    }

    await LegacyVoicePackCleanup.remove(
      supportDirectory: () async => support,
      cacheDirectory: () async => cache,
    );

    for (final file in legacyFiles) {
      expect(await file.exists(), isFalse);
    }
    for (final file in retainedFiles) {
      expect(await file.exists(), isTrue);
    }
    final prefs = await SharedPreferences.getInstance();
    for (final key in legacyKeys) {
      expect(prefs.containsKey(key), isFalse);
    }
    expect(prefs.getString('pref_tts_system_voice_name'), 'tr-tr-x-tmc-local');

    var directoryLookups = 0;
    await LegacyVoicePackCleanup.remove(
      supportDirectory: () async {
        directoryLookups++;
        return support;
      },
      cacheDirectory: () async {
        directoryLookups++;
        return cache;
      },
    );
    expect(directoryLookups, 0);
  });

  test('retries legacy files after a temporary directory lookup failure',
      () async {
    final root = await Directory.systemTemp.createTemp('legacy_voice_cleanup');
    addTearDown(() => root.delete(recursive: true));
    final pack = File(p.join(root.path, 'tts_models', 'voice.model'));
    await pack.create(recursive: true);
    SharedPreferences.setMockInitialValues({});

    await LegacyVoicePackCleanup.remove(
      supportDirectory: () async =>
          throw const FileSystemException('unavailable'),
      cacheDirectory: () async => root,
    );
    expect(await pack.exists(), isTrue);

    await LegacyVoicePackCleanup.remove(
      supportDirectory: () async => root,
      cacheDirectory: () async => root,
    );
    expect(await pack.exists(), isFalse);
  });
}
