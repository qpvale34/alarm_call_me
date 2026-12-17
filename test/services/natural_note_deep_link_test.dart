import 'dart:io';

import 'package:clock_analog/services/deep_link_router.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:clock_analog/services/widget_navigation_queue.dart';
import 'package:flutter/widgets.dart';

void main() {
  test('natural note reveals the saved card without reopening the editor', () {
    final mainSource = File('lib/main.dart').readAsStringSync();
    final save = mainSource.substring(
      mainSource.indexOf('Future<void> _openNaturalNoteDraft('),
      mainSource.indexOf('void _drainPendingWidgetNavigation('),
    );
    expect(save, contains('showDialog<NoteModel>'));
    expect(save, contains('revealNote(note.id)'));
    expect(save, isNot(contains('NoteEditorView')));
  });

  test('natural note widget route is explicit and independent', () {
    final route = DeepLinkRoute.parse(Uri.parse('notecaller://natural_note'));
    expect(route.type, DeepLinkRouteType.naturalNote);
  });

  test('natural note extracts repeated image basenames and rejects paths', () {
    final route = DeepLinkRoute.parse(Uri.parse(
      'notecaller://natural_note?image=one.jpg&image=../private.jpg&image=two.png',
    ));
    expect(
        route.naturalNoteImageTokens, ['one.jpg', '../private.jpg', 'two.png']);
  });
  test(
      'repeated shares preserve text through resume and never dispatch embedded links',
      () {
    const draft = 'A+B & %23\nİstanbul 📝 notecaller://call?noteId=7';
    final uri = Uri.parse(
        'notecaller://natural_note?text=${Uri.encodeComponent(draft)}');
    final queue = WidgetNavigationQueue();
    for (var i = 0; i < 2; i++) {
      queue.enqueue(uri);
      expect(queue.consumeIfResumed(AppLifecycleState.paused), isNull);
      final route = DeepLinkRoute.parse(
          queue.consumeIfResumed(AppLifecycleState.resumed)!);
      expect(route.type, DeepLinkRouteType.naturalNote);
      expect(route.naturalNoteText, draft);
      expect(queue.consumeIfResumed(AppLifecycleState.resumed), isNull);
    }
  });
}
