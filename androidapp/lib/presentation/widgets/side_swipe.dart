import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Lets [child] be dragged sideways. Let go past [threshold] (or flick) and
/// [onSwipeLeft] / [onSwipeRight] runs; either way it springs back. Only
/// directions with a callback move.
class SideSwipe extends StatefulWidget {
  final Widget child;
  final VoidCallback? onSwipeLeft;
  final VoidCallback? onSwipeRight;
  final double threshold;

  /// Drawn behind [child] while it's dragged; [progress] is 0–1 toward the
  /// threshold, [toRight] the drag's direction.
  final Widget Function(double progress, bool toRight)? background;

  /// Fades [child] as it moves (for content that slides out of the way).
  final bool fade;

  const SideSwipe({
    super.key,
    required this.child,
    this.onSwipeLeft,
    this.onSwipeRight,
    this.threshold = 80,
    this.background,
    this.fade = false,
  });

  @override
  State<SideSwipe> createState() => _SideSwipeState();
}

class _SideSwipeState extends State<SideSwipe>
    with SingleTickerProviderStateMixin {
  double _dx = 0;
  double _settleFrom = 0;
  bool _armed = false;
  late final AnimationController _settle =
      AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 260),
      )..addListener(() {
        setState(() {
          _dx =
              _settleFrom * (1 - Curves.easeOutCubic.transform(_settle.value));
        });
      });

  @override
  void dispose() {
    _settle.dispose();
    super.dispose();
  }

  void _update(DragUpdateDetails d) {
    _settle.stop();
    var dx = _dx + d.delta.dx;
    if (widget.onSwipeLeft == null && dx < 0) dx = 0;
    if (widget.onSwipeRight == null && dx > 0) dx = 0;
    // Resists past the threshold
    final limit = widget.threshold * 1.6;
    dx = dx.clamp(-limit, limit);
    final armed = dx.abs() >= widget.threshold;
    if (armed && !_armed) HapticFeedback.selectionClick();
    setState(() {
      _dx = dx;
      _armed = armed;
    });
  }

  void _end(DragEndDetails d) {
    final velocity = d.primaryVelocity ?? 0;
    if ((_dx <= -widget.threshold || velocity < -700) &&
        widget.onSwipeLeft != null) {
      if (!_armed) HapticFeedback.selectionClick();
      widget.onSwipeLeft!();
    } else if ((_dx >= widget.threshold || velocity > 700) &&
        widget.onSwipeRight != null) {
      if (!_armed) HapticFeedback.selectionClick();
      widget.onSwipeRight!();
    }
    _springBack();
  }

  void _springBack() {
    _armed = false;
    _settleFrom = _dx;
    _settle.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final progress = (_dx.abs() / widget.threshold).clamp(0.0, 1.0);
    Widget moved = Transform.translate(
      offset: Offset(_dx, 0),
      child: widget.fade
          ? Opacity(opacity: 1 - progress * 0.6, child: widget.child)
          : widget.child,
    );
    if (widget.background != null && _dx != 0) {
      final strip = ClipRect(child: widget.background!(progress, _dx > 0));
      moved = Stack(
        children: [
          if (_dx > 0)
            Positioned(left: 0, top: 0, bottom: 0, width: _dx, child: strip)
          else
            Positioned(right: 0, top: 0, bottom: 0, width: -_dx, child: strip),
          moved,
        ],
      );
    }
    return GestureDetector(
      onHorizontalDragUpdate: _update,
      onHorizontalDragEnd: _end,
      onHorizontalDragCancel: _springBack,
      child: moved,
    );
  }
}
