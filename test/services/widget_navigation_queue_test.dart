import 'package:clock_analog/services/widget_navigation_queue.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('opening the app while resuming keeps the first quick note tap', () {
    final queue = WidgetNavigationQueue();
    final quick = Uri.parse('notecaller://natural_note');
    queue.enqueue(quick);
    queue.enqueue(Uri.parse('notecaller://open_app'));
    expect(queue.consumeIfResumed(AppLifecycleState.resumed), quick);
    expect(queue.consumeIfResumed(AppLifecycleState.resumed), isNull);
  });

  test('queues background click and consumes it once after resume', () {
    final queue = WidgetNavigationQueue();
    final uri = Uri.parse('notecaller://create_note');

    queue.enqueue(uri);
    expect(queue.consumeIfResumed(AppLifecycleState.paused), isNull);
    expect(queue.hasPending, isTrue);
    expect(queue.consumeIfResumed(AppLifecycleState.resumed), uri);
    expect(queue.consumeIfResumed(AppLifecycleState.resumed), isNull);
    expect(queue.hasPending, isFalse);
  });

  test('preserves latest legitimate repeated widget click', () {
    final queue = WidgetNavigationQueue();
    final first = Uri.parse('notecaller://create_note');
    final second = Uri.parse('notecaller://create_note/voice');

    queue.enqueue(first);
    queue.enqueue(second);
    expect(queue.consumeIfResumed(AppLifecycleState.resumed), second);
    expect(queue.consumeIfResumed(AppLifecycleState.resumed), isNull);
  });
}
