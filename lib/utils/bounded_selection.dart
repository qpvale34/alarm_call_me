/// Returns the first [limit] items in ascending [comparator] order.
///
/// Selection is O(n log k), with a final O(k log k) ordering pass. Equal
/// comparator values retain their input order.
List<T> boundedSorted<T>(
  Iterable<T> input,
  int limit,
  Comparator<T> comparator,
) {
  if (limit <= 0) return <T>[];
  final heap = <_Indexed<T>>[];
  var index = 0;
  for (final value in input) {
    final candidate = _Indexed(value, index++);
    if (heap.length < limit) {
      heap.add(candidate);
      _siftUp(heap, heap.length - 1, comparator);
    } else if (_compare(candidate, heap.first, comparator) < 0) {
      heap[0] = candidate;
      _siftDown(heap, 0, comparator);
    }
  }
  heap.sort((a, b) => _compare(a, b, comparator));
  return heap.map((entry) => entry.value).toList(growable: false);
}

class _Indexed<T> {
  const _Indexed(this.value, this.index);
  final T value;
  final int index;
}

int _compare<T>(_Indexed<T> a, _Indexed<T> b, Comparator<T> comparator) {
  final result = comparator(a.value, b.value);
  return result != 0 ? result : a.index.compareTo(b.index);
}

void _siftUp<T>(List<_Indexed<T>> heap, int child, Comparator<T> comparator) {
  while (child > 0) {
    final parent = (child - 1) ~/ 2;
    if (_compare(heap[parent], heap[child], comparator) >= 0) break;
    final temp = heap[parent];
    heap[parent] = heap[child];
    heap[child] = temp;
    child = parent;
  }
}

void _siftDown<T>(
    List<_Indexed<T>> heap, int parent, Comparator<T> comparator) {
  while (true) {
    final left = parent * 2 + 1;
    if (left >= heap.length) return;
    var largest = left;
    final right = left + 1;
    if (right < heap.length &&
        _compare(heap[right], heap[left], comparator) > 0) {
      largest = right;
    }
    if (_compare(heap[parent], heap[largest], comparator) >= 0) return;
    final temp = heap[parent];
    heap[parent] = heap[largest];
    heap[largest] = temp;
    parent = largest;
  }
}
