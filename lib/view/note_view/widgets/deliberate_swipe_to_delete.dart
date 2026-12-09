import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

/// Swipe-to-delete wrapper that rejects vertical/diagonal scrolling and
/// wrong-direction drags before competing in the gesture arena.
class DeliberateSwipeToDelete extends StatefulWidget {
  const DeliberateSwipeToDelete({
    super.key,
    required this.child,
    required this.background,
    required this.confirmDismiss,
    required this.onDismissed,
  });

  final Widget child;
  final Widget background;
  final Future<bool> Function() confirmDismiss;
  final VoidCallback onDismissed;

  @override
  State<DeliberateSwipeToDelete> createState() =>
      _DeliberateSwipeToDeleteState();
}

class _DeliberateSwipeToDeleteState extends State<DeliberateSwipeToDelete>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _busy = false;
  double _dragWidth = 320.0;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _handleDragStart() {
    if (_busy || !mounted) return;
    final boxWidth = context.size?.width;
    if (boxWidth != null && boxWidth > 0) {
      _dragWidth = boxWidth;
    }
  }

  void _handleDragUpdate(double forwardDelta) {
    if (_busy || !mounted) return;
    final width = _dragWidth > 0 ? _dragWidth : 320.0;
    _controller.value =
        (_controller.value + forwardDelta / width).clamp(0.0, 1.0);
  }

  Future<void> _handleDragEnd(double forwardVelocity) async {
    if (_busy || !mounted) return;
    final progress = _controller.value;
    final shouldConfirm =
        progress >= 0.42 || (forwardVelocity >= 900.0 && progress >= 0.22);
    if (!shouldConfirm) {
      unawaited(_controller.animateTo(0.0, curve: Curves.easeOut));
      return;
    }

    _busy = true;
    try {
      final confirmed = await widget.confirmDismiss();
      if (!mounted) return;
      if (confirmed) {
        await _controller.animateTo(1.0, curve: Curves.easeOut);
        if (mounted) {
          widget.onDismissed();
        }
      } else {
        await _controller.animateTo(0.0, curve: Curves.easeOut);
      }
    } finally {
      if (mounted) {
        _busy = false;
      }
    }
  }

  void _handleDragCancel() {
    if (_busy || !mounted) return;
    unawaited(_controller.animateTo(0.0, curve: Curves.easeOut));
  }

  @override
  Widget build(BuildContext context) {
    final towardLeft = Directionality.of(context) != TextDirection.rtl;
    return RawGestureDetector(
      behavior: HitTestBehavior.translucent,
      gestures: <Type, GestureRecognizerFactory>{
        _DeliberateSwipeHorizontalRecognizer:
            GestureRecognizerFactoryWithHandlers<
                _DeliberateSwipeHorizontalRecognizer>(
          () => _DeliberateSwipeHorizontalRecognizer(
            towardLeft: towardLeft,
            onStart: _handleDragStart,
            onUpdate: _handleDragUpdate,
            onEnd: _handleDragEnd,
            onCancel: _handleDragCancel,
          ),
          (_DeliberateSwipeHorizontalRecognizer instance) {
            instance
              ..towardLeft = towardLeft
              ..onStart = _handleDragStart
              ..onUpdate = _handleDragUpdate
              ..onEnd = _handleDragEnd
              ..onCancel = _handleDragCancel;
          },
        ),
      },
      child: AnimatedBuilder(
        animation: _controller,
        child: widget.child,
        builder: (context, child) {
          final progress = _controller.value;
          if (progress == 0.0) {
            return child!;
          }
          return ClipRect(
            child: Stack(
              children: [
                Positioned.fill(child: widget.background),
                FractionalTranslation(
                  translation: Offset((towardLeft ? -1.0 : 1.0) * progress, 0),
                  child: child,
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _DeliberateSwipeHorizontalRecognizer
    extends OneSequenceGestureRecognizer {
  _DeliberateSwipeHorizontalRecognizer({
    required this.towardLeft,
    this.onStart,
    this.onUpdate,
    this.onEnd,
    this.onCancel,
  });

  bool towardLeft;
  VoidCallback? onStart;
  ValueChanged<double>? onUpdate;
  ValueChanged<double>? onEnd;
  VoidCallback? onCancel;

  int? _activePointer;
  Offset _startPosition = Offset.zero;
  Offset _lastPosition = Offset.zero;
  bool _accepted = false;
  bool _arenaClosed = false;
  VelocityTracker? _velocityTracker;

  double get _swipeSign => towardLeft ? -1.0 : 1.0;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    if (_activePointer != null) return;
    startTrackingPointer(event.pointer, event.transform);
    _activePointer = event.pointer;
    _startPosition = event.position;
    _lastPosition = event.position;
    _accepted = false;
    _arenaClosed = false;
    _velocityTracker = VelocityTracker.withKind(event.kind)
      ..addPosition(event.timeStamp, event.position);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event.pointer != _activePointer) return;

    if (event is PointerMoveEvent) {
      _velocityTracker?.addPosition(event.timeStamp, event.position);
      if (_accepted) {
        final delta = (event.position.dx - _lastPosition.dx) * _swipeSign;
        _lastPosition = event.position;
        onUpdate?.call(delta);
        return;
      }

      _lastPosition = event.position;
      final dx = event.position.dx - _startPosition.dx;
      final dy = event.position.dy - _startPosition.dy;
      final absDx = dx.abs();
      final absDy = dy.abs();
      final forwardDx = dx * _swipeSign;

      if (absDy >= 12.0 ||
          forwardDx < -12.0 ||
          (absDx >= 10.0 && absDy > absDx * 0.45)) {
        resolve(GestureDisposition.rejected);
        if (_arenaClosed) {
          final pointer = event.pointer;
          _reset();
          stopTrackingPointer(pointer);
        }
        return;
      }

      if (forwardDx >= 28.0 && absDy <= forwardDx * 0.38) {
        _accepted = true;
        resolve(GestureDisposition.accepted);
        onStart?.call();
        onUpdate?.call(forwardDx);
      }
      return;
    }

    if (event is PointerUpEvent) {
      _velocityTracker?.addPosition(event.timeStamp, event.position);
      final velocityX = _velocityTracker?.getVelocity().pixelsPerSecond.dx ?? 0;
      final wasAccepted = _accepted;
      final pointer = event.pointer;
      if (!wasAccepted) {
        resolve(GestureDisposition.rejected);
      }
      _reset();
      stopTrackingPointer(pointer);
      if (wasAccepted) {
        onEnd?.call(velocityX * _swipeSign);
      }
      return;
    }

    if (event is PointerCancelEvent) {
      final wasAccepted = _accepted;
      final pointer = event.pointer;
      if (!wasAccepted) {
        resolve(GestureDisposition.rejected);
      }
      _reset();
      stopTrackingPointer(pointer);
      if (wasAccepted) {
        onCancel?.call();
      }
    }
  }

  @override
  void acceptGesture(int pointer) {
    if (pointer != _activePointer) return;
    _arenaClosed = true;
    if (_accepted) return;
    final forwardDx = (_lastPosition.dx - _startPosition.dx) * _swipeSign;
    final absDy = (_lastPosition.dy - _startPosition.dy).abs();
    if (forwardDx >= 28.0 && absDy <= forwardDx * 0.38) {
      _accepted = true;
      onStart?.call();
      onUpdate?.call(forwardDx);
    }
  }

  @override
  void rejectGesture(int pointer) {
    if (pointer != _activePointer) return;
    final wasAccepted = _accepted;
    _reset();
    stopTrackingPointer(pointer);
    if (wasAccepted) {
      onCancel?.call();
    }
  }

  void _reset() {
    _activePointer = null;
    _accepted = false;
    _arenaClosed = false;
    _velocityTracker = null;
  }

  @override
  void didStopTrackingLastPointer(int pointer) {}

  @override
  String get debugDescription => 'deliberate_swipe_horizontal';
}
