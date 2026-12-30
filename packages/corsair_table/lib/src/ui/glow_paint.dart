import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../look/player_look.dart';
import '../look/power.dart';
import 'band_mesh.dart';
import 'custom_frame.dart' show sparkChance;
import 'glow_powers.dart';

/// A place on the edge of something: the direction out of it, and how much of
/// the way around it is before it, from 0 to 1.
typedef _Spot = ({Offset at, Offset out, double way});

/// What goes on around the edge of something that waits for the player.
/// Everything is made of a few triangles, so that phones keep up.
sealed class GlowPaint {
  /// Paint of [style] that shines up to about [reach] out of [edge]. With a
  /// [reach] of 0, all of it stays inside, for what is cut off at its edge.
  /// A [shape] of a shield is about as large as [edge] and lies in front of it.
  factory GlowPaint(
    GlowStyle style, {
    required RRect edge,
    required Color color,
    required double reach,
    BlockShape shape = .card,

    /// Those of a [GlowStyle.power], if not its own.
    PowerTones? tones,
    int seed = 0,
  }) {
    final spots = switch (shape) {
      .card => _around(edge),
      .shield => _shieldOn(edge.outerRect),
    };
    if (style.power case final power? when reach > 0) {
      return _PowerBorder(edge, color, reach, spots, power, tones, seed, shape);
    }
    return switch (style) {
      // A power needs room around it. On what is cut off at its edge, there is
      // only light in its color.
      _ when style.power != null => _RunningLights(edge, color, reach, spots),
      .lights => _RunningLights(edge, color, reach, spots),
      .flames => _Flames(edge, color, reach, spots),
      _ => _Waves(edge, color, reach, spots),
    };
  }

  /// A [color] that warns, for what a tap uses up: the whole edge glows, and
  /// short bolts crackle along it, at other places for each [seed].
  factory GlowPaint.warning({
    required RRect edge,
    required Color color,
    required double reach,
    required int seed,
  }) => _Warning(edge, color, reach, _around(edge), seed);

  GlowPaint._(this._edge, this._line, this._reach, this._spots) {
    // A dark color of the light theme would look like dirt, not like light.
    final hsl = HSLColor.fromColor(_line);
    final bright = hsl
        .withSaturation(math.min(1, hsl.saturation * 2))
        .withLightness(hsl.lightness.clamp(0.52, 0.62));
    _color = bright.toColor();
    _deep = bright
        // More red, but red itself would turn pink.
        .withHue(math.max(0, bright.hue - 26))
        .withLightness(0.48)
        .toColor();
    _hot = Color.lerp(_color, _white, 0.8)!;
  }

  static const _white = Color(0xFFFFFFFF);

  final RRect _edge;
  final Color _line;
  final double _reach;
  final List<_Spot> _spots;

  /// The bright form of the color, one for what is further out, and nearly
  /// white.
  late final Color _color;
  late final Color _deep;
  late final Color _hot;

  bool get _isInside => _reach <= 0;

  /// How far the light reaches. Below zero, that is into the edge.
  /// Words are close to the edge of a low panel.
  double get _far => _isInside
      ? -math.min<double>(13, _edge.shortestSide * 0.18)
      : _reach * 1.35;

  /// Adds everything at [time] of the beat, from 0 to 1.
  void _addTo(Mesh mesh, double time);

  /// Paints it at [time] of the beat, from 0 to 1. At both ends, only a thin
  /// border is there.
  void paint(Canvas canvas, double time) {
    final mesh = Mesh(_color);
    _addTo(mesh, time);
    if (_isInside) {
      canvas
        ..save()
        ..clipRRect(_edge);
    }
    mesh.drawOn(canvas);
    if (_isInside) canvas.restore();
  }

  /// How long a beat is, in seconds.
  static const beat = 1.8;

  /// Paints it [seconds] after it came: in one beat, or [isSteady] without an
  /// end.
  void paintAfter(Canvas canvas, double seconds, {required bool isSteady}) =>
      paint(canvas, isSteady ? seconds / beat % 1 : seconds / beat);

  /// How strong all of it is: it comes quickly, stays, and goes.
  static double _strengthAt(double time) =>
      _ease(time / 0.22) * (1 - _ease((time - 0.68) / 0.32));

