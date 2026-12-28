import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'custom_frame.dart';

/// The red of an attack. The same in every theme: it is seen on top of pictures,
/// and the soft red of a dark theme would not be noticed.
const attackColor = Color(0xFFFF2A2A);

/// The way of an attack [from] one card [to] another, and how thick it is. It
/// is bent, so that it is no edge of a card and no line of the table.
@visibleForTesting
({Path line, double width}) attackLineBetween(Rect from, Rect to) {
  final way = to.center - from.center;
  final size = math.min(from.width, to.width);
  if (way.distance < 1) return (line: Path(), width: 0);
  final along = way / way.distance;
  // To the left of the cards: the power is on the right.
  final across = Offset(-along.dy, along.dx) * (along.dy < 0 ? -1 : 1);
  // From picture to picture: names, costs, and powers are further out.
  final start = from.center + along * from.height * 0.08;
  final goal = to.center - along * to.height * 0.08;
  final bend = across * (way.distance * 0.3).clamp(size * 0.3, size * 0.75);
  final third = (goal - start) / 3;
  final (a, b) = (start + third + bend, goal - third + bend);
  return (
    line: Path()
      ..moveTo(start.dx, start.dy)
      ..cubicTo(a.dx, a.dy, b.dx, b.dy, goal.dx, goal.dy),
    width: (size * 0.05).clamp(4.5, 10),
  );
}

/// An arrow of light from an attacker to its target: a ray that grows out of
/// the card, with a glow, light that runs along it, and sparks that fly off.
class const AttackArrow({
  /// Where the cards are. This is only asked while painting, when they have a
  /// place.
  required final ValueGetter<Rect?> from,
  required final ValueGetter<Rect?> to,

  /// How much of the way is there.
  required final Animation<double> progress,

  /// Tells when one of the ends has moved.
  required final Listenable moves,

  /// Whether it points at a card that can be attacked. It is golden until then,
  /// like the signs on the cards that can be chosen.
  final bool isSure = true,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final isStill =
        MediaQuery.disableAnimationsOf(context) ||
        !TickerMode.valuesOf(context).enabled;
    // Nothing else is painted again while the light runs.
    return RepaintBoundary(
      child: CustomPaint(
        painter: _ArrowPainter(
          from: from,
          to: to,
          progress: progress,
          moves: moves,
          clock: isStill ? null : customFrameClock,
          isSure: isSure,
        ),
      ),
    );
  }
}

