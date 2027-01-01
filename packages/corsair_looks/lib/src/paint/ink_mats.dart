import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import '../look/player_look.dart';

const _ink = Color(0xFF0C0809);
const _paper = Color(0xFFF7F2EE);

/// Paints the playmats of manga ink: black, one strong color, and a little
/// white, in large shapes that can also be seen between cards.
class InkMat {
  /// Paints on all of [size].
  new(this.canvas, this.size, LookColor color)
    : vivid = color.vivid,
      deep = Color.lerp(color.vivid, _ink, 0.5)!,
      dark = Color.lerp(color.vivid, _ink, 0.78)!;

  final Canvas canvas;
  final Size size;
  final Color vivid;
  final Color deep;
  final Color dark;

  /// The same picture each time.
  final _random = math.Random(7);

  double get w => size.width;
  double get h => size.height;
  double _next(double from, double to) =>
      from + _random.nextDouble() * (to - from);

  void _ground(Color color) =>
      canvas.drawRect(Offset.zero & size, Paint()..color = color);

  /// Corners are parts of the mat, from 0 to 1.
  void _shape(List<(double, double)> corners, Color color) => canvas.drawPath(
    Path()
      ..addPolygon([for (final (x, y) in corners) Offset(x * w, y * h)], true),
    Paint()..color = color,
  );

  void _poly(List<Offset> corners, Color color) => canvas.drawPath(
    Path()..addPolygon(corners, true),
    Paint()..color = color,
  );

  void _dots(Color color, {double reach = 0.5, bool isLeft = false}) {
    canvas.save();
    if (isLeft) {
      canvas
        ..translate(w, h)
        ..rotate(math.pi);
    }
    paintHalftone(
      canvas,
      Offset.zero & size,
      color,
      step: (h / 26).clamp(3, 16),
      reach: reach,
    );
    canvas.restore();
  }

  void shards() {
    _ground(_ink);
    _shape([(0, 0), (0.42, 0), (0, 1.15)], dark);
    _shape([(0, 0), (0.27, 0), (0, 0.8)], deep);
    _shape([(0, 0.0), (0.13, 0), (0, 0.5)], vivid);
    _shape([(0.44, 1), (1, -0.35), (1, 1)], dark);
    _shape([(0.585, 1), (1, -0.08), (1, 1)], _paper);
    _shape([(0.6, 1), (1, 0), (1, 1)], deep);
    _shape([(0.76, 1), (1, 0.36), (1, 1)], vivid);
    _dots(_ink.withValues(alpha: 0.5), reach: 0.4);
    // Splinters that fly the same way.
    for (var i = 0; i < 16; i++) {
      final start = Offset(_next(0.15, 0.85) * w, _next(0, 1) * h);
      final way = Offset.fromDirection(-0.5 + _next(-0.06, 0.06));
      final side = Offset(-way.dy, way.dx);
      final length = h * _next(0.12, 0.5);
      _poly([
        start,
        start + way * length * 0.4 + side * h * _next(0.01, 0.045),
        start + way * length,
        start + way * length * 0.5 - side * h * 0.008,
      ], i % 4 == 0 ? _paper : (i.isEven ? vivid : deep));
    }
  }

  void impact() {
    final center = Offset(w * 0.5, h * 0.5);
    final far = w + h;
    _ground(deep);
    var turn = 0.1;
    while (turn < math.pi * 2 + 0.1) {
      final wide = _next(0.05, 0.12);
      _poly([
        center,
        center + Offset.fromDirection(turn, far),
        center + Offset.fromDirection(turn + wide, far),
      ], dark);
      turn += wide + _next(0.05, 0.12);
    }
    _dots(_ink.withValues(alpha: 0.55), reach: 0.55);
    _dots(_ink.withValues(alpha: 0.55), reach: 0.55, isLeft: true);
    void burst(double scale, Color color) {
      final random = math.Random(3);
      const points = 22;
      _poly([
        for (var i = 0; i < points * 2; i++)
          () {
            final way = Offset.fromDirection(i * math.pi / points);
            final reach =
                (i.isEven ? 0.86 + random.nextDouble() * 0.3 : 0.6) * scale;
            return center +
                Offset(way.dx * w * 0.44, way.dy * h * 0.62) * reach;
          }(),
      ], color);
    }

    burst(1.1, _ink);
    burst(1.02, _paper);
    burst(0.97, vivid);
    burst(0.72, _ink);
  }

  /// A stroke of a wide brush: many hairs that begin and end where they like.
  void _brush(Offset from, Offset to, double width, Color color) {
    final way = to - from;
    final side = Offset(-way.dy, way.dx) / way.distance;
    const hairs = 34;
    for (var i = 0; i < hairs; i++) {
      final at = (i / (hairs - 1) - 0.5) * 2;
      final edge = at.abs();
      if (edge > 0.7 && _random.nextDouble() < 0.3) continue;
      final start = from + way * (_next(0, 0.05) + edge * 0.02);
      final end = from + way * (1 - _next(0, 0.28) * (0.3 + edge));
      final middle = side * at * width / 2;
      final thick = width / hairs * _next(0.7, 1.5);
      canvas.drawLine(
        start + middle,
        end + middle,
        Paint()
          ..color = color
          ..strokeWidth = thick,
      );
    }
  }