  /// Light from the edge on, which gets weaker and changes its color on its way.
  void _shine(
    Mesh mesh,
    ({double power, double far}) Function(int index) at, {
    required Color from,
    required Color to,

    /// How strong it still is at a part of its way.
    double Function(double part) fade = _soft,

    /// Where the ends lean to, for each pixel that they are out.
    Offset lean = .zero,
  }) {
    const rings = 6;
    for (var ring = 0; ring <= rings; ring++) {
      final part = ring / rings;
      final color = Color.lerp(from, to, _ease(part / 0.4))!;
      final rest = fade(part);
      if (ring > 0) mesh.join(_spots.length);
      for (final (index, spot) in _spots.indexed) {
        final (:power, :far) = at(index);
        mesh.add(
          spot.at.dx + lean.dx * far * part * part,
          spot.at.dy + lean.dy * far * part * part,
          spot.out,
          far * part,
          power * rest,
          color: color,
        );
      }
    }
  }

  /// A line just inside of the edge. It fades over one pixel outside, so that
  /// nothing dark is seen between it and the light.
  void _border(
    Mesh mesh,
    double width,
    Color color,
    double Function(int index) alphaAt,
  ) {
    for (final (row, out) in [1.0, 0.0, 1 - width, -width].indexed) {
      if (row > 0) mesh.join(_spots.length);
      final isEnd = row == 0 || row == 3;
      for (final (index, spot) in _spots.indexed) {
        mesh.add(
          spot.at.dx,
          spot.at.dy,
          spot.out,
          out,
          isEnd ? 0 : alphaAt(index),
          color: color,
        );
      }
    }
  }

  _Spot _spotAt(double way) =>
      _spots.firstWhere((spot) => spot.way >= way, orElse: () => _spots.last);

  static double _soft(double part) => math.pow(1 - part, 1.8).toDouble();

  static double _full(double part) => 1 - part * part;

  static double _ease(double part) =>
      Curves.easeInOut.transform(part.clamp(0, 1));

  /// Places all around [edge], clockwise from the upper left corner. The last is
  /// the first again. Each corner has some of them, however sharp it is, so that
  /// light is round there further out.
  static List<_Spot> _around(RRect edge) {
    const turns = 6;
    final radius = math.min(edge.tlRadiusX, edge.shortestSide / 2);
    final inner = edge.outerRect.deflate(radius);
    final arc = math.pi / 2 * radius;
    final total = 2 * (inner.width + inner.height) + 4 * arc;
    // On a large panel they are further apart.
    final step = math.max(6, total / 200);
    final spots = <_Spot>[];
    var before = 0.0;
    void add(Offset middle, double angle, double along) {
      final out = Offset(math.cos(angle), math.sin(angle));
      final way = math.min<double>(1, (before + along) / total);
      spots.add((at: middle + out * radius, out: out, way: way));
    }

    // Each side with the corner after it, on the line through the middles of the
    // corners.
    for (final (side, (from, to)) in [
      (inner.topLeft, inner.topRight),
      (inner.topRight, inner.bottomRight),
      (inner.bottomRight, inner.bottomLeft),
      (inner.bottomLeft, inner.topLeft),
    ].indexed) {
      final angle = (side - 1) * math.pi / 2;
      final length = (to - from).distance;
      final count = math.max(1, (length / step).round());
      for (var i = 0; i < count; i++) {
        final part = i / count;
        add(Offset.lerp(from, to, part)!, angle, length * part);
      }
      before += length;
      for (var i = 0; i < turns; i++) {
        final part = i / turns;
        add(to, angle + math.pi / 2 * part, arc * part);
      }
      before += arc;
    }
    add(inner.topLeft, -math.pi / 2, 0);
    return spots;
  }

