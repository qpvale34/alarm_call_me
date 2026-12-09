import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('text capture is an explicit non-command handoff', () {
    final source = File(
      'android/app/src/main/kotlin/com/notecaller/app/TextCaptureActivity.kt',
    ).readAsStringSync();
    final manifest =
        File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    expect(source, contains('notecaller'));
    expect(source, contains('EXTRA_PROCESS_TEXT'));
    expect(source, contains('EXTRA_TEXT'));
    expect(source, isNot(contains('Log.')));
    expect(manifest, contains('android.intent.action.PROCESS_TEXT'));
    expect(manifest, contains('android.intent.action.SEND'));
    expect(manifest, contains('.TextCaptureActivity'));
    expect(manifest, contains('quick_note_add_label'));
    final mainActivity = File(
      'android/app/src/main/kotlin/com/notecaller/app/MainActivity.kt',
    ).readAsStringSync();
    expect(source, contains('putExtra(EXTRA_CAPTURE_TEXT, text)'));
    expect(mainActivity,
        contains('removeExtra(TextCaptureActivity.EXTRA_CAPTURE_TEXT)'));
    expect(mainActivity, contains('appendQueryParameter("text", text)'));
    expect(mainActivity, isNot(contains('getInitialNaturalText')));
  });
}
