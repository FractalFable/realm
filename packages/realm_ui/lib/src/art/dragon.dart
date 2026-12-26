import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/widget_previews.dart';
import 'package:flutter/widgets.dart';

import '../theme/realm_theme.dart';

/// A small dragon that sleeps curled up. Nothing to do, all is quiet.
///
/// Only for the eye: screen readers skip it.
class SleepingDragon extends StatelessWidget {
  /// Creates a dragon that is [width] wide, and half as high.
  const SleepingDragon({super.key, this.width = 180});

  /// How wide the dragon is.
  final double width;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return ExcludeSemantics(
      child: CustomPaint(
        size: Size(width, width / 2),
        painter: _DragonPainter(
          body: Color.lerp(colors.leaf, colors.surface, 0.12)!,
          wing: Color.lerp(colors.leaf, colors.surface, 0.4)!,
          detail: colors.surface,
        ),
      ),
    );
  }
}

class _DragonPainter extends CustomPainter {
  const _DragonPainter({
    required this.body,
    required this.wing,
    required this.detail,
  });

  final Color body;
  final Color wing;
  final Color detail;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..scale(size.width / 200);
    paintDragon(canvas, body: body, wing: wing, detail: detail);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_DragonPainter old) =>
      old.body != body || old.wing != wing || old.detail != detail;
}

/// Draws the dragon in a box of 200 by 100, lying on its lower edge. The parts
/// that are drawn into it, such as the closed eye, have the color [detail].
void paintDragon(
  Canvas canvas, {
  required Color body,
  required Color wing,
  required Color detail,
}) {
  final fill = Paint()..color = body;
  final line = Paint()
    ..color = detail
    ..style = .stroke
    ..strokeCap = .round
    ..strokeWidth = 1.6;

  // From the neck over the back to the tip of the tail, with half the
  // thickness at each point.
  const spine = [
    (36.0, 85.0, 5.0),
    (42.0, 73.0, 6.5),
    (54.0, 63.0, 9.0),
    (72.0, 65.0, 16.0),
    (98.0, 73.0, 24.0),
    (124.0, 77.0, 21.0),
    (146.0, 84.0, 14.0),
    (164.0, 91.0, 7.5),
    (180.0, 90.0, 5.0),
    (190.0, 81.0, 3.4),
    (188.0, 71.0, 2.2),
    (180.0, 69.0, 1.0),
  ];
  final back = <Offset>[];
  final belly = <Offset>[];
  for (var i = 0; i < spine.length - 1; i++) {
    for (var step = 0; step < 12; step++) {
      final t = step / 12;
      final (x, y, w) = _between(spine, i, t);
      final (x2, y2, _) = _between(spine, i, t + 0.01);
      final along = Offset(x2 - x, y2 - y);
      final side = Offset(along.dy, -along.dx) / along.distance * w;
      back.add(Offset(x, y) + side);
      belly.add(Offset(x, y) - side);
    }
  }
  final whole = Path()
    ..addPolygon([...back, ...belly.reversed], true)
    // The end of the tail is a leaf.
    ..addPath(_leaf(17, 7), const Offset(183, 69), matrix4: _turn(-2.7));
  canvas.drawPath(whole, fill);

  // Spikes, smaller toward both ends.
  for (var i = 14; i < back.length - 62; i += 6) {
    final along = back[i + 3] - back[i - 3];
    final up = Offset(along.dy, -along.dx) / along.distance;
    final high = 3 + 4 * math.sin(math.pi * i / back.length);
    canvas.drawPath(
      Path()..addPolygon([
        back[i - 3] - up * 2,
        back[i] + up * high + along / 4,
        back[i + 3] - up * 2,
      ], true),
      fill,
    );
  }

  _paintWing(canvas, wing, line);

  // The hind leg and the front paw, folded.
  canvas
    ..drawPath(
      Path()
        ..moveTo(122, 98)
        ..cubicTo(116, 74, 146, 68, 150, 88)
        ..cubicTo(151, 94, 146, 98, 140, 98),
      line,
    )
    ..drawPath(
      Path()
        ..moveTo(96, 98)
        ..lineTo(52, 98)
        ..cubicTo(46, 98, 45, 92, 51, 91)
        ..cubicTo(62, 90, 66, 86, 70, 78)
        ..close(),
      fill,
    );

  _paintHead(canvas, fill, line);
}

