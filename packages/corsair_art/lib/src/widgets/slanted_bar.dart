import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

/// A share as a bar with slanted ends: full color for what is certain, and
/// stripes for what may be luck. The number stands beside it.
class const SlantedBar({
  /// From 0 to 1.
  required final double value,
  required final Color color,
  final bool isStriped = false,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => CustomPaint(
    size: const Size(.infinity, 12),
    painter: SlantedBarPainter(
      value: value,
      color: color,
      track: context.colors.sunken,
      isStriped: isStriped,
    ),
  );
}

/// Draws a [SlantedBar].
@visibleForTesting
class const SlantedBarPainter({
  required final double value,
  required final Color color,
  required final Color track,
  required final bool isStriped,
}) extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final Size(:width, :height) = size;
    final slant = height * 0.6;
    Path until(double end) => Path()
      ..addPolygon([
        Offset(slant, 0),
        Offset(end, 0),
        Offset(end - slant, height),
        Offset(0, height),
      ], true);
    canvas.drawPath(until(width), Paint()..color = track);
    if (value <= 0) return;
    // Never less than can be seen.
    final full = until(math.max(width * value, slant * 2));
    if (!isStriped) {
      canvas.drawPath(full, Paint()..color = color);
      return;
    }
    canvas
      ..save()
      ..clipPath(full)
      ..drawPath(full, Paint()..color = color.withValues(alpha: 0.3));
    final stripe = Paint()
      ..color = color
      ..strokeWidth = 4;
    for (var x = -height; x < width * value + height; x += 10) {
      canvas.drawLine(Offset(x, height), Offset(x + height, 0), stripe);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(SlantedBarPainter old) =>
      old.value != value ||
      old.color != color ||
      old.track != track ||
      old.isStriped != isStriped;
}
