import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

/// A border around the [child] that the match waits for. It swells and fades
/// again and again, so that it is noticed from the other end of the table. For
/// people who want less motion, it stands still at its strongest.
class const WaitingRing({
  required final Widget child,

  /// Whether the match waits. Without it, only the [child] is there.
  final bool isOn = true,

  /// The color of the border, if it is not that of a question.
  final Color? color,

  /// The corners of the [child].
  final BorderRadius corners = .zero,

  /// How far it also shines around the [child], which finds one card among many.
  /// Leave it at 0 where something cuts off what is outside of the [child].
  final double reach = 0,
  super.key,
}) extends StatefulWidget {
  @override
  State<WaitingRing> createState() => _WaitingRingState();
}

class _WaitingRingState extends State<WaitingRing>
    with SingleTickerProviderStateMixin {
  // It rests between two pulses. That is calmer than one without end, and no
  // frames are drawn while a player thinks and nothing changes.
  static const _rest = Duration(milliseconds: 500);

  late final AnimationController _pulse =
      AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 1100),
      )..addStatusListener((status) {
        if (status.isCompleted) _timer = Timer(_rest, _beat);
      });
  Timer? _timer;
  bool _isBeating = false;

  void _beat() {
    _timer?.cancel();
    _pulse.forward(from: 0);
  }

  void _sync() {
    final beats = widget.isOn && !MediaQuery.disableAnimationsOf(context);
    if (beats == _isBeating) return;
    _isBeating = beats;
    if (beats) return _beat();
    _timer?.cancel();
    _pulse.reset();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(WaitingRing oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
    // A new color is news, so it does not wait for the next pulse.
    if (_isBeating && oldWidget.color != widget.color) _beat();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _RingPainter? painter({required bool isBehind}) => widget.isOn
        ? _RingPainter(
            pulse: _pulse,
            isStill: !_isBeating,
            color: widget.color ?? context.colors.ember,
            corners: widget.corners,
            reach: widget.reach,
            isBehind: isBehind,
          )
        : null;
    return CustomPaint(
      painter: widget.reach > 0 ? painter(isBehind: true) : null,
      foregroundPainter: painter(isBehind: false),
      child: widget.child,
    );
  }
}

class _RingPainter({
  required final Animation<double> pulse,
  required final bool isStill,
  required final Color color,
  required final BorderRadius corners,
  required final double reach,

  /// Whether this is the shine around the child, and not the border on it.
  required final bool isBehind,
}) extends CustomPainter {
  this : super(repaint: pulse);

  @override
  void paint(Canvas canvas, Size size) {
    final strength = isStill ? 1.0 : math.sin(math.pi * pulse.value);
    final edge = corners.toRRect(Offset.zero & size);
    if (isBehind) {
      canvas.drawRRect(
        edge.inflate(reach / 2 * strength),
        Paint()
          ..color = color.withValues(alpha: 0.9 * strength)
          ..maskFilter = .blur(.normal, reach / 3),
      );
      return;
    }
    final width = 2 + (reach > 0 ? 5 : 3) * strength;
    Paint line(double width, double alpha) => Paint()
      ..style = .stroke
      ..strokeWidth = width
      ..color = color.withValues(alpha: alpha);
    canvas
      ..save()
      // All of it is inside: what is around it may be cut off.
      ..clipRRect(edge)
      ..drawRRect(
        edge,
        line(20, 0.55 * strength)..maskFilter = const .blur(.normal, 7),
      )
      ..drawRRect(edge.deflate(width / 2), line(width, 0.4 + 0.6 * strength))
      ..restore();
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.isStill != isStill ||
      old.color != color ||
      old.corners != corners ||
      old.reach != reach;
}