  /// Places all around a shield on [card], as [_around] has them for the card.
  /// It is a little larger than the card, and only the lower corners stick out.
  static List<_Spot> _shieldOn(Rect card) {
    final unit = card.width;
    final top = card.top - unit * 0.07;
    final side = card.right + unit * 0.07;
    final tip = card.bottom + unit * 0.13;
    final middle = card.center.dx;
    final corner = unit * 0.1;
    final bend = card.top + card.height * 0.5;

    // The right half, from the middle of the top to the tip.
    // Each part leaves out its last place, which is the first of the next one.
    final half = <(Offset, Offset)>[];
    void line(Offset from, Offset to, Offset out, int count) {
      for (var i = 0; i < count; i++) {
        half.add((Offset.lerp(from, to, i / count)!, out));
      }
    }

    line(
      Offset(middle, top),
      Offset(side - corner, top),
      const Offset(0, -1),
      10,
    );
    for (var i = 0; i < 6; i++) {
      final out = Offset.fromDirection((i / 6 - 1) * math.pi / 2);
      half.add((Offset(side - corner, top + corner) + out * corner, out));
    }
    line(
      Offset(side, top + corner),
      Offset(side, bend),
      const Offset(1, 0),
      14,
    );
    final points = [
      Offset(side, bend),
      Offset(side, bend + (tip - bend) * 0.5),
      Offset(middle + (side - middle) * 0.5, tip - (tip - bend) * 0.17),
      Offset(middle, tip),
    ];
    const steps = 22;
    for (var i = 0; i <= steps; i++) {
      final t = i / steps;
      final s = 1 - t;
      final at =
          points[0] * (s * s * s) +
          points[1] * (3 * s * s * t) +
          points[2] * (3 * s * t * t) +
          points[3] * (t * t * t);
      final along =
          (points[1] - points[0]) * (s * s) +
          (points[2] - points[1]) * (2 * s * t) +
          (points[3] - points[2]) * (t * t);
      half.add((at, Offset(along.dy, -along.dx) / along.distance));
    }
    // Light is round further out of the tip.
    final last = half.last.$2.direction;
    for (var i = 1; i <= 4; i++) {
      final angle = last + (math.pi / 2 - last) * i / 4;
      half.add((points.last, Offset.fromDirection(angle)));
    }

    final all = [
      ...half,
      for (final (at, out) in half.reversed.skip(1))
        (Offset(2 * middle - at.dx, at.dy), Offset(-out.dx, out.dy)),
    ];
    final ways = [0.0];
    for (var i = 1; i < all.length; i++) {
      ways.add(ways.last + (all[i].$1 - all[i - 1].$1).distance);
    }
    return [
      for (final (i, (at, out)) in all.indexed)
        (at: at, out: out, way: ways[i] / ways.last),
    ];
  }
}

/// A glow that swells, with a few short bolts of lightning close to the edge.
class _Warning extends GlowPaint {
  _Warning(super._edge, super._line, super._reach, super._spots, this._seed)
    : super._();

  final int _seed;

  double _chance(int index, int count) =>
      sparkChance(index, count, seed: _seed);

  /// Below a bolt, so that it is seen on the glow.
  static const _dark = Color(0xFFA80C12);

  static const _bolts = 5;
  static const _bends = 6;

  /// How often each bolt strikes in a beat, every time at another place.
  static const _strikes = 5;

  /// How often a bolt bends into another shape during a strike. It moves there
  /// with every frame, because one that only jumps looks like a slow film.
  static const _shapes = 4;

