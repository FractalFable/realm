import 'dart:math' as math;

import 'package:flutter/widget_previews.dart';
import 'package:flutter/widgets.dart';

import '../theme/realm_colors.dart';
import '../theme/realm_theme.dart';

/// Hills with firs that fade into the mist, below a pale sun or a moon, with a
/// dragon far away in the sky. For the background of pages with little on them.
///
/// Only for the eye: screen readers skip it. It fills the room that it gets,
/// and the hills keep to the lower part.
class ForestScene extends StatelessWidget {
  /// Creates a forest behind [child].
  const ForestScene({super.key, this.child});

  /// What stands in front of the forest.
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final style = RealmStyle.of(context);
    // Ink has its own page, and no woods.
    if (style.isInk) return SizedBox.expand(child: child);
    return CustomPaint(
      painter: _ForestPainter(style.colors, isNight: style.brightness == .dark),
      isComplex: true,
      size: .infinite,
      child: child,
    );
  }
}

class _ForestPainter extends CustomPainter {
  const _ForestPainter(this.colors, {required this.isNight});

  final RealmColors colors;
  final bool isNight;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..drawRect(Offset.zero & size, Paint()..color = colors.ground);
    // The same trees on every screen, only more of them on a wide one.
    final random = math.Random(7);
    final unit = (size.height * 0.5).clamp(90.0, 260.0);
    final floor = size.height;

    final light = Offset(size.width * 0.76, floor - unit * 1.62);
    if (isNight) {
      final star = Paint()..color = colors.ink.withValues(alpha: 0.35);
      for (var i = 0; i < size.width / 22; i++) {
        canvas.drawCircle(
          Offset(
            random.nextDouble() * size.width,
            random.nextDouble() * (floor - unit),
          ),
          0.5 + random.nextDouble() * 0.8,
          star,
        );
      }
    }
    final glow = Color.lerp(
      colors.ground,
      isNight ? colors.ink : colors.ember,
      isNight ? 0.1 : 0.07,
    )!;
    canvas
      ..drawCircle(light, unit * 0.3, Paint()..color = glow)
      ..drawCircle(
        light,
        unit * 0.19,
        Paint()
          ..color = Color.lerp(
            colors.ground,
            isNight ? colors.ink : colors.emberSoft,
            isNight ? 0.62 : 0.9,
          )!,
      );
    _paintFlyer(canvas, light + Offset(-unit * 0.62, unit * 0.02), unit * 0.2);

    // From far to near: higher and paler, then lower and darker.
    const layers = 4;
    for (var i = 0; i < layers; i++) {
      final near = i / (layers - 1);
      final color = Color.lerp(
        colors.ground,
        isNight ? colors.leafSoft : colors.leaf,
        isNight ? 0.22 + 0.5 * near : 0.12 + 0.42 * near,
      )!;
      _paintRidge(
        canvas,
        size,
        random,
        base: floor - unit * (0.95 - 0.72 * near),
        swing: unit * (0.17 - 0.06 * near),
        tree: unit * (0.13 + 0.25 * near),
        color: color,
      );
    }
    canvas.restore();
  }

  void _paintRidge(
    Canvas canvas,
    Size size,
    math.Random random, {
    required double base,
    required double swing,
    required double tree,
    required Color color,
  }) {
    final (a, b) = (random.nextDouble() * 6, random.nextDouble() * 6);
    double ground(double x) =>
        base +
        swing * math.sin(x / (tree * 5.2) + a) +
        swing * 0.5 * math.sin(x / (tree * 2.3) + b);
    final path = Path()..moveTo(-tree, size.height + 1);
    for (var x = -tree; x <= size.width + tree; x += 6) {
      path.lineTo(x, ground(x));
    }
    path
      ..lineTo(size.width + tree, size.height + 1)
      ..close();
    for (var x = -tree * 0.4; x < size.width + tree * 0.4;) {
      // Groups of trees with clearings between them.
      final isClearing = math.sin(x / (tree * 3.1) + b) < -0.35;
      if (!isClearing) {
        final height = tree * (0.65 + random.nextDouble() * 0.6);
        _addFir(path, Offset(x, ground(x) + tree * 0.17), height);
      }
      x += tree * (0.2 + random.nextDouble() * 0.28);
    }
    canvas.drawPath(path, Paint()..color = color);
  }

  static void _addFir(Path path, Offset foot, double height) {
    const tiers = 4;
    final points = <Offset>[];
    for (var i = 0; i < tiers; i++) {
      final low = (i + 1) / tiers;
      final wide = height * 0.23 * math.pow(low, 0.8);
      final y = foot.dy - height + height * low * 0.94;
      points
        ..add(Offset(foot.dx + wide, y))
        ..add(Offset(foot.dx + wide * 0.42, y - height * 0.03));
    }
    path.addPolygon([
      foot - Offset(0, height),
      ...points,
      for (final Offset(:dx, :dy) in points.reversed)
        Offset(2 * foot.dx - dx, dy),
    ], true);
  }

  /// A dragon, but so far away that it is hardly more than a bird.
  void _paintFlyer(Canvas canvas, Offset at, double span) {
    final path = Path()
      // Left wing, body, right wing.
      ..moveTo(-1, -0.18)
      ..cubicTo(-0.72, -0.42, -0.4, -0.38, -0.12, -0.05)
      ..lineTo(0, -0.09)
      ..lineTo(0.1, -0.05)
      ..cubicTo(0.26, -0.46, 0.55, -0.6, 0.92, -0.5)
      ..quadraticBezierTo(0.72, -0.4, 0.68, -0.2)
      ..quadraticBezierTo(0.52, -0.26, 0.42, -0.04)
      ..quadraticBezierTo(0.28, -0.12, 0.17, 0.06)
      // The tail, with its leaf.
      ..cubicTo(0.35, 0.16, 0.55, 0.14, 0.74, 0.3)
      ..lineTo(0.86, 0.27)
      ..lineTo(0.8, 0.4)
      ..lineTo(0.7, 0.35)
      ..cubicTo(0.5, 0.24, 0.25, 0.27, 0, 0.1)
      // The neck and the head.
      ..cubicTo(-0.14, 0.06, -0.24, 0.12, -0.36, 0.13)
      ..lineTo(-0.5, 0.15)
      ..lineTo(-0.38, 0.05)
      ..cubicTo(-0.3, 0, -0.25, 0.02, -0.17, 0.02)
      ..quadraticBezierTo(-0.3, -0.16, -0.42, -0.08)
      ..quadraticBezierTo(-0.52, -0.24, -0.68, -0.14)
      ..quadraticBezierTo(-0.8, -0.24, -1, -0.18)
      ..close();
    canvas
      ..save()
      ..translate(at.dx, at.dy)
      ..scale(span)
      ..drawPath(
        path,
        Paint()
          ..color = Color.lerp(
            colors.ground,
            colors.leaf,
            isNight ? 0.4 : 0.45,
          )!,
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_ForestPainter old) =>
      old.colors != colors || old.isNight != isNight;
}

/// Shows the forest in the widget previewer.
@Preview(name: 'Forest', size: Size(360, 480))
Widget previewForestScene() =>
    RealmTheme(style: RealmStyle.neutral(), child: const ForestScene());

/// Shows the forest at night in the widget previewer.
@Preview(name: 'Forest at night', size: Size(360, 480))
Widget previewForestSceneAtNight() => RealmTheme(
  style: RealmStyle.neutral(brightness: .dark),
  child: const ForestScene(),
);
