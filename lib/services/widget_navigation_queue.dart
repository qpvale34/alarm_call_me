import 'package:flutter/widgets.dart';

/// Queues widget deep links until the Flutter navigator is resumed.
class WidgetNavigationQueue {
  Uri? _pending;

  void enqueue(Uri uri) {
    // A generic launcher wake-up must not replace a pending widget action.
    if (_pending != null && uri.host == 'open_app') return;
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
