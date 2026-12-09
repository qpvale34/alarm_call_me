import 'package:flutter/widgets.dart';

/// Queues widget deep links until the Flutter navigator is resumed.
class WidgetNavigationQueue {
  Uri? _pending;

  void enqueue(Uri uri) {
    _pending = uri;
  }

  Uri? consumeIfResumed(AppLifecycleState? state) {
    if (state != AppLifecycleState.resumed) return null;
    final uri = _pending;
    _pending = null;
    return uri;
  }

  bool get hasPending => _pending != null;
}