void _paintWing(Canvas canvas, Color wing, Paint line) {
  // Folded along the back, with the elbow in front and the tip behind.
  final shape = Path()
    ..moveTo(78, 72)
    ..cubicTo(72, 56, 76, 40, 90, 28)
    ..cubicTo(118, 28, 152, 46, 176, 62)
    ..quadraticBezierTo(158, 60, 150, 70)
    ..quadraticBezierTo(138, 64, 126, 76)
    ..quadraticBezierTo(114, 68, 100, 80)
    ..quadraticBezierTo(90, 74, 78, 72)
    ..close();
  canvas
    ..drawPath(shape, Paint()..color = wing)
    ..drawPath(
      Path()
        ..moveTo(90, 28)
        ..quadraticBezierTo(128, 42, 150, 70)
        ..moveTo(90, 28)
        ..quadraticBezierTo(114, 46, 126, 76)
        ..moveTo(90, 28)
        ..quadraticBezierTo(98, 52, 100, 80),
      line,
    )
    ..drawPath(shape, line);
}

void _paintHead(Canvas canvas, Paint fill, Paint line) {
  final horn = Path()
    ..moveTo(28, 80)
    ..quadraticBezierTo(38, 76, 47, 62)
    ..quadraticBezierTo(47, 78, 35, 86)
    ..close();
  final head = Path()
    ..moveTo(8, 93)
    ..cubicTo(7, 88, 11, 87, 15, 87)
    ..cubicTo(20, 86, 21, 79, 29, 78)
    ..cubicTo(38, 77, 43, 84, 41, 91)
    ..cubicTo(40, 97, 34, 98, 28, 98)
    ..lineTo(14, 98)
    ..cubicTo(10, 98, 8, 96, 8, 93)
    ..close();
  canvas
    ..drawPath(horn.shift(const Offset(4, 1)), fill)
    ..drawPath(head, line)
    ..drawPath(head, fill)
    ..drawPath(horn, line)
    ..drawPath(horn, fill)
    // Asleep.
    ..drawArc(
      const Rect.fromLTWH(23, 83, 8, 6),
      0.2,
      math.pi - 0.4,
      false,
      line,
    )
    ..drawPath(
      Path()
        ..moveTo(12, 94)
        ..quadraticBezierTo(20, 95.5, 27, 93),
      line,
    )
    ..drawCircle(const Offset(12, 90.5), 0.9, Paint()..color = line.color);
}

/// A leaf that starts at the origin and points right.
Path _leaf(double length, double width) => Path()
  ..quadraticBezierTo(length * 0.4, -width, length, 0)
  ..quadraticBezierTo(length * 0.4, width, 0, 0);

Float64List _turn(double angle) => Matrix4.rotationZ(angle).storage;

/// A point on the smooth line through [points], after [i] and before the next.
(double, double, double) _between(
  List<(double, double, double)> points,
  int i,
  double t,
) {
  final before = points[math.max(i - 1, 0)];
  final from = points[i];
  final to = points[i + 1];
  final after = points[math.min(i + 2, points.length - 1)];
  double at(double a, double b, double c, double d) =>
      0.5 *
      (2 * b +
          (c - a) * t +
          (2 * a - 5 * b + 4 * c - d) * t * t +
          (3 * b - a - 3 * c + d) * t * t * t);
  return (
    at(before.$1, from.$1, to.$1, after.$1),
    at(before.$2, from.$2, to.$2, after.$2),
    math.max(0.4, at(before.$3, from.$3, to.$3, after.$3)),
  );
}

/// Shows the dragon in the widget previewer.
@Preview(name: 'Sleeping dragon', size: Size(240, 140))
Widget previewSleepingDragon() => RealmTheme(
  style: RealmStyle.neutral(),
  child: const Center(child: SleepingDragon()),
);
