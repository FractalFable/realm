import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

/// The sizes of the frame of a card that only voyages have, or that one of them
/// changed, so that the player sees at once that there is something to read.
@immutable
class const CustomFrameShape({
  /// Those of the whole card.
  required final double width,
  required final double corner,

  /// How wide the border is that says what can be done with the card. It is
  /// further out than the frame.
  final double inset = 0,
}) {
  /// How far the frame reaches into the card.
  double get depth => inset + (width * 0.035).clamp(3.0, 7.0);

  /// How much smaller the card is in its frame. The frame lies on the very edge
  /// of the picture, which has a border of its own, but on no number.
  double get padding => math.max(0, depth - overlapFor(width));

  /// How much of the edge of the picture is below the frame.
  static double overlapFor(double width) => width * 0.022;

  /// The frame from [start] on, for a card of [size].
  (RRect, RRect) ring(Size size, {double start = 0}) {
    final card = Offset.zero & size;
    return (
      RRect.fromRectAndRadius(
        card.deflate(start),
        Radius.circular(corner - start),
      ),
      RRect.fromRectAndRadius(
        card.deflate(depth),
        Radius.circular(math.max(corner - depth, width * 0.02)),
      ),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is CustomFrameShape &&
      other.width == width &&
      other.corner == corner &&
      other.inset == inset;

  @override
  int get hashCode => Object.hash(width, corner, inset);
}

/// The frame in one color, from the edge of the card on, so that nothing of the
/// picture is seen around it.
class const CustomFrameBase({
  required final CustomFrameShape shape,

  /// Whether the card in it is dark, so that the frame must not stand out.
  final bool isDimmed = false,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final color = context.colors.rare;
    return IgnorePointer(
      child: CustomPaint(
        painter: _BasePainter(
          shape: shape,
          color: isDimmed
              ? Color.lerp(color, const Color(0xFF303030), 0.4)!
              : color,
        ),
      ),
    );
  }
}

class const _BasePainter({
  required final CustomFrameShape shape,
  required final Color color,
}) extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final (outer, inner) = shape.ring(size);
    canvas.drawDRRect(outer, inner, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_BasePainter old) =>
      old.shape != shape || old.color != color;
}

/// Light that runs around the frame of [child], a glow, and sparks that fly off.
/// All of it stands still for those who want less motion.
class const CustomFrameLight({
  /// Null for a card without a frame, and for one that should not stand out now.
  required final CustomFrameShape? shape,

  /// Lets each card shine at its own time.
  required final int seed,
  required final Widget child,

  /// Whether the frame itself is free, and not below a sign of something else.
  final bool isFrameFree = true,

  /// Whether nothing else glows around the card.
  final bool glows = true,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final shape = this.shape;
    final isStill =
        MediaQuery.disableAnimationsOf(context) ||
        !TickerMode.valuesOf(context).enabled;
    return Stack(
      fit: .passthrough,
      clipBehavior: .none,
      children: [
        child,
        // The card stays where it is in the tree, so that its picture does not
        // load again when the light goes on or off.
        if (shape != null)
          Positioned.fill(
            child: IgnorePointer(
              // The card itself is not painted again with each step.
              child: RepaintBoundary(
                child: CustomPaint(
                  key: const ValueKey('corsair_custom_light'),
                  painter: CustomLightPainter(
                    clock: isStill ? null : customFrameClock,
                    shape: shape,
                    color: context.colors.rare,
                    seed: seed,
                    isFrameFree: isFrameFree,
                    glows: glows,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// The time for all frames, and for the arrow of an attack. One timer moves them together, 30 times a second,
/// and only while there are any. A ticker would draw the whole table twice as
/// often.
final customFrameClock = CustomFrameClock();

/// See [customFrameClock].
class CustomFrameClock extends ChangeNotifier
    implements ValueListenable<double> {
  static const _step = Duration(milliseconds: 33);
  Timer? _timer;

  /// Seconds.
  @override
  double get value => _value;
  double _value = 0;

  /// Whether it runs.
  bool get isRunning => _timer != null;

  @override
  void addListener(VoidCallback listener) {
    super.addListener(listener);
    _timer ??= Timer.periodic(_step, (_) {
      _value += _step.inMilliseconds / 1000;
      notifyListeners();
    });
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (!hasListeners) {
      _timer?.cancel();
      _timer = null;
    }
  }
}

/// Paints what [CustomFrameLight] adds.
@visibleForTesting
class const CustomLightPainter({
  /// Null while it stands still.
  required final ValueListenable<double>? clock,
  required final CustomFrameShape shape,
  required final Color color,
  required final int seed,
  required final bool isFrameFree,
  required final bool glows,
}) extends CustomPainter {
  this : super(repaint: clock);

  static const _sparks = 14;
  static const _glints = 3;

  /// Seconds for one way around the card.
  static const _round = 5.0;

  @override
  void paint(Canvas canvas, Size size) {
    final time = (clock?.value ?? 0) + seed % 97;
    final width = shape.width;
    final hsl = HSLColor.fromColor(color);
    Color turned(double by) =>
        hsl.withHue((hsl.hue + by + 360) % 360).toColor();
    final light = Color.lerp(color, const Color(0xFFFFFFFF), 0.8)!;
    final card = Offset.zero & size;

    // Two lights on opposite sides, each with a tail of other colors.
    final around = SweepGradient(
      colors: [
        color,
        turned(-45),
        color,
        light,
        color,
        turned(25),
        color,
        light,
        color,
      ],
      stops: const [0, 0.2, 0.38, 0.46, 0.5, 0.7, 0.88, 0.96, 1],
      transform: GradientRotation(time / _round * 2 * math.pi),
    ).createShader(card);

    if (glows) {
      // Lines on top of each other are much cheaper than a blur in each step.
      final breath = 0.75 + 0.25 * math.sin(time * 2.1);
      final reach = (width * 0.055).clamp(4.0, 12.0);
      final glow = Paint()
        ..style = .stroke
        ..color = Color.fromRGBO(0, 0, 0, 0.11 * breath)
        ..shader = around;
      const lines = 8;
      for (var i = 1; i <= lines; i++) {
        final thickness = reach * i / lines;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            card.inflate(thickness / 2),
            Radius.circular(shape.corner + thickness / 2),
          ),
          glow..strokeWidth = thickness,
        );
      }
    }
    if (isFrameFree) {
      final (outer, inner) = shape.ring(size, start: shape.inset);
      canvas.drawDRRect(outer, inner, Paint()..shader = around);
      final middle = (shape.inset + shape.depth) / 2;
      for (var i = 0; i < _glints; i++) {
        final (:at, out: _, :age, chance: _) = _spark(
          100 + i,
          time,
          card.deflate(middle),
        );
        final strength = math.sin(age * math.pi);
        paintStar(
          canvas,
          at,
          math.max(5, width * 0.045) * strength,
          const Color(0xFFFFFFFF).withValues(alpha: strength),
        );
      }
    }
    for (var i = 0; i < _sparks; i++) {
      final (:at, :out, :age, :chance) = _spark(i, time, card.inflate(1));
      final strength = math.sin(math.sqrt(age) * math.pi);
      // They rise like those of a fire, but never back onto the card.
      final rise = out.dy > 0 ? 0.0 : width * 0.05 * age * age;
      final radius = math.max(1, width * (0.007 + 0.006 * chance)) * strength;
      final isStar = i % 3 == 0;
      final reach = radius * (isStar ? 2.6 : 2.2);
      final way = reach + width * (0.04 + 0.06 * chance) * age;
      final place = at + out * way - Offset(0, rise);
      final paint = i.isEven ? light : color;
      if (isStar) {
        paintStar(canvas, place, reach, paint.withValues(alpha: strength));
      } else {
        canvas
          ..drawCircle(
            place,
            reach,
            Paint()..color = color.withValues(alpha: 0.25 * strength),
          )
          ..drawCircle(
            place,
            radius,
            Paint()..color = paint.withValues(alpha: strength),
          );
      }
    }
  }

  /// Where the spark with this [index] starts on the edge of [box], which way is
  /// out, and how much of its life is over. It starts elsewhere each time.
  ({Offset at, Offset out, double age, double chance}) _spark(
    int index,
    double time,
    Rect box,
  ) {
    final life = 1.8 + 1.6 * sparkChance(index, 0, seed: seed);
    final lives = time / life + sparkChance(index, 1, seed: seed);
    final count = lives.floor();
    final along =
        sparkChance(index, count + 2, seed: seed) *
        2 *
        (box.width + box.height);
    final (at, out) = switch (along) {
      final x when x < box.width => (
        box.topLeft + Offset(x, 0),
        const Offset(0, -1),
      ),
      final x when x < 2 * box.width => (
        box.bottomLeft + Offset(x - box.width, 0),
        const Offset(0, 1),
      ),
      final y when y < 2 * box.width + box.height => (
        box.topLeft + Offset(0, y - 2 * box.width),
        const Offset(-1, 0),
      ),
      final y => (
        box.topRight + Offset(0, y - 2 * box.width - box.height),
        const Offset(1, 0),
      ),
    };
    return (
      at: at,
      out: out,
      age: lives - count,
      chance: sparkChance(index, count + 3, seed: seed),
    );
  }

  @override
  bool shouldRepaint(CustomLightPainter old) =>
      old.clock != clock ||
      old.shape != shape ||
      old.color != color ||
      old.seed != seed ||
      old.isFrameFree != isFrameFree ||
      old.glows != glows;
}

/// From 0 to 1, and always the same for the same numbers: what one of many
/// sparks does in one of its lives.
double sparkChance(int index, int count, {int seed = 0}) {
  final wave =
      math.sin(index * 127.1 + count * 311.7 + seed % 997 * 0.73) * 43758.55;
  return wave - wave.floorToDouble();
}

/// A star with four long rays.
void paintStar(Canvas canvas, Offset at, double radius, Color color) {
  final waist = radius * 0.2;
  final path = Path()..moveTo(at.dx, at.dy - radius);
  for (var i = 1; i < 8; i++) {
    final angle = i * math.pi / 4;
    final reach = i.isEven ? radius : waist;
    path.lineTo(
      at.dx + math.sin(angle) * reach,
      at.dy - math.cos(angle) * reach,
    );
  }
  canvas.drawPath(path..close(), Paint()..color = color);
}
