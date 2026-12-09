import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('native image share target copies and routes bounded image attachments',
      () {
    final manifest =
        File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    final activity = File(
      'android/app/src/main/kotlin/com/notecaller/app/TextCaptureActivity.kt',
    ).readAsStringSync();

    expect(manifest, contains('android:name="android.intent.action.SEND"'));
    expect(
      manifest,
      contains('android:name="android.intent.action.SEND_MULTIPLE"'),
    );
    expect(manifest, contains('android:mimeType="image/*"'));
    expect(manifest, contains('android:label="@string/quick_note_add_label"'));

    expect(activity, contains('source.clipData'));
    expect(activity, contains('Intent.EXTRA_STREAM'));
    expect(activity, contains('LinkedHashSet<Uri>()'));
    expect(activity, contains('startsWith("image/"'));
    expect(activity, contains('Executors.newSingleThreadExecutor()'));
    expect(activity, contains('File(filesDir, "shared_images")'));
    expect(activity, contains('MAX_IMAGES = 10'));
    expect(activity, contains('MAX_IMAGE_BYTES = 20L * 1024L * 1024L'));
    expect(activity, contains('appendQueryParameter("image", it)'));
    expect(activity, contains('notecaller://natural_note'));
  });

  test('quick note chooser label exists for all supported Android locales', () {
    for (final locale in ['values', 'values-en', 'values-ar']) {
      final declarations = Directory('android/app/src/main/res/$locale')
          .listSync()
          .whereType<File>()
          .where((file) => file.path.endsWith('.xml'))
          .map((file) => file.readAsStringSync())
          .expand(
              (xml) => RegExp('name="quick_note_add_label"').allMatches(xml));
      expect(declarations.length, 1,
          reason: '$locale must declare the chooser label once');
    }
  });
}
