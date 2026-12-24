/// Serializes capture requests and coalesces duplicate deliveries while pending.
class QuickNoteActionQueue {
  Future<void> _tail = Future<void>.value();
  final Map<String, Future<void>> _pending = {};

  Future<void> run(String key, Future<void> Function() action) {
    final pending = _pending[key];
    if (pending != null) return pending;
    late final Future<void> result;
    result = _tail.then((_) => action()).whenComplete(() {
      if (identical(_pending[key], result)) _pending.remove(key);
    });
    _pending[key] = result;
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return result;
  }
}