  void _blot(Offset center, double radius, Color color) {
    final paint = Paint()..color = color;
    final path = Path();
    const parts = 15;
    final ends = <Offset>[
      for (var i = 0; i < parts * 2; i++)
        center +
            Offset.fromDirection(
              i * math.pi / parts,
              radius * (i.isEven ? _next(0.95, 1.55) : _next(0.62, 0.78)),
            ),
    ];
    path.moveTo(
      (ends.last.dx + ends.first.dx) / 2,
      (ends.last.dy + ends.first.dy) / 2,
    );
    for (var i = 0; i < ends.length; i++) {
      final next = ends[(i + 1) % ends.length];
      final middle = (ends[i] + next) / 2;
      path.quadraticBezierTo(ends[i].dx, ends[i].dy, middle.dx, middle.dy);
    }
    canvas.drawPath(path..close(), paint);
    for (var i = 0; i < 16; i++) {
      canvas.drawCircle(
        center + Offset.fromDirection(_next(0, 7), radius * _next(1.3, 2.5)),
        radius * _next(0.02, 0.12),
        paint,
      );
    }
  }

  void splash() {
    _ground(_ink);
    _dots(dark, reach: 0.6);
    _brush(
      Offset(-w * 0.02, h * 0.95),
      Offset(w * 0.62, h * 0.02),
      h * 0.62,
      deep,
    );
    _brush(
      Offset(w * 0.34, h * 1.05),
      Offset(w * 1.04, h * 0.1),
      h * 0.5,
      vivid,
    );
    _brush(
      Offset(w * 0.5, h * 0.99),
      Offset(w * 0.99, h * 0.36),
      h * 0.07,
      _paper,
    );
    _blot(Offset(w * 0.06, h * 0.3), h * 0.24, vivid);
    _blot(Offset(w * 0.93, h * 0.78), h * 0.2, _ink);
    _blot(Offset(w * 0.47, h * 0.24), h * 0.13, vivid);
    _blot(Offset(w * 0.72, h * 0.16), h * 0.07, _paper);
  }

  void speed() {
    _ground(dark);
    final center = Offset(w * 0.5, h * 0.5);
    for (final (count, color, reach) in [
      (120, deep, 0.5),
      (80, vivid, 0.78),
      (90, _ink, 0.7),
      (22, _paper, 1.0),
    ]) {
      for (var i = 0; i < count; i++) {
        final turn = _next(0, math.pi * 2);
        final wide = _next(0.006, 0.03);
        // Wide mats have their lines in an oval.
        Offset at(double turn, double far) =>
            center +
            Offset(math.cos(turn) * w * 0.75, math.sin(turn) * h) * far;
        _poly([
          at(turn - wide / 2, 1.2),
          at(turn + wide / 2, 1.2),
          at(turn, reach * _next(0.45, 1)),
        ], color);
      }
    }
  }

  void checkers() {
    _ground(_ink);
    final side = h / 5;
    final lean = side * 0.45;
    for (var row = -1; row < 6; row++) {
      for (var column = -3; column * side < w + side * 3; column++) {
        if ((row + column).isOdd) continue;
        final x = column * side - row * lean + lean * 2;
        final y = row * side;
        // Large at both ends, and gone towards the middle.
        final far = ((x + side / 2) / w - 0.5).abs() * 2;
        final part = (0.3 + far * 0.78).clamp(0.0, 1.0);
        final middle = Offset(x + side / 2, y + side / 2);
        final half = side / 2 * part;
        final skew = lean / 2 * part;
        _poly([
          middle + Offset(-half + skew, -half),
          middle + Offset(half + skew, -half),
          middle + Offset(half - skew, half),
          middle + Offset(-half - skew, half),
        ], Color.lerp(dark, vivid, (far * 1.1 - 0.15).clamp(0, 0.85))!);
      }
    }
    _shape([(0.2, 1), (0.235, 1), (0.335, 0), (0.33, 0)], _paper);
    _shape([(0.67, 1), (0.675, 1), (0.8, 0), (0.765, 0)], _paper);
    _dots(_ink.withValues(alpha: 0.45), reach: 0.4);
  }

  /// Everything below a torn edge from [left] to [right].
  void _tear(double left, double right, Color color) {
    List<Offset> edge(double lift) {
      final random = math.Random((left * 1000).round());
      final steps = (w / h * 16).round();
      return [
        for (var i = 0; i <= steps; i++)
          Offset(
            w * i / steps,
            h * (left + (right - left) * i / steps) +
                h * (random.nextDouble() - 0.5) * 0.06 -
                h * lift * (0.5 + random.nextDouble()),
          ),
      ];
    }

    final ends = [Offset(w, h * 2), Offset(0, h * 2)];
    _poly([...edge(0.035), ...ends], _paper);
    _poly([...edge(0), ...ends], color);
  }

