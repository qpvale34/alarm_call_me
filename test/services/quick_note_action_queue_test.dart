import 'dart:async';
import 'package:clock_analog/services/quick_note_action_queue.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('duplicate incoming share resumes once and distinct payload waits',
      () async {
    final queue = QuickNoteActionQueue();
    final upgrade = Completer<void>();
    final drafts = <String>[];
    var attempts = 0;
    final first = queue.run('text+image', () async {
      attempts++;
      await upgrade.future;
      drafts.add('selected text + shared/photo.jpg');
    });
    final duplicate = queue.run('text+image', () async {
      attempts++;
    });
    final second =
        queue.run('link', () async => drafts.add('https://example.com'));
    expect(identical(first, duplicate), isTrue);
    await Future<void>.delayed(Duration.zero);
    expect(attempts, 1);
    expect(drafts, isEmpty);
    upgrade.complete();
    await Future.wait([first, duplicate, second]);
    expect(attempts, 1);
    expect(drafts, ['selected text + shared/photo.jpg', 'https://example.com']);
  });

  test('canceled capture can be retried and errors do not block next payload',
      () async {
    final queue = QuickNoteActionQueue();
    var attempts = 0;
    await queue.run('share', () async {
      attempts++;
    });
    await queue.run('share', () async {
      attempts++;
    });
    expect(attempts, 2);
    await expectLater(
        queue.run('error', () async {
          throw StateError('failed');
        }),
        throwsStateError);
    await queue.run('next', () async {
      attempts++;
    });
    expect(attempts, 3);
  });
}
