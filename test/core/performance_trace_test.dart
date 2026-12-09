import 'package:clock_analog/core/performance_trace.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(PerformanceTrace.reset);
  test('percentiles use a bounded recent sample window', () {
    for (var n = 1; n <= 200; n++) {
      PerformanceTrace.record('save', n);
    }
    final summary = PerformanceTrace.summary('save')!;
    expect(summary.count, 128);
    expect(summary.lastMs, 200);
    expect(summary.p50Ms, 136);
    expect(summary.p95Ms, 194);
    expect(PerformanceTrace.summary('unknown'), isNull);
  });
  test('a span ends once and metrics never retain unlimited names', () {
    final span = PerformanceTrace.start('save');
    span.end();
    span.end();
    expect(PerformanceTrace.summary('save')!.count, 1);
    for (var n = 0; n < 40; n++) {
      PerformanceTrace.record('metric$n', n);
    }
    expect(PerformanceTrace.summary('save'), isNull);
    expect(PerformanceTrace.summary('metric39'), isNotNull);
  });
}
