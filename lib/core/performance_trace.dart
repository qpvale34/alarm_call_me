import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';

/// A timing span that is visible in Flutter DevTools/Perfetto profile traces.
///
/// Spans are object based so concurrent operations with the same name (for
/// example coverage reconciliation for multiple notes) cannot overwrite each
/// other's stopwatch.
class PerformanceSpan {
  PerformanceSpan._(this.name, Map<String, Object?> arguments)
      : _stopwatch = Stopwatch()..start(),
        _timelineTask = kReleaseMode ? null : developer.TimelineTask() {
    _timelineTask?.start(name, arguments: arguments);
  }

  final String name;
  final Stopwatch _stopwatch;
  final developer.TimelineTask? _timelineTask;
  bool _isEnded = false;

  int end({Map<String, Object?> arguments = const {}}) {
    if (_isEnded) {
      return _stopwatch.elapsedMilliseconds;
    }
    _isEnded = true;
    _stopwatch.stop();
    final elapsedMs = _stopwatch.elapsedMilliseconds;
    PerformanceTrace.record(name, elapsedMs);
    if (!kReleaseMode) {
      _timelineTask?.finish(
        arguments: <String, Object?>{
          ...arguments,
          'elapsed_ms': elapsedMs,
        },
      );
      developer.log(
        '⏱️ [$name] ${elapsedMs}ms',
        name: 'NoteCaller.Performance',
      );
    }
    return elapsedMs;
  }
}

/// Lightweight timing helper enabled for debug and profile investigations.
class PerformanceTrace {
  static const maxSamplesPerMetric = 128;
  static const maxMetrics = 32;
  static final Map<String, List<int>> _samples = {};

  static void record(String name, int elapsedMs) {
    if (!_samples.containsKey(name) && _samples.length >= maxMetrics) {
      _samples.remove(_samples.keys.first);
    }
    final values = _samples.putIfAbsent(name, () => []);
    if (values.length == maxSamplesPerMetric) values.removeAt(0);
    values.add(elapsedMs < 0 ? 0 : elapsedMs);
  }

  static PerformanceSummary? summary(String name) {
    final samples = _samples[name];
    if (samples == null || samples.isEmpty) return null;
    final sorted = List<int>.of(samples)..sort();
    int quantile(double p) => sorted[(sorted.length * p).ceil() - 1];
    return PerformanceSummary(
        count: samples.length,
        lastMs: samples.last,
        p50Ms: quantile(.5),
        p95Ms: quantile(.95));
  }

  @visibleForTesting
  static void reset() => _samples.clear();
  static PerformanceSpan start(
    String name, {
    Map<String, Object?> arguments = const {},
  }) {
    return PerformanceSpan._(name, arguments);
  }

  static Future<T> measure<T>(
    String name,
    Future<T> Function() operation, {
    Map<String, Object?> arguments = const {},
  }) async {
    final span = start(name, arguments: arguments);
    try {
      return await operation();
    } finally {
      span.end();
    }
  }
}

class PerformanceSummary {
  const PerformanceSummary(
      {required this.count,
      required this.lastMs,
      required this.p50Ms,
      required this.p95Ms});
  final int count;
  final int lastMs;
  final int p50Ms;
  final int p95Ms;
}
