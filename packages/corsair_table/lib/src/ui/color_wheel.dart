import 'dart:math' as math;

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// The colors of a card as printed ones show them: a hexagon in which each color
/// has a place of its own, so that they can be told apart without seeing colors.
class const ColorWheel({
  required final Set<CardColor> colors,
  required final double size,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => CustomPaint(
    size: .square(size),
    painter: ColorWheelPainter(colors: colors),
  );
}

/// Paints a [ColorWheel]. It is dark by day, too, like that of a printed card.
class const ColorWheelPainter({required final Set<CardColor> colors})
    extends CustomPainter {
  static const _dark = Color(0xFF17130F);
  static const _line = Color(0xFF8F8A84);

  static Color _paintOf(CardColor color) => switch (color) {
    .red => const Color(0xFFE0273A),
    .green => const Color(0xFF12A070),
    .blue => const Color(0xFF1E88D2),
    .purple => const Color(0xFFA64FAE),
    .black => const Color(0xFF85898F),
    .yellow => const Color(0xFFF7E02E),
  };

  @override
  void paint(Canvas canvas, Size size) {
    final radius = size.shortestSide / 2;
    Offset corner(int index, double radius) =>
        .fromDirection((index * 2 - 3) * math.pi / 6, radius);
    final line = Paint()
      ..color = _line
      ..style = .stroke
      ..strokeWidth = math.max(0.5, radius * 0.05);
    canvas
      ..translate(size.width / 2, size.height / 2)
      ..drawPath(
        Path()
          ..addPolygon([for (var i = 0; i < 6; i++) corner(i, radius)], true),
        Paint()..color = _dark,
      );
    // From the top to the right, in the order of the colors.
    for (final color in CardColor.values) {
      final part = Path()
        ..addPolygon([
          corner(color.index, radius * 0.2),
          corner(color.index, radius * 0.9),
          corner(color.index + 1, radius * 0.9),
          corner(color.index + 1, radius * 0.2),
        ], true);
      if (colors.contains(color)) {
        canvas.drawPath(part, Paint()..color = _paintOf(color));
      }
      canvas.drawPath(part, line);
    }
  }

  @override
  bool shouldRepaint(ColorWheelPainter old) => !setEquals(old.colors, colors);
}
