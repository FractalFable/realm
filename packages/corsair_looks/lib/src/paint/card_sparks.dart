import 'dart:math' as math;

import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../look/player_look.dart';
import '../look/player_looks.dart';
import 'band_mesh.dart';
import 'custom_frame.dart' show sparkChance;
import 'waiting_ring.dart';

/// Particles over a card with [colors] while [isOn], in the style that the
/// player chose. For people who want less motion, there are none.
class const CardSparks({
  required final List<CardColor> colors,
  final bool isOn = true,

  /// Shows this style, and not the one that the player chose.
  final SparkStyle? sample,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => WaitingPulse(
    isOn: isOn,
    builder: (context, pulse) => pulse == null
        ? const SizedBox.shrink()
        : CustomPaint(
            key: const ValueKey('corsair_card_sparks'),
            painter: CardSparksPainter(
              style: sample ?? LookScope.of(context).sparks,
              pulse: pulse,
              colors: colors,
            ),
          ),
  );
}

/// What rises from the buttons of a card with every beat and goes out over the
/// card. A card with two colors has the first on its left half.
class CardSparksPainter({
  required final SparkStyle style,

  /// Each beat, from 0 to 1.
  required final Animation<double> pulse,

  /// Those of the card. Without any, it is like a black one.
  required final List<CardColor> colors,
}) extends CustomPainter {
  this : super(repaint: pulse);

  static const _count = 28;
  static const _white = Color(0xFFFFFFFF);

  @override
  void paint(Canvas canvas, Size size) {
    final time = pulse.value;
    final light = Mesh(_white);
    _addBeams(light, size, time);
    canvas
      ..save()
      ..clipRRect(
        RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(10)),
      );
    light.drawOn(canvas);
    canvas.restore();

    final mesh = Mesh(_white);
    switch (style) {
      case .colors:
        _addSparks(mesh, size, time, _addOwn);
      case .magic:
        _addSparks(mesh, size, time, _addMagic);
      case .ribbons:
        _addRibbon(mesh, size, time, ribbon: 0);
        _addRibbon(mesh, size, time, ribbon: 1);
    }
    mesh.drawOn(canvas);
  }

  static void _addSparks(
    Mesh mesh,
    Size size,
    double time,
    void Function(Mesh mesh, _Spark spark) add,
  ) {
    for (var index = 0; index < _count; index++) {
      // All of them are out before the beat ends.
      final start = sparkChance(index, 1) * 0.46;
      final age = (time - start) / (0.42 + 0.1 * sparkChance(index, 2));
      if (age <= 0 || age >= 1) continue;
      final across = 0.06 + 0.88 * sparkChance(index, 3);
      add(mesh, _Spark(index, age, across, size));
    }
  }

  /// What only the color of the card has.
  void _addOwn(Mesh mesh, _Spark spark) => switch (_colorAt(spark.across)) {
    .red => _addEmber(mesh, spark),
    .green => _addLeaf(mesh, spark),
    .blue => _addBubble(mesh, spark),
    .purple => _addStar(mesh, spark),
    .black => _addSmoke(mesh, spark),
    .yellow => _addLightning(mesh, spark),
  };

  /// Stars and lights with tails.
  void _addMagic(Mesh mesh, _Spark spark) {
    final color = _vivid(_colorAt(spark.across));
    _addTail(mesh, spark, color, _white, steps: 6);
    if (spark.index % 3 > 0) {
      return _addDot(mesh, spark.at, spark.size, color, spark.strength);
    }
    final twinkle = 0.75 + 0.25 * math.sin(spark.age * 25);
    final radius = spark.size * 7 * twinkle;
    _addTwinkle(mesh, spark.at, radius, color, spark.strength);
  }

  /// One of two ribbons of light that wind up around the card, and what falls
  /// off it.
  void _addRibbon(Mesh mesh, Size size, double time, {required int ribbon}) {
    const steps = 44;
    const length = 0.62;
    const sparks = 16;
    final unit = size.width / 114;
    final color = _vivid(
      colors.isEmpty ? .black : colors[ribbon % colors.length],
    );
    final strength = _strengthAt(time);
    double angleAt(double up) => up * 9 + ribbon * math.pi;
    Offset placeAt(double up) => Offset(
      size.width * (0.5 + 0.53 * math.cos(angleAt(up))),
      size.height * (0.95 - 0.98 * up + 0.045 * math.sin(angleAt(up))),
    );
    // Behind the card, it is nearly gone.
    double frontAt(double up) => 0.5 + 0.5 * math.sin(angleAt(up));
    double headAt(double time) => 1.2 * time - 0.1;

    final head = headAt(time);
    for (final (width, power, white) in const [
      (9.0, 0.55, 0.1),
      (2.6, 1.0, 0.85),
    ]) {
      final middle = Color.lerp(color, _white, white)!;
      for (var step = 0; step <= steps; step++) {
        final part = step / steps;
        final up = head - part * length;
        final at = placeAt(up);
        final way = placeAt(up + 0.004) - at;
        final front = 0.12 + 0.88 * frontAt(up);
        // It comes and goes at the ends of the card.
        final ends = math.min(up, 1 - up) * 8;
        if (step > 0) mesh.join(3);
        _addAcross(
          mesh,
          at,
          Offset(-way.dy, way.dx) / math.max(way.distance, 0.0001),
          width * unit * (1.05 - part) * (0.5 + 0.5 * front),
          power * strength * front * math.pow(1 - part, 1.3) * ends.clamp(0, 1),
          middle: middle,
          edge: color,
        );
      }
    }
    if (head > 0 && head < 1) {
      final radius = 20 * unit * (0.5 + 0.5 * frontAt(head));
      _addTwinkle(mesh, placeAt(head), radius, color, strength);
    }
    for (var index = 0; index < sparks; index++) {
      final start = sparkChance(index, 1 + ribbon) * 0.7;
      final age = (time - start) / 0.3;
      final up = headAt(start);
      if (age <= 0 || age >= 1 || up <= 0) continue;
      final at =
          placeAt(up) +
          Offset(
                22 * (sparkChance(index, 3) - 0.5),
                (26 * sparkChance(index, 4) - 4) * age,
              ) *
              unit;
      final power = math.sin(math.pi * age) * (0.3 + 0.7 * frontAt(up));
      final chance = sparkChance(index, 5);
      if (index % 3 == 0) {
        _addTwinkle(mesh, at, (7 + 5 * chance) * unit, color, power);
      } else {
        _addDot(mesh, at, (1 + chance) * unit, color, power);
      }
    }
  }

  /// How strong the light of a beat is: it comes quickly, stays, and goes.
  static double _strengthAt(double time) {
    double ease(double part) => Curves.easeInOut.transform(part.clamp(0, 1));
    return ease(time / 0.2) * (1 - ease((time - 0.7) / 0.3));
  }

  CardColor _colorAt(double across) => colors.isEmpty
      ? .black
      : colors[(across.clamp(0, 0.999) * colors.length).floor()];

  /// A bright form of [color], which is seen on every picture.
  static Color _vivid(CardColor color) {
    final hsl = HSLColor.fromColor(cardColorAccent(color, .dark));
    return hsl
        .withSaturation(math.min(1, hsl.saturation * 1.5))
        .withLightness(0.58)
        .toColor();
  }

  /// Soft light that stands on the buttons and sways.
  void _addBeams(Mesh mesh, Size size, double time) {
    const beams = 6;
    const steps = 4;
    final strength = _strengthAt(time);
    for (var beam = 0; beam < beams; beam++) {
      final across = 0.08 + 0.17 * beam + 0.03 * math.sin(6 * time + beam * 2);
      final color = _vivid(_colorAt(across));
      final width = size.width * (0.09 + 0.07 * sparkChance(beam, 1));
      final height =
          size.height * (0.35 + 0.42 * sparkChance(beam, 2) * strength);
      final lean = size.width * 0.05 * math.sin(3 * time + beam);
      final power =
          0.6 * strength * (0.6 + 0.4 * math.sin(7 * time + beam * 1.9).abs());
      for (var step = 0; step <= steps; step++) {
        final part = step / steps;
        final at = Offset(
          size.width * across + lean * part,
          size.height * 0.97 - height * part,
        );
        if (step > 0) mesh.join(3);
        _addAcross(
          mesh,
          at,
          const Offset(1, 0),
          width * (1 + 0.5 * part),
          power * (1 - part),
          middle: Color.lerp(color, _white, 0.35 * (1 - part))!,
          edge: color,
        );
      }
    }
  }

  void _addEmber(Mesh mesh, _Spark spark) {
    final color = Color.lerp(
      const Color(0xFFFFC24A),
      const Color(0xFFFF3A1C),
      spark.age,
    )!;
    _addTail(mesh, spark, color, const Color(0xFFFFE9A0), steps: 5);
    final flicker = 0.7 + 0.3 * math.sin(spark.age * 40 + spark.index);
    _addDot(mesh, spark.at, spark.size * 1.2, color, spark.strength * flicker);
  }

  void _addLeaf(Mesh mesh, _Spark spark) {
    const steps = 6;
    final color = _vivid(.green);
    final length = spark.size * 5.2;
    final turn =
        spark.age * (spark.index.isEven ? 4 : -4) + spark.index.toDouble();
    // It also turns around itself, so it is sometimes seen from the side.
    final face = 0.35 + 0.65 * math.cos(spark.age * 9 + spark.index).abs();
    final along = Offset(math.sin(turn), math.cos(turn));
    final side = Offset(along.dy, -along.dx);
    _addGlow(mesh, spark.at, length * 1.2, color, 0.35 * spark.strength);
    for (var step = 0; step <= steps; step++) {
      final part = step / steps;
      final at = spark.at + along * (length * (2 * part - 1));
      final width =
          length * 0.42 * face * math.sin(math.pi * math.pow(part, 0.75));
      if (step > 0) mesh.join(3);
      for (final (out, shade) in [
        (width, Color.lerp(color, const Color(0xFF0E5A28), 0.25)),
        (0.0, Color.lerp(color, _white, 0.65)),
        (-width, color),
      ]) {
        mesh.add(at.dx, at.dy, side, out, spark.strength, color: shade);
      }
    }
  }

  void _addBubble(Mesh mesh, _Spark spark) {
    const corners = 14;
    final color = _vivid(.blue);
    final edge = Color.lerp(color, _white, 0.6);
    final radius = spark.size * (2.6 + 2.6 * spark.chance);
    final line = spark.size * 0.6;
    _addGlow(mesh, spark.at, radius * 1.7, color, 0.35 * spark.strength);
    for (final (row, (out, alpha)) in [
      (radius - line, 0.0),
      (radius, spark.strength),
      (radius + line, 0.0),
    ].indexed) {
      if (row > 0) mesh.join(corners + 1);
      for (var i = 0; i <= corners; i++) {
        final angle = i * 2 * math.pi / corners;
        final side = Offset(math.cos(angle), math.sin(angle));
        mesh.add(spark.at.dx, spark.at.dy, side, out, alpha, color: edge);
      }
    }
    final shine = spark.at - Offset(radius * 0.35, radius * 0.4);
    _addGlow(mesh, shine, radius * 0.38, _white, spark.strength);
  }

  void _addStar(Mesh mesh, _Spark spark) {
    final color = _vivid(.purple);
    _addTail(mesh, spark, color, _white, steps: 8);
    final twinkle = 0.7 + 0.3 * math.sin(spark.age * 22);
    _addTwinkle(
      mesh,
      spark.at,
      spark.size * (spark.index.isEven ? 9 : 6) * twinkle,
      color,
      spark.strength,
    );
  }

  void _addSmoke(Mesh mesh, _Spark spark) {
    final at = spark.at;
    if (spark.index.isOdd) {
      const color = Color(0xFFB9A8FF);
      return _addTwinkle(mesh, at, spark.size * 5.5, color, spark.strength);
    }
    final radius = spark.unit * (7 + 12 * spark.chance) * (0.5 + spark.age);
    _addGlow(mesh, at, radius, const Color(0xFF241C36), 0.55 * spark.strength);
    _addGlow(
      mesh,
      at + Offset(radius * 0.2, -radius * 0.3),
      radius * 0.7,
      const Color(0xFF6B6480),
      0.35 * spark.strength,
    );
  }

  void _addLightning(Mesh mesh, _Spark spark) {
    if (spark.index % 3 > 0) {
      final twinkle = 0.6 + 0.4 * math.sin(spark.age * 33 + spark.index);
      return _addTwinkle(
        mesh,
        spark.at,
        spark.size * 5.5,
        _vivid(.yellow),
        spark.strength * twinkle,
      );
    }
    // It strikes a few times, each time on another way.
    final strike = (spark.age * 9).floor();
    final power = spark.strength * math.sin(spark.age * 30 + spark.index).abs();
    var at = spark.start;
    final bends = [at];
    for (var bend = 0; bend < 6; bend++) {
      final chance = sparkChance(spark.index * 7 + bend, 11 + strike);
      final rise = 0.05 + 0.05 * sparkChance(spark.index + bend, 12);
      at += Offset((chance - 0.5) * 26 * spark.unit, -spark.card.height * rise);
      bends.add(at);
    }
    for (final (width, color, strength) in const [
      (6.0, Color(0xFFB45A00), 0.75), // Seen on a pale picture, too.
      (3.4, Color(0xFFFFC400), 1.0),
      (1.5, _white, 1.0),
    ]) {
      for (final (index, bend) in bends.indexed) {
        if (index > 0) mesh.join(3);
        _addAcross(
          mesh,
          bend,
          const Offset(1, 0),
          width * spark.unit * (1 - 0.6 * index / bends.length),
          power * strength,
          middle: color,
          edge: color,
        );
      }
    }
  }

  /// The way that [spark] has come, thinner and weaker further back.
  static void _addTail(
    Mesh mesh,
    _Spark spark,
    Color color,
    Color hot, {
    required int steps,
  }) {
    const step = 0.032;
    for (var i = 0; i <= steps; i++) {
      final at = spark.atAge(spark.age - i * step);
      final way = spark.atAge(spark.age - i * step + step / 2) - at;
      final length = way.distance;
      final side = length == 0
          ? const Offset(1, 0)
          : Offset(-way.dy / length, way.dx / length);
      final rest = 1 - i / steps;
      if (i > 0) mesh.join(3);
      _addAcross(
        mesh,
        at,
        side,
        spark.size * 2.4 * (0.15 + 0.85 * rest),
        spark.strength * rest * rest,
        middle: Color.lerp(color, hot, 0.7 * rest)!,
        edge: color,
      );
    }
  }

  /// One step of a band that is strongest in its middle.
  static void _addAcross(
    Mesh mesh,
    Offset at,
    Offset side,
    double width,
    double strength, {
    required Color middle,
    required Color edge,
  }) => mesh
    ..add(at.dx, at.dy, side, width, 0, color: edge)
    ..add(at.dx, at.dy, side, 0, strength, color: middle)
    ..add(at.dx, at.dy, side, -width, 0, color: edge);

  static void _addGlow(
    Mesh mesh,
    Offset at,
    double radius,
    Color color,
    double strength,
  ) => mesh.addFan(
    at,
    10,
    strength,
    color,
    (_) => (out: radius, alpha: 0, color: color),
  );

  /// A light that is seen on dark and on bright pictures.
  static void _addDot(
    Mesh mesh,
    Offset at,
    double radius,
    Color color,
    double strength,
  ) {
    _addGlow(mesh, at, radius * 4, _dark(color), 0.4 * strength);
    _addGlow(mesh, at, radius * 3, color, 0.85 * strength);
    _addGlow(mesh, at, radius * 1.6, _white, strength);
  }

  static void _addTwinkle(
    Mesh mesh,
    Offset at,
    double radius,
    Color color,
    double strength,
  ) {
    _addGlow(mesh, at, radius * 0.8, _dark(color), 0.5 * strength);
    mesh.addStar(at, radius, alpha: strength, color: color);
  }

  static Color _dark(Color color) =>
      HSLColor.fromColor(color).withLightness(0.33).toColor();

  @override
  bool shouldRepaint(CardSparksPainter old) =>
      old.style != style ||
      old.pulse != pulse ||
      !listEquals(old.colors, colors);
}

/// One thing that rises over a [card], at one moment of its life.
class const _Spark(
  final int index,

  /// From 0 to 1.
  final double age,

  /// Where it starts, from the left to the right.
  final double across,
  final Size card,
) {
  /// The same from 0 to 1 every time.
  double get chance => sparkChance(index, 5);

  /// What all sizes are made of.
  double get unit => card.width / 114;
  double get size => unit * (1 + 1.4 * chance);
  double get strength => math.min(1, 1.4 * math.sin(math.pi * age));
  Offset get start => Offset(card.width * across, card.height * 0.84);
  Offset get at => atAge(age);

  Offset atAge(double age) {
    final life = age.clamp(0.0, 1.0);
    final height = 0.2 + 0.55 * sparkChance(index, 4);
    return start +
        Offset(
          math.sin(life * 6 + index * 2) * 6 * unit,
          -card.height * height * (1 - math.pow(1 - life, 1.6)),
        );
  }
}