  void torn() {
    _ground(vivid);
    _dots(_ink.withValues(alpha: 0.4), isLeft: true);
    _tear(0.5, 0.02, _ink);
    _tear(0.78, 0.3, deep);
    _dots(_ink.withValues(alpha: 0.5), reach: 0.45);
    _tear(1.02, 0.66, _ink);
  }

  void _star(Offset center, double radius, double turn, List<Color> colors) {
    for (final (i, color) in colors.indexed) {
      final reach = radius * (1 - i / colors.length);
      _poly([
        for (var point = 0; point < 10; point++)
          center +
              Offset.fromDirection(
                turn - math.pi / 2 + point * math.pi / 5,
                point.isEven ? reach : reach * 0.46,
              ),
      ], color);
    }
  }

  void bigStars() {
    _ground(_ink);
    _shape([(0, 1), (0.5, 0), (1, 0), (1, 1)], dark);
    _dots(deep.withValues(alpha: 0.7), reach: 0.6);
    final rings = [vivid, _ink, vivid, _ink, deep];
    _star(Offset(w * 0.07, h * 0.45), h * 0.95, 0.25, rings);
    _star(Offset(w * 0.94, h * 0.6), h * 1.05, -0.2, rings);
    _star(Offset(w * 0.5, h * 0.62), h * 0.8, 0.1, [deep, _ink, deep, _ink]);
    for (final (x, y, radius) in [
      (0.27, 0.2, 0.17),
      (0.33, 0.82, 0.1),
      (0.7, 0.16, 0.13),
      (0.74, 0.86, 0.2),
    ]) {
      _star(Offset(w * x, h * y), h * radius, x * 3, [_paper, vivid]);
    }
  }

  void panels() {
    _ground(_paper);
    final gap = h * 0.022;
    final wide = h * 1.15;
    final lean = h * 0.16;
    final count = math.max(2, (w / wide).round());
    for (var i = 0; i < count; i++) {
      final left = w * i / count;
      final right = w * (i + 1) / count;
      final way = i.isEven ? lean : -lean;
      final before = i == 0 ? 0.0 : -way;
      final after = i == count - 1 ? 0.0 : way;
      final split = i % 3 == 1 ? 0.62 : (i % 3 == 2 ? 0.36 : 1.0);
      for (final isTop in [true, if (split < 1) false]) {
        double edge(double x, double slant, double y) => x + slant * (y - 0.5);
        final from = isTop ? 0.0 : split;
        final to = isTop ? split : 1.0;
        final area = Path()
          ..addPolygon([
            Offset(
              edge(left, before, from) + (i == 0 ? 0 : gap),
              h * from + (isTop ? 0 : gap),
            ),
            Offset(
              edge(right, after, from) - (i == count - 1 ? 0 : gap),
              h * (from + (isTop ? 0 : 0.06)) + (isTop ? 0 : gap),
            ),
            Offset(
              edge(right, after, to) - (i == count - 1 ? 0 : gap),
              h * (to + (to == 1 ? 0 : 0.06)) - (to == 1 ? 0 : gap),
            ),
            Offset(
              edge(left, before, to) + (i == 0 ? 0 : gap),
              h * to - (to == 1 ? 0 : gap),
            ),
          ], true);
        canvas
          ..save()
          ..clipPath(area);
        final kind = (i * 2 + (isTop ? 0 : 3)) % 5;
        canvas.drawPath(
          area,
          Paint()..color = [dark, vivid, _ink, deep, _ink][kind],
        );
        final box = area.getBounds();
        final center = box.center;
        switch (kind) {
          case 0:
            for (var n = 0; n < 46; n++) {
              final turn = n * math.pi / 23 + _next(-0.03, 0.03);
              _poly([
                center + Offset.fromDirection(turn - 0.03, h * 2),
                center + Offset.fromDirection(turn + 0.03, h * 2),
                center + Offset.fromDirection(turn, h * _next(0.25, 0.45)),
              ], n % 3 == 0 ? vivid : _ink);
            }
          case 1:
            paintHalftone(
              canvas,
              box,
              _ink.withValues(alpha: 0.6),
              step: h / 24,
              reach: 0.9,
            );
          case 2:
            _blot(center, box.shortestSide * 0.24, vivid);
          case 3:
            for (var y = box.top - h; y < box.bottom; y += h * 0.13) {
              _poly([
                Offset(box.left, y + h * 0.5),
                Offset(box.right, y),
                Offset(box.right, y + h * 0.06),
                Offset(box.left, y + h * 0.56),
              ], dark);
            }
          case _:
            _star(center, box.shortestSide * 0.62, 0.2, [vivid, _ink, vivid]);
        }
        canvas.restore();
      }
    }
  }
}