  @override
  void _addTo(Mesh mesh, double time) {
    final strength = GlowPaint._strengthAt(time);
    _shine(
      mesh,
      from: _line,
      to: _line,
      (_) => (power: 0.5 + 0.35 * strength, far: _far * 0.62),
    );
    // Some of it falls on the card.
    _shine(
      mesh,
      from: _line,
      to: _line,
      (_) => (power: 0.55 * strength, far: -_reach * 0.45),
    );
    _border(mesh, 4, _line, (_) => 1);
    if (strength < 0.1) return;
    for (var bolt = 0; bolt < _bolts; bolt++) {
      // They strike one after the other, not all at once.
      final strikes = time * _strikes + bolt / _bolts;
      final index = strikes.floor() * _bolts + bolt;
      final age = strikes % 1.0;
      final alpha =
          strength *
          GlowPaint._ease(age / 0.15) *
          (1 - GlowPaint._ease((age - 0.6) / 0.4));
      if (alpha < 0.02) continue;
      // Parts of the way around. It grows, and runs on to one of the sides.
      final long =
          (0.03 + 0.05 * _chance(index, 2)) *
          (0.4 + 0.6 * GlowPaint._ease(age / 0.3));
      final run = (_chance(index, 0) < 0.5 ? -0.04 : 0.04) * age;
      final middle = _chance(index, 1) + run;
      final shape = (age * _shapes).floor();
      final turned = GlowPaint._ease(age * _shapes - shape);
      double offAt(int bend, int shape) =>
          _chance(index, 3 + bend + shape * (_bends + 1)) - 0.3;
      final points = [
        for (var bend = 0; bend <= _bends; bend++)
          () {
            final spot = _between((middle + long * (bend / _bends - 0.5)) % 1);
            final before = offAt(bend, shape);
            final off = before + (offAt(bend, shape + 1) - before) * turned;
            return spot.at + spot.out * (_reach * 0.3 * off);
          }(),
      ];
      final wide = math.max<double>(0.9, _reach * 0.05);
      _addBolt(mesh, points, wide * 2.4, _dark, 0.8 * alpha);
      _addBolt(mesh, points, wide, _hot, alpha);
    }
  }

  /// The place at [way] itself, and not only the next one that there is.
  ({Offset at, Offset out}) _between(double way) {
    final next = math.max(1, _spots.indexWhere((spot) => spot.way >= way));
    final (a, b) = (_spots[next - 1], _spots[next]);
    final part = b.way > a.way ? (way - a.way) / (b.way - a.way) : 0.0;
    return (
      at: Offset.lerp(a.at, b.at, part)!,
      out: Offset.lerp(a.out, b.out, part)!,
    );
  }

  /// A line through [points] that fades to both sides, and is thin at its ends.
  void _addBolt(
    Mesh mesh,
    List<Offset> points,
    double half,
    Color color,
    double alpha,
  ) {
    for (final (index, at) in points.indexed) {
      final along =
          points[math.min(index + 1, points.length - 1)] -
          points[math.max(index - 1, 0)];
      final side =
          Offset(-along.dy, along.dx) / math.max(0.001, along.distance);
      final isEnd = index == 0 || index == points.length - 1;
      final wide = isEnd ? 0.2 : half;
      if (index > 0) mesh.join(4);
      mesh
        ..add(at.dx, at.dy, side, wide * 0.6 + 0.8, 0, color: color)
        ..add(at.dx, at.dy, side, wide * 0.6, alpha, color: color)
        ..add(at.dx, at.dy, side, -wide * 0.6, alpha, color: color)
        ..add(at.dx, at.dy, side, -wide * 0.6 - 0.8, 0, color: color);
    }
  }
}

/// Two lights that run around the edge, each with a tail and sparks that fall
/// off it.
class _RunningLights extends GlowPaint {
  _RunningLights(super._edge, super._line, super._reach, super._spots)
    : super._();

  /// How much of the way around each light runs in a beat. Together they pass
  /// every place.
  static const _run = 0.84;
  static const _sparks = 7;

  /// How bright it is so far [behind] a light. Right before one, it is nearly
  /// around.
  static double _heat(double behind) =>
      math.max(math.exp(-behind * 5.5), math.exp((behind - 1) * 60));

  static double _headAt(double time, double from) => (from + _run * time) % 1.0;

