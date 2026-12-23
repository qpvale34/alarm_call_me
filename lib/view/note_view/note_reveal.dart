import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// Each return from a note is distinct, even when reopening the same ID.
class NoteReveal {
  NoteReveal(this.id);
  final String id;
}

class NoteRevealScope extends InheritedWidget {
  const NoteRevealScope({
    super.key,
    required this.request,
    required this.onReveal,
    this.onShowActiveTab,
    required super.child,
  });

  final NoteReveal? request;
  final ValueChanged<String> onReveal;
  final VoidCallback? onShowActiveTab;

  static NoteRevealScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<NoteRevealScope>();

  @override
  bool updateShouldNotify(NoteRevealScope oldWidget) =>
      request != oldWidget.request ||
      onReveal != oldWidget.onReveal ||
      onShowActiveTab != oldWidget.onShowActiveTab;
}

/// Locate an item without creating a GlobalKey or measuring every note.
/// The grid has exact row offsets. For a lazy list, narrow the search with
/// the actual offsets of the currently laid-out range, then center the card.
class NoteLocator {
  final scroll = ScrollController();
  final sliverKey = GlobalKey();

  Future<bool> reveal(int? Function() currentIndex) async {
    double lower = 0;
    double upper = double.infinity;
    for (var attempt = 0; attempt < 16; attempt++) {
      await WidgetsBinding.instance.endOfFrame;
      final index = currentIndex();
      if (index == null || !scroll.hasClients) return false;
      final sliver = sliverKey.currentContext?.findRenderObject();
      if (sliver is! RenderSliverMultiBoxAdaptor) return false;
      final first = sliver.firstChild;
      final last = sliver.lastChild;
      if (first == null || last == null) return false;
      final firstIndex = sliver.indexOf(first);
      final lastIndex = sliver.indexOf(last);
      final position = scroll.position;
      if (index >= firstIndex && index <= lastIndex) {
        RenderBox? card = first;
        while (card != null && sliver.indexOf(card) != index) {
          card = sliver.childAfter(card);
        }
        if (card == null) return false;
        await position.ensureVisible(
          card,
          alignment: card.size.height > position.viewportDimension ? 0 : 0.5,
        );
        return currentIndex() == index;
      }

      double offset;
      if (sliver is RenderSliverGrid) {
        offset = sliver.gridDelegate
            .getLayout(sliver.constraints)
            .getGeometryForChildIndex(index)
            .scrollOffset;
      } else {
        final start = sliver.childScrollOffset(first)!;
        final end = sliver.childScrollOffset(last)! + last.size.height;
        final mean = (end - start) / (lastIndex - firstIndex + 1);
        if (index < firstIndex) {
          upper = start;
        } else {
          lower = end;
        }
        offset = start + (index - firstIndex) * mean;
        if (upper.isFinite && (offset <= lower || offset >= upper)) {
          offset = (lower + upper) / 2;
        }
      }
      final next = offset
          .clamp(position.minScrollExtent, position.maxScrollExtent)
          .toDouble();
      if (next == position.pixels) return false;
      scroll.jumpTo(next);
    }
    return false;
  }
}

class NoteGlow extends StatelessWidget {
  static const _pulses = 2;
  static const duration = Duration(seconds: _pulses);

  const NoteGlow({super.key, required this.animation, required this.color});
  final Animation<double> animation;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: animation,
        builder: (context, _) {
          final intensity = reducedMotion
              ? 1.0
              : math.sin(animation.value * math.pi * _pulses).abs();
          return DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                  color: color.withValues(alpha: intensity), width: 2),
              boxShadow: [
                BoxShadow(
                  color: color.withValues(alpha: 0.6 * intensity),
                  blurStyle: BlurStyle.outer,
                  blurRadius: 10,
                  spreadRadius: 2,
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
