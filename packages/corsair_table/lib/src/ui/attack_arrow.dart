import 'dart:math' as math;
import 'dart:ui' show PathMetric, PointMode, Tangent;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../look/player_look.dart';
import '../look/player_looks.dart';
import '../look/power.dart';
import 'band_mesh.dart';
import 'custom_frame.dart';

part 'attack_arrow_powers.dart';
part 'attack_arrow_skills.dart';
part 'attack_arrow_styles.dart';

/// The red of an attack. The same in every theme: it is seen on top of pictures,
/// and the soft red of a dark theme would not be noticed.
const attackColor = Color(0xFFFF2A2A);

const _white = Color(0xFFFFFFFF);

/// The dark edge around all that lies on pictures.
const _shade = Power.shade;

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

/// An arrow from an attacker to its target, in the style that the player has
/// chosen. It grows out of the card and moves.
class const AttackArrow({
  /// Where the cards are. This is only asked while painting, when they have a
  /// place.
  required final ValueGetter<Rect?> from,
  required final ValueGetter<Rect?> to,

  /// How much of the way is there.
  required final Animation<double> progress,

  /// Tells when one of the ends has moved.
  required final Listenable moves,

  /// Whether the side at the bottom attacks. Each side has its own arrow.
  required final bool isMine,

  /// Whether it points at a card that can be attacked. Until then, it has
  /// another color.
  final bool isSure = true,

  /// Another style than the chosen one, to show what it looks like. That one
  /// stands still.
  final ArrowStyle? sample,

  /// The color of [sample], if it is not the chosen one.
  final ArrowColor? sampleColor,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final isStill =
        sample != null ||
        MediaQuery.disableAnimationsOf(context) ||
        !TickerMode.valuesOf(context).enabled;
    final look = LookScope.of(context);
    // Nothing else is painted again while it moves.
    return RepaintBoundary(
      child: CustomPaint(
        painter: AttackArrowPainter(
          from: from,
          to: to,
          progress: progress,
          moves: moves,
          clock: isStill ? null : customFrameClock,
          isSure: isSure,
          style: sample ?? look.arrowOf(isMine: isMine),
          color: isSure
              ? sampleColor ?? look.arrowColorOf(isMine: isMine)
              : look.aimColor,
          pixelRatio: MediaQuery.devicePixelRatioOf(context),
        ),
      ),
    );
  }
}

/// Paints an [AttackArrow].
@visibleForTesting
class AttackArrowPainter({
  required final ValueGetter<Rect?> from,
  required final ValueGetter<Rect?> to,
  required final Animation<double> progress,
  required final Listenable moves,

  /// Null while it stands still.
  required final ValueListenable<double>? clock,
  required final bool isSure,
  required final ArrowStyle style,
  required final ArrowColor color,

  /// How many pixels of the screen are one of the app.
  required final double pixelRatio,
}) extends CustomPainter {
  this : super(repaint: Listenable.merge([progress, moves, clock]));

  @override
  void paint(Canvas canvas, Size size) {
    final (from, to) = (this.from(), this.to());
    if (from == null || to == null) return;
    final power = style.power;
    final (:line, :width, :corners) = switch (power) {
      final power? => _powerLineBetween(
        from,
        to,
        power,
        time: clock?.value ?? 0,
      ),
      null => switch (attackLineBetween(from, to)) {
        (:final line, :final width) => (
          line: line,
          width: width,
          corners: null,
        ),
      },
    };
    final metric = line.computeMetrics().firstOrNull;
    if (metric == null) return;
    final length =
        metric.length * Curves.easeOutCubic.transform(progress.value);
    if (length < 4) return;
    final pen = _ArrowPen(
      canvas: canvas,
      line: metric,
      length: length,
      thick: width * 1.25,
      time: clock?.value,
      isSure: isSure,
      color: color,
      pixel: 1 / pixelRatio,
      // Those that wind need more.
      pieces: power == null ? 48 : 120,
    );
    power == null
        ? pen.draw(style)
        : _PowerPen(pen, corners: corners).draw(power);
  }

  @override
  bool shouldRepaint(AttackArrowPainter oldDelegate) => true;
}