  @override
  void _addTo(Mesh mesh, double time) {
    final strength = GlowPaint._strengthAt(time);
    final star = _isInside ? 15.0 : _reach * 1.25;
    final heads = [
      for (final from in const [0.0, 0.5]) _headAt(time, from),
    ];
    final heats = [
      for (final spot in _spots)
        strength *
            math.max(
              _heat((heads.first - spot.way) % 1.0),
              _heat((heads.last - spot.way) % 1.0),
            ),
    ];
    _shine(
      mesh,
      from: _color,
      to: _deep,
      (_) => (power: 0.26 * strength, far: _far * 0.6),
    );
    _shine(
      mesh,
      from: _hot,
      to: _color,
      (index) => (power: heats[index], far: _far * (0.35 + heats[index])),
    );
    _border(mesh, 3, _line, (_) => 0.45 + 0.2 * strength);
    _border(mesh, 4, GlowPaint._white, (index) => heats[index]);
    for (final (light, head) in heads.indexed) {
      mesh.addStar(_spotAt(head).at, star, alpha: strength);
      for (var spark = 0; spark < _sparks; spark++) {
        final start = 0.12 + spark * 0.1;
        final age = (time - start) / 0.32;
        if (age <= 0 || age >= 1) continue;
        final from = _spotAt(_headAt(start, light / 2));
        final along = Offset(-from.out.dy, from.out.dx);
        mesh.addStar(
          from.at +
              from.out * (_far * (0.2 + 0.7 * sparkChance(spark, 3)) * age) +
              along * (star * 0.4 * age),
          star * 0.34 * (0.6 + 0.6 * sparkChance(spark, 5)),
          alpha: strength * math.sin(math.pi * age),
        );
      }
    }
  }
}

/// Fire that burns out of the edge, with embers that rise.
class _Flames extends GlowPaint {
  _Flames(super._edge, super._line, super._reach, super._spots) : super._() {
    final width = _isInside ? 26.0 : math.max(12, _reach);
    final around = 2 * (_edge.width + _edge.height);
    // Whole numbers, so that the last flame meets the first.
    _wide = (around / width).round();
    _narrow = (around / width * 1.7).round();
  }

  static const _embers = 16;

  /// How many flames there are, and how many smaller ones between them.
  late final int _wide;
  late final int _narrow;

  /// How high the flames are at [way] around the edge.
  double _height(double way, double time, double strength, double shift) {
    const turn = 2 * math.pi;
    final sway = 1.3 * math.sin(turn * 3 * way + 4 * time);
    final wide = math.sin(math.pi * _wide * way + 5 * time + shift + sway);
    final narrow = math.sin(math.pi * _narrow * way - 7 * time + shift * 2);
    final size = 0.6 + 0.4 * math.sin(turn * 5 * way + 6 * time + shift);
    return (0.28 + 0.75 * (1 - wide.abs()) * size + 0.3 * (1 - narrow.abs())) *
        (0.4 + 0.6 * strength);
  }

  @override
  void _addTo(Mesh mesh, double time) {
    final strength = GlowPaint._strengthAt(time);
    final lean = _isInside ? Offset.zero : const Offset(0, -0.35);
    _shine(
      mesh,
      from: _deep,
      to: _deep,
      (_) => (power: 0.35 * strength, far: _far * 1.3),
    );
    for (final (power, size, shift, from, to) in [
      (0.85, 1.05, 0.0, _color, _deep),
      (0.95, 0.6, 2.0, _hot, _color),
    ]) {
      _shine(
        mesh,
        from: from,
        to: to,
        fade: GlowPaint._full,
        lean: lean,
        (index) => (
          power: power * strength,
          far: _far * size * _height(_spots[index].way, time, strength, shift),
        ),
      );
    }
    _border(
      mesh,
      3,
      Color.lerp(_line, _hot, 0.6 * strength)!,
      (_) => 0.45 + 0.55 * strength,
    );
    for (var ember = 0; ember < _embers; ember++) {
      final age = (time - sparkChance(ember, 1) * 0.55) / 0.42;
      if (age <= 0 || age >= 1) continue;
      final from = _spotAt(sparkChance(ember, 2));
      final sway = math.sin(age * 7 + ember) * _reach * 0.15;
      mesh.addStar(
        from.at +
            from.out * (_far * (0.3 + 0.5 * age)) +
            Offset(sway, -_reach * 1.3 * age),
        (_isInside ? 3 : _reach * 0.24) * (0.6 + sparkChance(ember, 4)),
        alpha: strength * math.sin(math.pi * age),
      );
    }
  }
}

/// Rings of light that leave the edge with each beat, stars that fly off, and a
/// gleam that passes over what is inside.
class _Waves extends GlowPaint {
  _Waves(super._edge, super._line, super._reach, super._spots) : super._();

  static const _stars = 14;

