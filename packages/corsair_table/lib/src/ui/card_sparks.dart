import 'dart:math' as math;

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'band_mesh.dart';
import 'card_tile.dart';
import 'custom_frame.dart' show sparkChance;

/// What rises from the buttons of a card with every beat and goes out over the
/// card. Each color has something of its own: embers, leaves, bubbles, stars,
/// smoke, and lightning. A card with two colors has the first on its left half.
class CardSparksPainter({
  /// Each beat, from 0 to 1.
  required final Animation<double> pulse,

  /// Those of the card. Without any, it is like a black one.
  required final List<CardColor> colors,
}) extends CustomPainter {
  this : super(repaint: pulse);

  static const _count = 26;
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
    for (var index = 0; index < _count; index++) {
      // All of them are out before the beat ends.
      final start = sparkChance(index, 1) * 0.46;
      final age = (time - start) / (0.42 + 0.1 * sparkChance(index, 2));
      if (age <= 0 || age >= 1) continue;
      final across = 0.06 + 0.88 * sparkChance(index, 3);
      final spark = _Spark(index, age, across, size);
      switch (_colorAt(across)) {
        case .red:
          _addEmber(mesh, spark);
        case .green:
          _addLeaf(mesh, spark);
        case .blue:
          _addBubble(mesh, spark);
        case .purple:
          _addStar(mesh, spark);
        case .black:
          _addSmoke(mesh, spark);
        case .yellow:
          _addLightning(mesh, spark);
      }
    }
    mesh.drawOn(canvas);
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
    double ease(double part) => Curves.easeInOut.transform(part.clamp(0, 1));
    const beams = 6;
    const steps = 4;
    final strength = ease(time / 0.2) * (1 - ease((time - 0.7) / 0.3));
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
      old.pulse != pulse || !listEquals(old.colors, colors);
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
