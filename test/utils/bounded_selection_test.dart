import 'dart:math';
import 'package:flutter_test/flutter_test.dart';
import 'package:clock_analog/utils/bounded_selection.dart';

void main() {
  test('matches stable full sort for seeded randomized values', () {
    final random = Random(42);
    final values = List<int>.generate(1000, (_) => random.nextInt(31));
    for (final limit in [0, 1, 2, 10, 100, 2000]) {
      final expected = values.asMap().entries.toList()
        ..sort((a, b) => a.value == b.value
            ? a.key.compareTo(b.key)
            : a.value.compareTo(b.value));
      final want = expected.take(limit).map((entry) => entry.value).toList();
      expect(boundedSorted(values, limit, (a, b) => a.compareTo(b)), want);
    }
  });

  test('keeps input order for ties', () {
    final values = ['a', 'b', 'c', 'd'];
    expect(boundedSorted(values, 3, (_, __) => 0), ['a', 'b', 'c']);
  });

  test('comparison count is bounded for large input and small k', () {
    var comparisons = 0;
    final values = List<int>.generate(10000, (i) => 10000 - i);
    final result = boundedSorted(values, 8, (a, b) {
      comparisons++;
      return a.compareTo(b);
    });
    expect(result, [1, 2, 3, 4, 5, 6, 7, 8]);
    expect(comparisons, lessThan(10000 * 20));
  });
}