  @override
  void _addTo(Mesh mesh, double time) {
    final strength = GlowPaint._strengthAt(time);
    _shine(
      mesh,
      from: _color,
      to: _deep,
      (_) => (power: 0.6 * strength, far: _far * 0.7),
    );
    for (final start in const [0.05, 0.27]) {
      final age = (time - start) / 0.62;
      if (age > 0 && age < 1) _addWave(mesh, age);
    }
    _border(
      mesh,
      3.5,
      Color.lerp(_line, _hot, strength)!,
      (_) => 0.45 + 0.55 * strength,
    );
    for (var star = 0; star < _stars; star++) {
      final age = (time - 0.08 - sparkChance(star, 1) * 0.35) / 0.5;
      if (age <= 0 || age >= 1) continue;
      final from = _spotAt((star + sparkChance(star, 2)) / _stars);
      final gone = 1 - (1 - age) * (1 - age);
      final way = 0.1 + (0.7 + 0.7 * sparkChance(star, 3)) * gone;
      mesh.addStar(
        from.at + from.out * (_far * way),
        (_isInside ? 6 : _reach * 0.5) *
            (0.5 + 0.8 * sparkChance(star, 4)) *
            math.sin(math.pi * math.sqrt(age)),
        alpha: math.sin(math.pi * age),
      );
    }
  }

  void _addWave(Mesh mesh, double age) {
    const rings = 6;
    final gone = 1 - math.pow(1 - age, 2.2);
    final wide = (_isInside ? 3 : _reach * 0.36) * (0.5 + 0.5 * gone);
    for (var ring = 0; ring <= rings; ring++) {
      final place = ring / rings * 2 - 1;
      final power = 0.95 * (1 - age) * math.pow(1 - place.abs(), 1.4);
      final color = Color.lerp(_hot, _color, place.abs());
      final way = math.max<double>(
        0,
        _far.abs() * (_isInside ? 0.9 : 1.35) * gone + place * wide,
      );
      if (ring > 0) mesh.join(_spots.length);
      for (final (:at, :out, way: _) in _spots) {
        mesh.add(at.dx, at.dy, out, way * _far.sign, power, color: color);
      }
    }
  }

  @override
  void paint(Canvas canvas, double time) {
    super.paint(canvas, time);
    // On a panel full of words it would only disturb.
    if (_isInside) return;
    final gleam = Mesh(_hot);
    final middle = -0.4 + 1.8 * GlowPaint._ease((time - 0.1) / 0.65);
    for (var line = 0; line <= 4; line++) {
      final place = line / 4 * 2 - 1;
      final x = _edge.left + _edge.width * (middle + place * 0.22);
      final power = 0.42 * (1 - place.abs());
      final slant = _edge.width * 0.2;
      if (line > 0) gleam.join(2);
      gleam
        ..add(x, _edge.top, const Offset(1, 0), slant, power)
        ..add(x, _edge.bottom, const Offset(1, 0), -slant, power);
    }
    canvas
      ..save()
      ..clipRRect(_edge);
    gleam.drawOn(canvas);
    canvas.restore();
  }
}

/// A border that looks like a power.
class _PowerBorder extends GlowPaint {
  _PowerBorder(
    super._edge,
    super._line,
    super._reach,
    super._spots,
    Power power,
    PowerTones? tones,
    int seed,
    BlockShape shape,
  ) : _glow = PowerGlow(
        power,
        edge: _edge.outerRect,
        spots: [for (final (:at, :out, way: _) in _spots) (at: at, out: out)],
        reach: _reach,
        line: _line,
        tones: tones,
        seed: seed,
        // Beside a card is mostly another one. A shield is in front of it.
        isTight: shape == .card,
      ),
      super._();

  final PowerGlow _glow;

  @override
  void _addTo(Mesh mesh, double time) {}

  @override
  void paint(Canvas canvas, double time) => _glow.paint(
    canvas,
    time * GlowPaint.beat,
    GlowPaint._ease(time / 0.18) * (1 - GlowPaint._ease((time - 0.78) / 0.22)),
  );

  @override
  void paintAfter(Canvas canvas, double seconds, {required bool isSteady}) =>
      isSteady
      ? _glow.paint(canvas, seconds, GlowPaint._ease(seconds / 0.35))
      : super.paintAfter(canvas, seconds, isSteady: false);
}