class _ArrowPainter({
  required final ValueGetter<Rect?> from,
  required final ValueGetter<Rect?> to,
  required final Animation<double> progress,
  required final Listenable moves,

  /// Null while it stands still.
  required final ValueListenable<double>? clock,
  required final bool isSure,
}) extends CustomPainter {
  this : super(repaint: Listenable.merge([progress, moves, clock]));

  static const _white = Color(0xFFFFFFFF);
  static const _shade = Color(0xFF14060A);

  /// The edge, the body, and the light in it.
  static const _sure = (Color(0xFFE0102E), attackColor, Color(0xFFFFC27A));
  static const _aiming = (
    Color(0xFFE08A1E),
    Color(0xFFFFB938),
    Color(0xFFFFF0B8),
  );

  static const _steps = 28;
  static const _sparks = 12;

  @override
  void paint(Canvas canvas, Size size) {
    final (from, to) = (this.from(), this.to());
    if (from == null || to == null) return;
    final (:line, :width) = attackLineBetween(from, to);
    final metric = line.computeMetrics().firstOrNull;
    if (metric == null) return;
    final reached =
        metric.length * Curves.easeOutCubic.transform(progress.value);
    if (reached < 1) return;
    final time = clock?.value ?? 0;
    final (edge, body, light) = isSure ? _sure : _aiming;
    Offset at(double way) =>
        metric.getTangentForOffset(way.clamp(0, metric.length))!.position;

    // A short arrow is all head.
    final head = math.min(width * 4.4, reached * 0.7);
    final tip = at(reached);
    final foot = at(reached - head);
    if ((tip - foot).distance < 1) return;
    final along = (tip - foot) / (tip - foot).distance;
    final across = Offset(-along.dy, along.dx);
    final notch = tip - along * head * 0.66;

    /// The ray up to the notch of the head, [scale] times as thick.
    Path ray(double scale) {
      final end = reached - head * 0.6;
      final left = <Offset>[];
      final right = <Offset>[];
      for (var i = 0; i <= _steps; i++) {
        final part = i / _steps;
        final way = end * part;
        final here = at(way);
        final next = at(way + 1) - at(way - 1);
        final side =
            Offset(-next.dy, next.dx) /
            math.max(next.distance, 0.001) *
            // As thin as a needle at first.
            (width * 0.62 * math.pow(part, 0.7) * scale);
        left.add(here + side);
        right.add(here - side);
      }
      return Path()..addPolygon([...left, ...right.reversed], true);
    }

    /// The head: a blade whose wings are swept back, [scale] times as large.
    Path blade(double scale) {
      final middle = tip - along * head * 0.5;
      Offset scaled(Offset point) => middle + (point - middle) * scale;
      final wing = tip - along * head;
      final spread = across * head * 0.5;
      final (top, back) = (scaled(tip), scaled(notch));
      final (left, right) = (scaled(wing + spread), scaled(wing - spread));
      final bow = tip - along * head * 0.42;
      final (bowLeft, bowRight) = (
        scaled(bow + across * head * 0.17),
        scaled(bow - across * head * 0.17),
      );
      return Path()
        ..moveTo(top.dx, top.dy)
        ..quadraticBezierTo(bowLeft.dx, bowLeft.dy, left.dx, left.dy)
        ..lineTo(back.dx, back.dy)
        ..lineTo(right.dx, right.dy)
        ..quadraticBezierTo(bowRight.dx, bowRight.dy, top.dx, top.dy)
        ..close();
    }

    final shape = Path.combine(.union, ray(1), blade(1));
    // It comes out of the card, and does not start on it.
    Shader fade(List<Color> colors, List<double> stops) => LinearGradient(
      colors: colors,
      stops: stops,
      transform: _Between(at(0), tip),
    ).createShader(Rect.fromPoints(at(0), tip));

    // Lines on top of each other are much cheaper than a blur in each step. A
    // dark one below lets the light stand out from a bright picture, too.
    final breath = clock == null ? 1.0 : 0.85 + 0.15 * math.sin(time * 4);
    final halo = Paint()
      ..style = .stroke
      ..strokeJoin = .round;
    void glow(Color color, double reach, double alpha, int lines) {
      for (var i = 1; i <= lines; i++) {
        // Less and less further out, so that no edge is seen.
        final part = i / lines;
        final strength = alpha * (1.6 - 1.3 * part);
        canvas.drawPath(
          shape,
          halo
            ..strokeWidth = reach * 2 * part
            ..shader = fade(
              [color.withValues(alpha: 0), color.withValues(alpha: strength)],
              const [0, 0.35],
            ),
        );
      }
    }

    glow(_shade, width * 1.1, 0.16, 4);
    glow(body, width * 2.8 * breath, 0.08, 10);

    canvas
      ..drawPath(
        shape,
        Paint()
          ..shader = fade(
            [edge.withValues(alpha: 0), edge, body],
            const [0, 0.3, 1],
          ),
      )
      ..drawPath(
        shape,
        Paint()
          ..style = .stroke
          ..strokeJoin = .round
          ..strokeWidth = math.max(1, width * 0.16)
          ..shader = fade(
            [light.withValues(alpha: 0), light],
            const [0.05, 0.6],
          ),
      )
      ..drawPath(
        ray(0.36),
        Paint()
          ..shader = fade(
            [light.withValues(alpha: 0), light, _white],
            const [0, 0.45, 1],
          ),
      )
      ..drawPath(
        blade(0.56),
        Paint()..color = Color.lerp(light, _white, 0.55)!,
      );
    if (clock == null) return;

    // Light that runs to the target.
    for (var i = 0; i < 3; i++) {
      final part = (time * 0.75 + i / 3) % 1;
      final strength = math.sin(part * math.pi);
      final way = (reached - head * 0.5) * part;
      paintStar(
        canvas,
        at(way),
        width * 1.5 * strength,
        _white.withValues(alpha: strength),
      );
    }
    for (var i = 0; i < _sparks; i++) {
      final life = 0.8 + 0.7 * sparkChance(i, 0);
      final lives = time / life + sparkChance(i, 1);
      final count = lives.floor();
      final age = lives - count;
      final chance = sparkChance(i, count + 3);
      final part = 0.15 + 0.85 * sparkChance(i, count + 2);
      final way = reached * part;
      final next = at(way + 1) - at(way - 1);
      if (next.distance == 0) continue;
      final forward = next / next.distance;
      final side = Offset(-forward.dy, forward.dx) * (i.isEven ? 1 : -1);
      final strength = math.sin(math.sqrt(age) * math.pi);
      // They fly off to the side, and a little along with the light.
      final place =
          at(way) +
          side * width * (0.7 * part + (0.8 + 2.4 * chance) * age) +
          forward * width * 2 * age;
      final radius = width * (0.14 + 0.16 * chance) * strength;
      final color = Color.lerp(light, _white, chance * 0.6)!;
      if (i % 3 == 0) {
        paintStar(canvas, place, radius * 3, color.withValues(alpha: strength));
      } else {
        canvas
          ..drawCircle(
            place,
            radius * 2.2,
            Paint()..color = body.withValues(alpha: 0.3 * strength),
          )
          ..drawCircle(
            place,
            radius,
            Paint()..color = color.withValues(alpha: strength),
          );
      }
    }
  }

  @override
  bool shouldRepaint(_ArrowPainter oldDelegate) => true;
}

/// Lays a gradient from [start] to [end], whichever way that is.
class const _Between(final Offset start, final Offset end)
    extends GradientTransform {
  @override
  Matrix4 transform(Rect bounds, {TextDirection? textDirection}) {
    final way = end - start;
    final scale = way.distance / math.max(bounds.width, 0.001);
    return Matrix4.translationValues(start.dx, start.dy, 0)
      ..rotateZ(way.direction)
      ..scaleByDouble(scale, scale, 1, 1)
      ..translateByDouble(-bounds.left, -bounds.center.dy, 0, 1);
  }
}
