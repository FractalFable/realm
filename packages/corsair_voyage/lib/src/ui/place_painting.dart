import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';

/// Draws the [shapes] of a place where the square from -1 to 1 is the picture.
void paintPlace(Canvas canvas, List<PlaceShape> shapes) {
  for (final shape in shapes) {
    final paint = Paint()..color = Color(shape.color);
    if (shape.stroke > 0) {
      paint
        ..style = .stroke
        ..strokeWidth = shape.stroke
        ..strokeCap = .round
        ..strokeJoin = .round;
    }
    if (shape.blur > 0) {
      paint.maskFilter = .blur(.normal, shape.blur);
    }
    canvas.drawPath(_paths[shape] ??= _pathOf(shape.path), paint);
  }
}

/// The map paints hundreds of shapes, again and again while it scrolls.
final _paths = Expando<Path>();

Path _pathOf(List<PathStep> steps) {
  final path = Path();
  for (final (:kind, points: p) in steps) {
    switch (kind) {
      case 'M':
        path.moveTo(p[0], p[1]);
      case 'L':
        path.lineTo(p[0], p[1]);
      case 'Q':
        path.quadraticBezierTo(p[0], p[1], p[2], p[3]);
      case 'C':
        path.cubicTo(p[0], p[1], p[2], p[3], p[4], p[5]);
      default:
        path.close();
    }
  }
  return path;
}

/// Paints what is in the [air] in front of a scene.
class AirPainter extends CustomPainter {
  /// Creates an [AirPainter].
  const AirPainter({required this.air, required this.seed});

  /// What there is.
  final PlaceAir air;

  /// Decides where.
  final int seed;

  static const _white = Color(0xFFFFFFFF);

  @override
  void paint(Canvas canvas, Size size) {
    final random = math.Random(seed);
    Offset anywhere([double height = 1]) => Offset(
      random.nextDouble() * size.width,
      random.nextDouble() * size.height * height,
    );
    final unit = size.height / 100;
    final some = size.width * size.height / (unit * unit) / 100;
    switch (air) {
      case .clear:
        break;
      case .snow:
        for (var i = 0; i < some * 0.9; i++) {
          canvas.drawCircle(
            anywhere(),
            unit * (0.25 + random.nextDouble() * 0.55),
            Paint()
              ..color = _white.withValues(
                alpha: 0.5 + random.nextDouble() * 0.45,
              ),
          );
        }
      case .fog:
        for (var i = 0; i < 7; i++) {
          canvas.drawOval(
            Rect.fromCenter(
              center: Offset(
                random.nextDouble() * size.width,
                size.height * (0.4 + 0.08 * i),
              ),
              width: size.width * (0.4 + random.nextDouble() * 0.4),
              height: unit * 9,
            ),
            Paint()
              ..color = const Color(0x4DDDE3EE)
              ..maskFilter = .blur(.normal, unit * 4),
          );
        }
      case .storm:
        _paintStorm(canvas, size, random, unit, some);
      case .bubbles:
        for (var i = 0; i < some * 0.14; i++) {
          final center = anywhere(0.9);
          final radius = unit * (1.2 + random.nextDouble() * 3.4);
          canvas
            ..drawCircle(
              center,
              radius,
              Paint()..color = const Color(0x24FFFFFF),
            )
            ..drawCircle(
              center,
              radius,
              Paint()
                ..color = const Color(0x99FFFFFF)
                ..style = .stroke
                ..strokeWidth = unit * 0.25,
            )
            ..drawCircle(
              center + Offset(-radius, -radius) * 0.4,
              radius * 0.16,
              Paint()..color = const Color(0xCCFFFFFF),
            );
        }
      case .petals:
        for (var i = 0; i < some * 0.35; i++) {
          final at = anywhere();
          canvas
            ..save()
            ..translate(at.dx, at.dy)
            ..rotate(random.nextDouble() * math.pi)
            ..drawOval(
              Rect.fromCenter(
                center: .zero,
                width: unit * 1.9,
                height: unit * 0.95,
              ),
              Paint()
                ..color = Color(random.nextBool() ? 0xE6FFC2D6 : 0xE6FF9DBD),
            )
            ..restore();
        }
      case .embers:
        for (var i = 0; i < some * 0.35; i++) {
          canvas.drawCircle(
            anywhere(),
            unit * (0.2 + random.nextDouble() * 0.45),
            Paint()..color = Color(random.nextBool() ? 0xE6FF9A3C : 0xE6FFD166),
          );
        }
    }
  }

  void _paintStorm(
    Canvas canvas,
    Size size,
    math.Random random,
    double unit,
    double some,
  ) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.Gradient.linear(
          .zero,
          Offset(0, size.height * 0.7),
          const [Color(0xCC1A2030), Color(0x331A2030)],
        ),
    );
    final bolt = Path();
    for (final x in [0.12, 0.5, 0.93]) {
      var at = Offset(size.width * x, 0);
      bolt.moveTo(at.dx, at.dy);
      for (var i = 0; i < 6; i++) {
        at += Offset((random.nextDouble() - 0.5) * unit * 14, unit * 7.5);
        bolt.lineTo(at.dx, at.dy);
      }
    }
    canvas
      ..drawPath(
        bolt,
        Paint()
          ..color = const Color(0x88BFD4FF)
          ..style = .stroke
          ..strokeWidth = unit * 2.4
          ..maskFilter = .blur(.normal, unit * 1.4),
      )
      ..drawPath(
        bolt,
        Paint()
          ..color = const Color(0xFFF4F7FF)
          ..style = .stroke
          ..strokeJoin = .round
          ..strokeWidth = unit * 0.6,
      );
    final rain = Paint()
      ..color = const Color(0x55CFE0F5)
      ..strokeWidth = unit * 0.25;
    for (var i = 0; i < some * 0.8; i++) {
      final at = Offset(
        random.nextDouble() * size.width,
        random.nextDouble() * size.height,
      );
      canvas.drawLine(at, at + Offset(-unit * 1.4, unit * 5), rain);
    }
  }

  @override
  bool shouldRepaint(AirPainter old) => old.air != air || old.seed != seed;
}
