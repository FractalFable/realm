import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../look/power.dart';
import 'band_mesh.dart';
import 'custom_frame.dart' show sparkChance;

const _shade = Power.shade;
const _white = Color(0xFFFFFFFF);
const _tau = 2 * math.pi;

double _chance(int index, [int count = 0]) => sparkChance(index, count);

/// The border of one card. Everything is made of triangles in one mesh, so that
/// a full hand of them moves with every frame.
class PowerGlow {
  /// Paint around the [edge] of a card or a panel, whose [spots] are places all
  /// around, clockwise from the upper left. The last is the first again.
  PowerGlow(
    this.power, {
    required this.edge,
    required List<({Offset at, Offset out})> spots,
    required double reach,
    required this.line,
    PowerTones? tones,
    this.seed = 0,
    this.isTight = false,
  }) : tones = tones ?? power.colors,
       _unit = reach / 16 {
    _measure(spots);
  }

  final Power power;
  final Rect edge;
  final PowerTones tones;

  /// The color of the thin border while the rest of it is not there.
  final Color line;

  /// Cards beside each other with another one do not all do the same at once.
  final int seed;

  /// Whether other cards are close on both sides, so that it is narrower there.
  final bool isTight;

  /// A hundredth of the width of a card.
  final double _unit;

  static const _places = 480;
  final _at = <Offset>[];
  final _out = <Offset>[];

  /// The places on the lower edge, from which something can hang.
  late final List<int> _lower = [
    for (final (i, out) in _out.indexed)
      if (out.dy > 0.6) i,
  ];

  /// How long the way around is, a little outside of the edge.
  late final double _round;

  late Mesh _mesh;
  double _t = 0;

  /// The unit while it grows and goes.
  double _s = 0;

  /// Evenly spread places around.
  void _measure(List<({Offset at, Offset out})> spots) {
    final far = _unit * 5;
    Offset outer(({Offset at, Offset out}) spot) => spot.at + spot.out * far;
    final ways = [0.0];
    for (var i = 1; i < spots.length; i++) {
      ways.add(ways.last + (outer(spots[i]) - outer(spots[i - 1])).distance);
    }
    _round = ways.last;
    var next = 1;
    for (var i = 0; i < _places; i++) {
      final way = i / _places * _round;
      while (next < spots.length - 1 && ways[next] < way) {
        next++;
      }
      final long = ways[next] - ways[next - 1];
      final part = long == 0 ? 0.0 : (way - ways[next - 1]) / long;
      final (a, b) = (spots[next - 1], spots[next]);
      _at.add(Offset.lerp(a.at, b.at, part)!);
      _out.add(_reachOf(_unitOf(Offset.lerp(a.out, b.out, part)!)));
    }
  }

  /// How far something reaches in the direction [out].
  Offset _reachOf(Offset out) =>
      isTight ? out * (1 - 0.5 * out.dx * out.dx) : out;

  /// The place at [part] of the lower edge, from 0 to 1.
  (Offset, Offset) _below(double part) {
    final i = _lower[(part.clamp(0, 0.999) * _lower.length).floor()];
    return (_at[i], _out[i]);
  }

  /// The place at [way] around, from 0 to 1 and on, and the direction out.
  (Offset, Offset) _rim(double way) {
    final x = (way % 1) * _places;
    final (i, part) = (x.floor() % _places, x - x.floor());
    final next = (i + 1) % _places;
    return (
      Offset.lerp(_at[i], _at[next], part)!,
      Offset.lerp(_out[i], _out[next], part)!,
    );
  }

  /// A whole number of things that are about [gap] units apart.
  int _fit(double gap) => (_round / (_unit * gap)).round();

  /// Paints it at [time] in seconds, as strong as [strength], from 0 to 1.
  /// While it is weak, a thin border says that it is still there.
  void paint(Canvas canvas, double time, double strength) {
    // Not the start, when nothing has come loose yet.
    _t = 20 + time + seed % 97 * 7.3;
    _s = _unit * strength;
    _mesh = Mesh(_white);
    if (strength < 1) {
      _ring(line, (_) => -3, (_) => 0, alpha: 1 - strength);
    }
    if (strength <= 0.02) return _mesh.drawOn(canvas);
    final (deep, body, light) = tones;
    switch (power) {
      case .fire:
        _fire(deep, body, light);
      case .magma:
        _magma(deep, body, light);
      case .lightning:
        _lightning(deep, body, light);
      case .ice:
        _ice(deep, body, light);
      case .smoke:
        _smoke(deep, body, light);
      case .sand:
        _sand(deep, body, light);
      case .water:
        _water(deep, body, light);
      case .darkness:
        _darkness(deep, body, light);
      case .poison:
        _poison(deep, body, light);
      case .rubber:
        _rubber(deep, body, light);
      case .strings:
        _strings(deep, body, light);
      case .slash:
        _slash(deep, body, light);
      case .aura:
        _aura(deep, body, light);
      case .quake:
        _quake(canvas, deep, body, light);
      case .metal:
        _metal(deep, body, light);
      case .room:
        _room(deep, body, light);
      case .petals:
        _petals(deep, body, light);
      case .hearts:
        _hearts(deep, body, light);
      case .music:
        _music(deep, body, light);
    }
    _mesh.drawOn(canvas);
  }

  // Parts.

  /// A band all around, from [low] to [high] out of the edge. What is further
  /// out leans to [lean].
  void _ring(
    Color color,
    double Function(double way) low,
    double Function(double way) high, {
    double alpha = 1,
    int steps = 240,
    Offset lean = .zero,
  }) {
    for (var i = 0; i <= steps; i++) {
      final way = i / steps;
      final (at, out) = _rim(way);
      final (a, b) = (low(way), high(way));
      if (i > 0) _mesh.join(4);
      for (final (off, power) in [
        (b + 0.6, 0.0),
        (b - 0.4, alpha),
        (a + 0.4, alpha),
        (a - 0.6, 0.0),
      ]) {
        final far = math.max(0, off);
        _mesh.add(
          at.dx + lean.dx * far,
          at.dy + lean.dy * far,
          out,
          off,
          power,
          color: color,
        );
      }
    }
  }

  /// Soft light out of the edge.
  void _halo(Color color, double power, double far) {
    const steps = 96;
    const rings = 5;
    for (var ring = 0; ring <= rings; ring++) {
      final part = ring / rings;
      if (ring > 0) _mesh.join(steps + 1);
      for (var i = 0; i <= steps; i++) {
        final (at, out) = _rim(i / steps);
        _mesh.add(
          at.dx,
          at.dy,
          out,
          far * part,
          power * math.pow(1 - part, 1.8),
          color: color,
        );
      }
    }
  }

  /// A band along [stops], each with half of its width.
  void _band(List<(Offset, double)> stops, Color color, {double alpha = 1}) {
    for (final (i, (at, half)) in stops.indexed) {
      final before = stops[math.max(0, i - 1)].$1;
      final after = stops[math.min(stops.length - 1, i + 1)].$1;
      final (a, b) = (_unitOf(at - before), _unitOf(after - at));
      final along = _unitOf(a + b);
      final side = Offset(-along.dy, along.dx);
      // At a sharp corner it is wider, so that it stays as wide on both sides.
      final way = b == Offset.zero ? a : b;
      final turn = (along.dx * way.dx + along.dy * way.dy).abs();
      final wide = half / turn.clamp(0.45, 1);
      final power = alpha * math.min(1, half * 2);
      if (i > 0) _mesh.join(4);
      _mesh
        ..add(at.dx, at.dy, side, wide + 0.6, 0, color: color)
        ..add(at.dx, at.dy, side, math.max(0, wide - 0.4), power, color: color)
        ..add(
          at.dx,
          at.dy,
          side,
          -math.max<double>(0, wide - 0.4),
          power,
          color: color,
        )
        ..add(at.dx, at.dy, side, -wide - 0.6, 0, color: color);
    }
  }

  static Offset _unitOf(Offset way) {
    final long = way.distance;
    return long < 0.0001 ? Offset.zero : way / long;
  }

  /// A shape whose [corners] can all be seen from [at], with a [line] around it.
  void _shape(
    Offset at,
    List<Offset> corners,
    Color fill, {
    Color? line,
    double wide = 0,
    double alpha = 1,
  }) {
    if (line != null) {
      _mesh.addShape(at, corners, line, grow: wide, alpha: alpha);
    }
    _mesh.addShape(at, corners, fill, alpha: alpha);
  }

  static final _circle = [
    for (var i = 0; i < 14; i++) Offset.fromDirection(i * _tau / 14),
  ];
  static final _smallCircle = [
    for (var i = 0; i < 8; i++) Offset.fromDirection(i * _tau / 8),
  ];

  void _dot(
    Offset at,
    double radius,
    Color fill, {
    Color? line,
    double wide = 0,
    double alpha = 1,
  }) {
    if (radius < 0.2) return;
    final corners = radius < 3.5 ? _smallCircle : _circle;
    if (line != null) {
      _mesh.addShape(at, corners, line, scale: radius + wide, alpha: alpha);
    }
    _mesh.addShape(at, corners, fill, scale: radius, alpha: alpha);
  }

  static List<Offset> _turned(
    List<(double, double)> points,
    double turn,
    double scale,
  ) {
    final (c, s) = (math.cos(turn) * scale, math.sin(turn) * scale);
    return [for (final (x, y) in points) Offset(x * c - y * s, x * s + y * c)];
  }

  static double _ease(double part) =>
      Curves.easeInOut.transform(part.clamp(0, 1));

  /// Lives one after the other: which one it is, and how old, from 0 to 1.
  (int, double) _life(int index, double pace, [int count = 1]) {
    final lives = _t * pace + _chance(index, count);
    return (lives.floor(), lives - lives.floor());
  }

  // The powers.

  void _fire(Color deep, Color body, Color light) {
    final many = _fit(12);
    final small = _fit(7);
    double high(double way, double phase, double share) {
      final (_, out) = _rim(way);
      final sway = 1.2 * math.sin(_tau * 5 * way + _t * 2.4 + phase);
      final big =
          1 - math.sin(math.pi * many * way + sway + _t * 2.6 + phase).abs();
      final low = 1 - math.sin(math.pi * small * way - _t * 4.4 + phase).abs();
      final size = 0.6 + 0.4 * math.sin(_tau * 7 * way + _t * 5 + phase * 2);
      // It burns up, so it is low below the card.
      final up = 0.8 - 0.35 * out.dy;
      return _s * (1.6 + (14 * big * big * size + 4.5 * low) * up * share);
    }

    const lean = Offset(0, -0.4);
    _halo(body, 0.55, _s * 26);
    for (final (color, phase, share, more, low) in [
      (_shade, 0.0, 1.0, 1.0, -2.4),
      (deep, 0.0, 1.0, 0.0, -1.7),
      (body, 0.5, 0.74, 0.0, -1.2),
      (light, 1.0, 0.42, 0.0, -0.7),
      (Color.lerp(light, _white, 0.75)!, 1.4, 0.14, -0.6, -0.2),
    ]) {
      _ring(
        color,
        (_) => _s * low,
        (way) => high(way, phase, share) + _s * more,
        steps: 330,
        lean: lean,
      );
    }
    // Tongues that come loose and rise.
    for (var i = 0; i < 22; i++) {
      final (born, age) = _life(i, 1.3);
      final (at, out) = _rim(_chance(i, born + 2));
      final size = _s * (3.4 - 3.1 * age) * (0.6 + 0.7 * _chance(i, born + 9));
      final here =
          at +
          out * _s * (6 + 5 * age) +
          Offset(math.sin(_t * 6 + i) * _s * 1.4, -_s * 17 * age);
      _shape(
        here,
        _turned(
          const [
            (0, -1.7),
            (0.6, -0.2),
            (0.45, 0.6),
            (0, 0.9),
            (-0.45, 0.6),
            (-0.6, -0.2),
          ],
          math.sin(_t * 9 + i) * 0.4,
          size,
        ),
        i % 3 == 0 ? light : body,
        line: deep,
        wide: _s * 0.7,
      );
    }
  }

  void _magma(Color deep, Color body, Color light) {
    double high(double way, double phase) =>
        _s *
        (4.6 +
            1.5 * math.sin(_tau * 7 * way + _t * 1.1 + phase) +
            1.1 * math.sin(_tau * 13 * way - _t * 1.7 + phase * 2));
    _halo(body, 0.6, _s * 24);
    // It hangs from the lower edge and falls.
    for (var i = 0; i < 9; i++) {
      final (born, age) = _life(i, 0.55);
      final across = 0.04 + 0.92 * _chance(i, born + 3);
      final foot = _below(1 - across).$1 + Offset(0, _s * 2);
      final fall =
          _s * (3 + 5 * age + 26 * math.pow(math.max(0, age - 0.45), 2));
      final size = _s * 2.3 * math.min(1, age * 4) * (1 - 0.5 * age);
      final drop = foot + Offset(0, fall);
      if (age < 0.6) {
        for (final (color, more) in [(_shade, 0.9), (body, 0.0)]) {
          _band([
            (foot, _s * (2.6 + more)),
            (Offset.lerp(foot, drop, 0.5)!, _s * (1.5 * (1 - age) + more)),
            (drop, size * 0.8 + _s * more),
          ], color);
        }
      }
      _dot(drop, size, body, line: _shade, wide: _s * 0.9);
      _dot(drop - Offset(size * 0.25, size * 0.3), size * 0.45, light);
    }
    for (final (color, phase, share, more, low) in [
      (_shade, 0.0, 1.0, 1.0, -2.6),
      (deep, 0.0, 1.0, 0.0, -1.9),
      (body, 0.8, 0.78, 0.0, -1.2),
      (light, 1.7, 0.4, 0.0, 0.2),
    ]) {
      _ring(
        color,
        (_) => _s * low,
        (way) => high(way, phase) * share + _s * more,
      );
    }
    // Crust that swims on it.
    final crusts = _fit(13);
    for (var i = 0; i < crusts; i++) {
      final (at, out) = _rim((i + 0.6 * _chance(i)) / crusts + _t * 0.012);
      final size = _s * (1.7 + 1.6 * _chance(i, 1));
      final turn = _chance(i, 2) * 6 + _t * 0.2;
      _shape(at + out * _s * (0.6 + 3 * _chance(i, 3)), [
        for (var k = 0; k < 7; k++)
          Offset.fromDirection(
            turn + k * _tau / 7,
            size * (0.65 + 0.6 * _chance(i * 7 + k, 4)),
          ),
      ], Color.lerp(deep, _shade, 0.6)!);
    }
    for (var i = 0; i < 12; i++) {
      final (born, age) = _life(i, 0.7, 6);
      final (at, out) = _rim(_chance(i, born + 7));
      _dot(
        at + out * _s * (4 + 5 * age) - Offset(0, _s * 14 * age),
        _s * 1.1 * (1 - age),
        light,
      );
    }
  }

  /// Corners of lightning all around. They move with every frame, because one
  /// that only jumps looks like a slow film.
  List<Offset> _jags(int seed, double gap, double reach, double pace) {
    final count = _fit(gap) ~/ 2 * 2;
    final (shape, turned) = ((_t * pace).floor(), _ease((_t * pace) % 1 * 1.6));
    double value(int i, int kind, double Function(int shape) of) =>
        of(shape) + (of(shape + 1) - of(shape)) * turned;
    final corners = <Offset>[];
    for (var i = 0; i < count; i++) {
      final off = value(
        i,
        0,
        (shape) => _chance(i * 3 + seed, shape * 2 + seed),
      );
      final along = value(
        i,
        1,
        (shape) => _chance(i * 3 + seed + 1, shape * 2 + seed),
      );
      final (at, out) = _rim((i + 0.7 * (along - 0.5)) / count);
      final side = i.isEven ? 1 : -0.25;
      corners.add(at + out * _s * (1.2 + reach * side * (0.25 + off)));
    }
    return [...corners, corners.first, corners[1]];
  }

  /// Short bolts that leave the edge.
  List<List<Offset>> _forks(int count, double pace, double reach) => [
    for (var i = 0; i < count; i++)
      if (_life(i, pace, 3) case (final born, final age))
        () {
          final way = _chance(i, born + 40) + 0.012 * age;
          final (at, out) = _rim(way);
          final along = Offset(-out.dy, out.dx) * (born.isEven ? 1 : -1);
          final grown = _ease(age / 0.35);
          final bends = [at];
          for (var k = 0; k < 4; k++) {
            bends.add(
              bends.last +
                  (out * (k.isOdd ? 0.25 : 1) +
                          along * (k.isOdd ? 1.1 : 0.35)) *
                      _s *
                      reach *
                      grown *
                      (0.5 + _chance(i * 4 + k, born)) *
                      (1 + 0.25 * math.sin(_t * 30 + k * 2 + i)),
            );
          }
          return bends;
        }(),
  ];

  /// How strong each of [_forks] is.
  double _forkPower(int i, double pace) {
    final (_, age) = _life(i, pace, 3);
    return (1 - _ease((age - 0.5) / 0.5)) * _ease(age / 0.1);
  }

  void _drawBolts(
    List<Offset> line,
    List<List<Offset>> forks,
    double pace,
    List<(Color, double alpha, double wide, double thin)> layers,
  ) {
    for (final (color, alpha, wide, thin) in layers) {
      for (final (i, fork) in forks.indexed) {
        final power = _forkPower(i, pace);
        if (power < 0.03) continue;
        _band(
          [
            for (final (k, at) in fork.indexed)
              (at, _s * thin * (1 - 0.8 * k / fork.length)),
          ],
          color,
          alpha: alpha * power,
        );
      }
      _band([for (final at in line) (at, _s * wide)], color, alpha: alpha);
    }
  }

  void _lightning(Color deep, Color body, Color light) {
    final flash = 0.6 + 0.4 * math.sin(_t * 9) * math.sin(_t * 23 + 1);
    _halo(deep, 0.65 + 0.3 * flash, _s * 24);
    _ring(deep, (_) => -_s * 1.4, (_) => _s * 0.8);
    _drawBolts(_jags(200, 9, 5.5, 6), const [], 1, [
      (deep, 0.9, 1.25, 0),
      (light, 1, 0.45, 0),
    ]);
    _drawBolts(_jags(0, 14, 7, 5), _forks(11, 2.1, 5.5), 2.1, [
      (deep, 0.4, 3.4, 2.6),
      (_shade, 1, 2.2, 1.7),
      (body, 1, 1.4, 1.0),
      (light, 1, 0.6, 0.35),
    ]);
    for (var i = 0; i < 12; i++) {
      final (born, age) = _life(i, 1.7, 8);
      final (at, out) = _rim(_chance(i, born + 8));
      _mesh.addStar(
        at + out * _s * (4 + 13 * age),
        _s * 4 * (1 - age),
        alpha: 1 - age,
        color: body,
      );
    }
  }

  void _aura(Color deep, Color body, Color light) {
    _halo(deep, 0.7, _s * 20);
    // Waves that leave the card.
    for (var i = 0; i < 2; i++) {
      final age = (_t * 0.75 + i / 2) % 1;
      final far = _s * (2 + 20 * age);
      _ring(
        i == 0 ? body : deep,
        (_) => far,
        (_) => far + _s * 3.2 * (1 - age),
        alpha: 0.85 * (1 - age),
      );
    }
    _ring(body, (_) => -_s * 1.6, (_) => _s * 1.6);
    _drawBolts(_jags(0, 12, 7, 6), _forks(14, 1.8, 6.5), 1.8, [
      (light, 1, 2.9, 2.0),
      (deep, 1, 2.4, 1.55),
      (body, 1, 1.45, 0.85),
    ]);
    _drawBolts(_jags(90, 17, 6, 8), const [], 1, [(_white, 0.95, 0.35, 0)]);
  }

  void _ice(Color deep, Color body, Color light) {
    _halo(body, 0.6, _s * 20);
    // Frost on the card itself.
    _ring(light, (_) => -_s * 3, (_) => 0, alpha: 0.35);
    _ring(_shade, (_) => -_s * 1.6, (_) => _s * 2.4);
    _ring(deep, (_) => -_s * 1.1, (_) => _s * 1.7);
    final count = _fit(6.5);
    for (var i = 0; i < count; i++) {
      // The large ones are in front.
      final index = i * 2 < count ? i * 2 + 1 : (i * 2 - count) ~/ 2 * 2;
      final way = (index + 0.5 * _chance(index)) / count;
      final (at, out) = _rim(way);
      final isLarge = index.isEven;
      final lean = 0.95 * (_chance(index, 1) - 0.5) * (isLarge ? 1 : 1.5);
      // Each one grows, stays, and breaks off, one after the other.
      final (_, age) = _life(index, 0.16, 5);
      final grown = age < 0.12
          ? Curves.easeOutBack.transform(age / 0.12)
          : 1 - _ease((age - 0.94) / 0.06);
      final corner = out.dx.abs().clamp(0, 1) * out.dy.abs() * 1.3;
      final long =
          _s *
          (isLarge ? 8 : 5) *
          (0.7 + 0.8 * _chance(index, 2) + corner) *
          grown;
      final wide = _s * (isLarge ? 2.1 : 1.5) * math.min(1, grown * 1.5);
      if (long < _s) continue;
      final d = Offset.fromDirection(out.direction + lean);
      final n = Offset(-d.dy, d.dx);
      final middle = at + d * long * 0.45;
      _shape(
        middle,
        [
          d * -long * 0.45 - n * wide * 0.6,
          d * long * 0.15 - n * wide,
          d * long * 0.55,
          d * long * 0.15 + n * wide,
          d * -long * 0.45 + n * wide * 0.6,
        ],
        body,
        line: _shade,
        wide: _s * 0.75,
      );
      final dark = middle + n * wide * 0.4;
      _shape(dark, [
        d * -long * 0.45 + n * wide * 0.2 - n * wide * 0.4,
        d * long * 0.55 - n * wide * 0.4,
        d * long * 0.15 + n * wide * 0.6,
        d * -long * 0.45 + n * wide * 0.2,
      ], deep);
      final bright = middle - n * wide * 0.45;
      _shape(bright, [
        d * -long * 0.3,
        d * long * 0.12 - n * wide * 0.25,
        d * long * 0.38 + n * wide * 0.3,
        d * long * 0.05 + n * wide * 0.2,
      ], light);
    }
    // Light that runs around on it, and cold dust.
    for (var i = 0; i < 3; i++) {
      final (at, out) = _rim(_t * 0.17 + i / 3);
      _mesh.addStar(at + out * _s * 5, _s * 9, alpha: 1, color: body);
    }
    for (var i = 0; i < 16; i++) {
      final (born, age) = _life(i, 0.5, 3);
      final (at, out) = _rim(_chance(i, born + 11));
      _mesh.addStar(
        at + out * _s * (5 + 9 * _chance(i, 7)) + Offset(0, _s * 8 * age),
        _s * 3.4 * math.sin(age * math.pi),
        alpha: math.sin(age * math.pi),
        color: light,
      );
    }
  }

  void _puffs(List<(Offset, double)> puffs, PowerTones tones, double line) {
    final (deep, body, light) = tones;
    for (final (color, grow, shift, share) in [
      (_shade, line, 0.0, 1.0),
      (deep, 0.0, 0.0, 1.0),
      (body, 0.0, 0.14, 0.84),
      (light, 0.0, 0.32, 0.5),
    ]) {
      for (final (at, radius) in puffs) {
        if (radius < 0.4) continue;
        _dot(
          at - Offset(radius * shift * 0.6, radius * shift),
          radius * share + grow,
          color,
        );
      }
    }
  }

  void _smoke(Color deep, Color body, Color light) {
    for (var i = 0; i < 18; i++) {
      final (born, age) = _life(i, 0.36);
      final (at, out) = _rim(_chance(i, born + 4));
      _dot(
        at +
            out * _s * (4 + 5 * age) +
            Offset(math.sin(age * 5 + i) * _s * 2, -_s * 18 * age),
        _s * (2 + 3.6 * age),
        body,
        alpha: 0.6 * (1 - age) * math.min(1, age * 5),
      );
    }
    final count = _fit(8.5);
    _puffs(
      [
        for (var i = 0; i < count; i++)
          if (_rim((i + 0.5 * _chance(i)) / count + _t * 0.018) case (
            final at,
            final out,
          ))
            (
              at +
                  out *
                      _s *
                      (2.4 +
                          2.4 * _chance(i, 2) +
                          0.8 * math.sin(_t * 1.6 + i)),
              _s *
                  (3.6 + 3.6 * _chance(i, 1)) *
                  (1 + 0.14 * math.sin(_t * 2.2 + i * 1.7)),
            ),
      ],
      (deep, body, light),
      _s,
    );
    // Curls, as in a manga.
    final curls = _fit(48);
    for (var c = 0; c < curls; c++) {
      final (at, out) = _rim((c + 0.5) / curls + _t * 0.018);
      final middle = at + out * _s * 4;
      _band([
        for (var i = 0; i <= 18; i++)
          (
            middle +
                Offset.fromDirection(
                  _t * 0.9 + c + i * 0.42,
                  _s * (0.5 + i * 0.17),
                ),
            _s * 0.42,
          ),
      ], deep);
    }
  }

  void _sand(Color deep, Color body, Color light) {
    double high(double way, double phase) =>
        _s *
        (3.6 +
            1.3 * math.sin(_tau * 9 * way - _t * 4 + phase) +
            0.8 * math.sin(_tau * 21 * way - _t * 7 + phase));
    _halo(body, 0.4, _s * 18);
    for (final (color, phase, share, more, low) in [
      (_shade, 0.0, 1.0, 0.8, -2.2),
      (deep, 0.0, 1.0, 0.0, -1.6),
      (body, 0.9, 0.78, 0.0, -1.0),
      (light, 1.8, 0.4, 0.0, 0.2),
    ]) {
      _ring(
        color,
        (_) => _s * low,
        (way) => high(way, phase) * share + _s * more,
      );
    }
    // Whirls that travel around with the wind.
    for (var k = 0; k < 4; k++) {
      final (at, out) = _rim(k / 4 + _t * 0.05);
      final middle = at + out * _s * 5;
      for (var i = 3; i >= 0; i--) {
        final radius = _s * (1.6 + i * 1.75);
        final start = _t * (6 - i * 0.7) + i * 1.9 + k;
        final arc = [
          for (var j = 0; j <= 16; j++)
            (
              middle + Offset.fromDirection(start + j * 0.28, radius),
              math.sin(math.pi * j / 16),
            ),
        ];
        _band([for (final (p, w) in arc) (p, _s * (1.3 * w + 0.3))], _shade);
        _band([
          for (final (p, w) in arc) (p, _s * 0.8 * w),
        ], i.isEven ? light : body);
      }
    }
    // Grains that blow around the card.
    for (var i = 0; i < 190; i++) {
      final way = _chance(i) + _t * (0.06 + 0.07 * _chance(i, 1));
      final (at, out) = _rim(way);
      final far =
          4 +
          9 *
              _chance(i, 2) *
              (0.55 + 0.45 * math.sin(_tau * 5 * way + _t * 2 + i));
      final size = _s * (0.45 + 0.5 * _chance(i, 3));
      final place = at + out * _s * far;
      final color = switch (i % 3) {
        0 => light,
        1 => body,
        _ => deep,
      };
      for (final (tone, r) in [(_shade, size + _s * 0.4), (color, size)]) {
        _mesh.addFan(
          place,
          5,
          1,
          tone,
          (_) => (out: r, alpha: 0.75, color: tone),
          turn: i.toDouble(),
        );
      }
    }
  }

  void _water(Color deep, Color body, Color light) {
    final waves = _fit(30);
    double wave(double way, double phase) =>
        math.sin(_tau * waves * way - _t * 4.2 + phase);
    double high(double way, double phase) =>
        _s *
        (4.8 +
            3.2 * wave(way, phase) +
            1.1 * math.sin(_tau * (waves * 2 + 1) * way + _t * 3 + phase));
    _halo(body, 0.45, _s * 20);
    for (final (color, phase, share, more, low) in [
      (_shade, 0.0, 1.0, 1.0, -2.6),
      (deep, 0.0, 1.0, 0.0, -1.9),
      (body, 0.7, 0.72, 0.0, -1.2),
    ]) {
      _ring(
        color,
        (_) => _s * low,
        (way) => high(way, phase) * share + _s * more,
      );
    }
    // Lines of light that flow along.
    for (var k = 0; k < waves; k++) {
      final from = (k + 0.2) / waves + _t * 0.09;
      _band([
        for (var i = 0; i <= 12; i++)
          if (from + i / 12 * 0.6 / waves case final way)
            if (_rim(way) case (final at, final out))
              (
                at + out * high(way, 0.7) * (k.isEven ? 0.4 : 0.12),
                _s * 0.7 * math.sin(math.pi * i / 12),
              ),
      ], light);
    }
    // Foam on each wave.
    _puffs(
      [
        for (var k = 0; k < waves; k++)
          for (var i = 0; i < 5; i++)
            if ((k + 0.25 + (i - 2) * 0.09) / waves + _t * 4.2 / (_tau * waves)
                case final way)
              if (_rim(way) case (final at, final out))
                (
                  at + out * (high(way, 0) - _s * 0.3),
                  _s *
                      (2.4 - 0.65 * (i - 2).abs()) *
                      (0.85 + 0.3 * math.sin(_t * 6 + i * 2 + k)),
                ),
      ],
      (body, light, _white),
      _s * 0.8,
    );
    for (var i = 0; i < 20; i++) {
      final (born, age) = _life(i, 1.1);
      final (at, out) = _rim(_chance(i, born));
      _dot(
        at +
            out * _s * (6 + 11 * age) +
            Offset(0, _s * (22 * age * age - 11 * age)),
        _s * 1.25 * (1 - age),
        light,
        line: _shade,
        wide: _s * 0.5,
      );
    }
  }

  void _darkness(Color deep, Color body, Color light) {
    final arms = _fit(17);
    double high(double way, double phase, double pace) {
      final big =
          1 -
          math
              .sin(
                math.pi * arms * way +
                    1.3 * math.sin(_tau * 3 * way + _t * 0.9) +
                    _t * pace +
                    phase,
              )
              .abs();
      return _s *
          (3 +
              12 *
                  big *
                  big *
                  (0.65 + 0.35 * math.sin(_tau * 5 * way - _t * 1.6 + phase)) +
              1.2 * math.sin(_tau * 11 * way + _t * 2.2));
    }

    _halo(deep, 0.95, _s * 28);
    for (final (phase, pace, share) in const [
      (0.8, -0.9, 1.0),
      (0.0, 1.2, 0.8),
    ]) {
      _ring(
        deep,
        (_) => -_s * 2.4,
        (way) => high(way, phase, pace) * share + _s * 1.1,
        steps: 300,
      );
      _ring(
        body,
        (_) => -_s * 1.5,
        (way) => high(way, phase, pace) * share,
        steps: 300,
      );
    }
    // A shine of the hole's edge that runs around.
    for (var k = 0; k < 3; k++) {
      final from = _t * 0.13 + k / 3;
      _band([
        for (var i = 0; i <= 26; i++)
          if (_rim(from + i / 26 * 0.17) case (final at, final out))
            (at + out * _s * 1.2, _s * 0.75 * math.sin(math.pi * i / 26)),
      ], light);
    }
    // Everything near is drawn in.
    for (var i = 0; i < 44; i++) {
      final (born, age) = _life(i, 0.65);
      final (at, out) = _rim(_chance(i, born + 2) + 0.07 * age * age);
      final far = 3 + 21 * (1 - age * age) * (0.55 + 0.45 * _chance(i, 3));
      _dot(
        at + out * _s * far,
        _s * 1.35 * math.sin(math.pi * age),
        i.isEven ? light : body,
        line: deep,
        wide: _s * 0.5,
      );
    }
  }

  void _poison(Color deep, Color body, Color light) {
    double high(double way, double phase) {
      final (_, out) = _rim(way);
      // It runs down, so it is thicker below.
      return _s *
          (4.2 +
              1.6 * out.dy +
              1.7 * math.sin(_tau * 9 * way + 0.8 * _t + phase) +
              1.0 * math.sin(_tau * 17 * way - 1.4 * _t + phase));
    }

    _halo(body, 0.5, _s * 20);
    // Threads that hang from the lower edge, with a drop at their ends.
    const threads = 9;
    final drops = [
      for (var i = 0; i < threads; i++)
        if (_life(i, 0.34) case (final _, final age))
          (
            _below(1 - (i + 0.2 + 0.6 * _chance(i, 3)) / threads).$1 +
                Offset(0, _s * 3),
            _s *
                (3 + 9 * _chance(i, 5)) *
                (0.45 + 0.55 * math.sin(math.pi * math.min(1, age * 1.2))),
            _s * (1.5 + 0.9 * _chance(i, 6)),
          ),
    ];
    for (final (color, more) in [(_shade, 1.0), (deep, 0.0), (body, -0.6)]) {
      for (final (foot, long, size) in drops) {
        final tip = foot + Offset(0, long);
        _band([
          (foot, size * 1.7 + _s * more),
          (foot + Offset(0, long * 0.35), size * 0.75 + _s * more),
          (tip, size * 0.7 + _s * more),
        ], color);
        _dot(tip, size + _s * more, color);
      }
      _ring(
        color,
        (_) => _s * (-1.6 - more * 0.7),
        (way) => high(way, 0) + _s * more * (more < 0 ? 2 : 1),
      );
    }
    for (final (foot, long, size) in drops) {
      _dot(foot + Offset(-size * 0.3, long - size * 0.3), size * 0.32, light);
    }
    for (var i = 0; i < 34; i++) {
      final (born, age) = _life(i, 0.55);
      final (at, out) = _rim(_chance(i, born));
      final radius =
          _s *
          (0.8 + 2.1 * _chance(i, born + 5)) *
          math.sin(math.pi * math.min(1, age * 1.1));
      final bubble =
          at +
          out * _s * (2 + 6 * _chance(i, born + 3)) +
          Offset(math.sin(_t * 3 + i) * _s, -_s * 9 * age);
      if (radius < 0.4) continue;
      _dot(
        bubble,
        radius,
        i.isEven ? light : body,
        line: deep,
        wide: _s * 0.55,
      );
      _dot(bubble - Offset(radius * 0.3, radius * 0.35), radius * 0.3, _white);
    }
  }

  void _rubber(Color deep, Color body, Color light) {
    const period = 1.5;
    const arms = 6;
    // Each blow makes the whole band swing.
    double swing(double way) {
      var off = 0.0;
      for (var i = 0; i < 2; i++) {
        final since = (_t + i * period / 2) % period;
        off +=
            math.exp(-3 * since) *
            math.sin(since * 24) *
            math.sin(_tau * (3 + i * 2) * way + i);
      }
      return _s * 2.6 * off;
    }

    _ring(
      _shade,
      (way) => swing(way) - _s * 2.6,
      (way) => swing(way) + _s * 3.9,
    );
    _ring(body, (way) => swing(way) - _s * 1.7, (way) => swing(way) + _s * 3);
    _ring(
      light,
      (way) => swing(way) + _s * 1.2,
      (way) => swing(way) + _s * 2.2,
    );
    for (var i = 0; i < arms; i++) {
      final lives = _t / period + i / arms;
      final (born, age) = (lives.floor(), lives - lives.floor());
      // Only up and down: beside it is the next card.
      final way = (i.isEven ? 0.0 : 0.5) + 0.025 + 0.15 * _chance(i, born);
      final (at, out) = _rim(way);
      final lean = 0.7 * (_chance(i, born + 5) - 0.5);
      final turn = out.direction + lean;
      final d = Offset.fromDirection(turn);
      final n = Offset(-d.dy, d.dx);
      final long =
          _s *
          15 *
          (age < 0.3
              ? Curves.easeOutBack.transform(age / 0.3)
              : 1 - _ease((age - 0.42) / 0.34));
      if (long < _s) continue;
      final foot = at + out * _s;
      final fist = foot + d * long;
      final size = _s * 5.8 * math.min(1, long / (_s * 7));
      Offset on(double part) =>
          foot +
          d * long * part +
          n *
              _s *
              1.2 *
              math.sin(age * 30) *
              math.sin(math.pi * part) *
              math.exp(-4 * age);
      for (final (color, half) in [(_shade, 3.1), (body, 2.2)]) {
        _band([
          for (var k = 0; k <= 6; k++)
            (on(k / 6), _s * half * (1 - 0.25 * math.sin(math.pi * k / 6))),
        ], color);
      }
      for (final (color, more) in [(_shade, 0.9), (deep, 0.0)]) {
        _band([
          (foot - d * _s * more, _s * (3.1 + more)),
          (foot + d * _s * (3 + more), _s * (3.1 + more)),
        ], color);
      }
      List<Offset> box(double l, double t, double r, double b) {
        final (w, h) = ((r - l) / 2, (b - t) / 2);
        return [
          for (final (x, y) in const [
            (-1.0, -0.6),
            (-0.6, -1.0),
            (0.6, -1.0),
            (1.0, -0.6),
            (1.0, 0.6),
            (0.6, 1.0),
            (-0.6, 1.0),
            (-1.0, 0.6),
          ])
            d * x * w * size + n * y * h * size,
        ];
      }

      Offset middle(double l, double t, double r, double b) =>
          fist + d * (l + r) / 2 * size + n * (t + b) / 2 * size;
      const boxes = [
        (-0.9, -0.95, 0.4, 0.95),
        (0.0, -1.02, 0.98, -0.51),
        (0.0, -0.51, 0.98, 0.0),
        (0.0, 0.0, 0.98, 0.51),
        (0.0, 0.51, 0.98, 1.02),
      ];
      for (final (l, t, r, b) in boxes) {
        _mesh.addShape(middle(l, t, r, b), box(l, t, r, b), _shade, grow: _s);
      }
      for (final (l, t, r, b) in boxes) {
        _shape(
          middle(l, t, r, b),
          box(l + 0.05, t + 0.05, r - 0.05, b - 0.05),
          body,
        );
      }
      _shape(
        middle(-0.6, 0, 0.5, 0.55),
        box(-0.6, 0, 0.5, 0.5),
        light,
        line: _shade,
        wide: _s * 0.4,
      );
      // The blow.
      if (age > 0.12 && age < 0.45) {
        final hit = (age - 0.12) / 0.33;
        for (var k = -2; k <= 2; k++) {
          final way = Offset.fromDirection(turn + k * 0.42);
          _band([
            (fist + way * size * (1.4 + 0.6 * hit), 0),
            (fist + way * size * (1.8 + 0.8 * hit), _s * 0.6 * (1 - hit)),
            (fist + way * size * (2.3 + 0.9 * hit), 0),
          ], _white);
        }
      }
    }
  }

  void _strings(Color deep, Color body, Color light) {
    _halo(deep, 0.45, _s * 18);
    // Threads that wind around each other.
    List<(Offset, double)> thread(int k, double half) {
      final turns = _fit(60);
      return [
        for (var i = 0; i <= 200; i++)
          if (_rim(i / 200) case (final at, final out))
            (
              at +
                  out *
                      _s *
                      (1.8 +
                          3.3 *
                              math.sin(
                                _tau * turns * i / 200 +
                                    k * _tau / 3 +
                                    _t * 1.3,
                              )),
              half,
            ),
      ];
    }

    // And some that are pulled straight past the corners.
    final box = edge;
    final straight = <(Offset, Offset)>[
      for (final (i, (a, b)) in [
        (box.topLeft, box.topRight),
        (box.topRight, box.bottomRight),
        (box.bottomRight, box.bottomLeft),
        (box.bottomLeft, box.topLeft),
      ].indexed)
        for (final side in const [1.0, -1.0])
          if (_unitOf(b - a) case final d)
            if (Offset(d.dy, -d.dx) case final n)
              (
                a - d * _s * 17 + n * _s * (2.2 + side * 5.5),
                b +
                    d * _s * 17 +
                    n * _s * (2.2 - side * 5.5) +
                    d * _s * 2 * math.sin(_t * 2 + i),
              ),
    ];
    List<(Offset, double)> pulled(int i, double half) {
      final (a, b) = straight[i];
      final d = _unitOf(b - a);
      final since = (_t + i * 0.37) % 1.9;
      final hum = _s * 2.2 * math.exp(-2.4 * since) * math.sin(since * 60);
      return [
        for (var k = 0; k <= 24; k++)
          (
            Offset.lerp(a, b, k / 24)! +
                Offset(-d.dy, d.dx) * hum * math.sin(_tau * k / 24),
            half,
          ),
      ];
    }

    for (final (color, alpha, half) in [
      (_shade, 1.0, 0.95),
      (body, 1.0, 0.42),
    ]) {
      for (var i = 0; i < straight.length; i++) {
        _band(pulled(i, _s * half), color, alpha: alpha);
      }
      for (var k = 0; k < 3; k++) {
        _band(thread(k, _s * half * 1.15), k == 1 && half < 0.5 ? deep : color);
      }
    }
    for (final (a, b) in straight) {
      final turn = (b - a).direction;
      _shape(
        b,
        _turned(
          const [(2.4, 0), (-0.9, 0.8), (-0.4, 0), (-0.9, -0.8)],
          turn,
          _s * 1.8,
        ),
        deep,
        line: _shade,
        wide: _s * 0.7,
      );
    }
    for (var i = 0; i < straight.length; i++) {
      final gleam = (_t * 0.55 + i * 0.19) % 1.5;
      if (gleam > 1) continue;
      final (a, b) = straight[i];
      _mesh.addStar(
        Offset.lerp(a, b, gleam)!,
        _s * 6.5 * math.sin(math.pi * gleam),
        alpha: 1,
        color: light,
      );
    }
  }

  void _slash(Color deep, Color body, Color light) {
    _halo(deep, 0.6, _s * 20);
    _ring(_shade, (_) => -_s * 1.6, (_) => _s * 2);
    _ring(body, (_) => -_s * 0.9, (_) => _s * 1.2);
    // Cuts through the edge, each for a moment.
    for (var i = 0; i < 7; i++) {
      final (born, age) = _life(i, 0.85);
      if (age > 0.7) continue;
      final (at, out) = _rim(_chance(i, born + 3));
      final turn =
          out.direction +
          (born.isEven ? 1 : -1) * (0.6 + 0.6 * _chance(i, born));
      final long = _s * 25 * _ease(age / 0.14);
      final thick = _s * 2.5 * (1 - _ease((age - 0.14) / 0.56));
      final d = Offset.fromDirection(turn);
      final from = at - d * long * 0.25;
      List<(Offset, double)> cut(double share, double more) => [
        for (var k = 0; k <= 10; k++)
          (
            from + d * long * (k / 10),
            thick * share * math.sin(math.pi * k / 10) + more,
          ),
      ];
      _band(cut(1, _s * 1.8), deep, alpha: 0.4 * (1 - age));
      _band(cut(1, thick * 0.35), _shade);
      _band(cut(1, 0), body);
      _band(cut(0.45, 0), light);
    }
    // Flying blades with the trace that they leave.
    for (var i = 0; i < 4; i++) {
      final way = i / 4 + _t * 0.21;
      for (final (off, half) in const [(2.0, 0.5), (6.0, 0.7), (10.0, 0.5)]) {
        _band(
          [
            for (var k = 0; k <= 16; k++)
              if (_rim(way - 0.13 * (1 - k / 16)) case (final at, final out))
                (at + out * _s * off, _s * half * k / 16),
          ],
          light,
          alpha: 0.8,
        );
      }
      final (at, out) = _rim(way);
      final ahead = out.direction + math.pi / 2;
      final size = _s * 7.5;
      final middle =
          at + out * _s * 5.5 - Offset.fromDirection(ahead, size * 0.6);
      List<(Offset, double)> blade(double share, double more) => [
        for (var k = 0; k <= 14; k++)
          (
            middle +
                Offset.fromDirection(ahead + (k / 7 - 1) * 1.25, size) +
                Offset.fromDirection(ahead, size * 0.12 * (1 - share)),
            size * 0.24 * share * math.sin(math.pi * k / 14) + more,
          ),
      ];
      _band(blade(1, _s * 1.9), deep, alpha: 0.45);
      _band(blade(1, _s * 0.9), _shade);
      _band(blade(1, 0), body);
      _band(blade(0.45, 0), light);
    }
  }

  void _quake(Canvas canvas, Color deep, Color body, Color light) {
    const pace = 0.85;
    final beats = _t * pace;
    final (born, beat) = (beats.floor(), beats - beats.floor());
    final shake =
        Offset(math.sin(_t * 71), math.cos(_t * 57)) *
        _s *
        1.5 *
        math.exp(-6 * beat);
    _halo(deep, 0.6 + 0.3 * math.exp(-4 * beat), _s * 22);
    // The air around it, which breaks like glass.
    _ring(deep, (_) => 0, (_) => _s * 9, alpha: 0.35);
    for (final late in const [0.0, 0.16]) {
      final age = beat - late;
      if (age < 0) continue;
      final far = _s * (3 + 24 * (1 - math.pow(1 - age, 2)));
      _ring(
        body,
        (_) => far,
        (_) => far + _s * 3.6 * (1 - age),
        alpha: 0.9 * (1 - age),
      );
    }
    final grown = Curves.easeOut.transform(math.min(1, beat / 0.22));
    final gone = 1 - _ease((beat - 0.72) / 0.28);
    final lines = <(Offset, double, double, double, int)>[];
    final count = _fit(24);
    for (var i = 0; i < count; i++) {
      final (at, out) = _rim((i + 0.7 * _chance(i, born)) / count);
      lines.add((
        at + shake,
        out.direction + 0.9 * (_chance(i, born + 1) - 0.5),
        _s * (9 + 9 * _chance(i, born + 2)) * grown,
        _s * 1.7,
        i + born * 31,
      ));
    }
    List<(Offset, double)> crack(
      Offset from,
      double angle,
      double long,
      double thick,
      int seed,
    ) {
      const joints = 5;
      final stops = [(from, thick)];
      for (var k = 0; k < joints; k++) {
        final turn = angle + (_chance(seed, k + 3) - 0.5) * 1.7;
        stops.add((
          stops.last.$1 + Offset.fromDirection(turn, long / joints),
          thick * (1 - (k + 1) / joints),
        ));
      }
      return stops;
    }

    final cracks = <List<(Offset, double)>>[];
    for (final (from, angle, long, thick, seed) in lines) {
      final main = crack(from, angle, long, thick, seed);
      cracks
        ..add(main)
        ..add(
          crack(main[2].$1, angle + 0.9, long * 0.5, thick * 0.55, seed + 50),
        )
        ..add(
          crack(main[3].$1, angle - 0.8, long * 0.4, thick * 0.4, seed + 90),
        );
    }
    for (final (color, more) in [(_shade, 0.75), (body, 0.0)]) {
      for (final stops in cracks) {
        _band(
          [for (final (at, half) in stops) (at, half + _s * more)],
          color,
          alpha: gone,
        );
      }
    }
    canvas
      ..save()
      ..translate(shake.dx, shake.dy);
    _mesh.drawOn(canvas);
    _mesh = Mesh(_white);
    _ring(_shade, (_) => -_s * 1.8, (_) => _s * 2.4);
    _ring(body, (_) => -_s * 1.1, (_) => _s * 1.6);
    _mesh.drawOn(canvas);
    canvas.restore();
    _mesh = Mesh(_white);
  }

  void _metal(Color deep, Color body, Color light) {
    const shapes = [
      // A nail, a plate, a nut, a blade.
      [(-1.5, -0.35), (0.0, -0.3), (1.7, 0.0), (0.0, 0.3), (-1.5, 0.35)],
      [(-0.9, -0.8), (0.7, -0.95), (1.0, 0.6), (-0.6, 0.9)],
      [
        (-1.0, 0.0),
        (-0.5, -0.87),
        (0.5, -0.87),
        (1.0, 0.0),
        (0.5, 0.87),
        (-0.5, 0.87),
      ],
      [(-1.3, -0.4), (0.6, -0.55), (1.7, 0.1), (-1.3, 0.45)],
    ];
    void scrap(Offset at, double turn, double size, int kind) {
      final shape = shapes[kind % 4];
      final isDark = kind % 3 == 0;
      _shape(
        at,
        _turned(shape, turn, size),
        isDark ? deep : body,
        line: _shade,
        wide: _s * 0.8,
      );
      _shape(
        at - Offset(size * 0.12, size * 0.16),
        _turned(shape, turn, size * 0.55),
        isDark ? body : light,
      );
      if (kind % 4 == 2) _dot(at, size * 0.36, _shade);
    }

    final hum = tones == power.colors ? const Color(0xFFFF4B5C) : light;
    _halo(hum, 0.45, _s * 20);
    _ring(_shade, (_) => -_s * 1.4, (_) => _s * 3);
    // It comes from all sides and stays, in two rows.
    final count = _fit(5);
    for (var i = 0; i < count; i++) {
      final kind = (_chance(i, 4) * 12).floor();
      final (at, out) = _rim((i + 0.5 * _chance(i)) / count + _t * 0.012);
      final rattle =
          Offset(math.sin(_t * 31 + i), math.cos(_t * 27 + i * 2)) * _s * 0.35;
      final pull = math.pow(math.sin(_t * 2.4 + i * 0.9).abs(), 8) * 2;
      scrap(
        at + out * _s * ((i.isEven ? 1.6 : 5.2) + pull) + rattle,
        _chance(i, 2) * 6.3 + 0.3 * math.sin(_t * 1.5 + i),
        _s * (2.1 + 1.7 * _chance(i, 5)),
        kind,
      );
    }
    for (var i = 0; i < 16; i++) {
      final (born, age) = _life(i, 0.6);
      final (at, out) = _rim(_chance(i, born + 2));
      scrap(
        at + out * _s * (5 + 17 * (1 - age * age * age)),
        _t * 5 + i,
        _s * 2.2 * math.min(1, age * 4),
        i,
      );
    }
    _drawBolts(_jags(40, 26, 8, 7), _forks(8, 1.9, 5), 1.9, [
      (hum, 0.55, 1.2, 1.2),
      (_white, 1, 0.42, 0.42),
    ]);
  }

  void _room(Color deep, Color body, Color light) {
    final breath = 1 + 0.05 * math.sin(_t * 2);
    final far = _s * 10 * breath;
    _halo(deep, 0.5, _s * 24);
    _ring(body, (_) => 0, (_) => far, alpha: 0.38);
    _ring(body, (_) => -_s * 0.8, (_) => _s * 0.8);
    // The lines of a ball that turns.
    final middle = edge.center;
    final (w, h) = (edge.width / 2 + far, edge.height / 2 + far);
    for (var i = 0; i < 4; i++) {
      final turn = math.cos(math.pi * ((i / 4 + _t * 0.16) % 1));
      _band(
        [
          for (var k = 0; k <= 20; k++)
            if (math.pi * (k / 20 - 0.5) case final a)
              (
                middle +
                    Offset(
                      w * turn * math.pow(math.cos(a).abs(), 0.35),
                      h * math.sin(a),
                    ),
                _s * 0.4,
              ),
        ],
        light,
        alpha: 0.25,
      );
    }
    for (final (color, half) in [(_shade, 1.8), (body, 1.05), (light, 0.4)]) {
      _ring(color, (_) => far - _s * half, (_) => far + _s * half, steps: 160);
    }
    // Knives that fly along its edge.
    for (var i = 0; i < 3; i++) {
      final way = i / 3 + _t * 0.24;
      _band(
        [
          for (var k = 0; k <= 14; k++)
            if (_rim(way - 0.11 * (1 - k / 14)) case (final at, final out))
              (at + out * far, _s * 1.3 * k / 14),
        ],
        _white,
        alpha: 0.9,
      );
      final (at, out) = _rim(way);
      final turn = out.direction + math.pi / 2;
      final place = at + out * far;
      final d = Offset.fromDirection(turn);
      _shape(
        place - d * _s * 3.6,
        _turned(
          const [(1.6, -0.5), (-1.7, -0.5), (-1.9, 0), (-1.7, 0.5), (1.6, 0.5)],
          turn,
          _s * 2,
        ),
        deep,
        line: _shade,
        wide: _s * 0.8,
      );
      _shape(
        place + d * _s * 3,
        _turned(
          const [(3.1, 0.6), (1.2, -0.85), (-1.5, -0.7), (-1.5, 0.6)],
          turn,
          _s * 2,
        ),
        light,
        line: _shade,
        wide: _s * 0.8,
      );
    }
    // A clean cut through everything.
    final (cut, age) = _life(1, 0.42);
    if (age < 0.3) {
      final d = Offset.fromDirection(-0.5 + 1.0 * _chance(cut, 2));
      final long = w * 1.35 * _ease(age / 0.08);
      _band([
        for (var k = 0; k <= 12; k++)
          (
            middle + d * long * (k / 6 - 1),
            _s * 1.6 * (1 - _ease(age / 0.3)) * math.sin(math.pi * k / 12),
          ),
      ], _white);
    }
  }

  void _petals(Color deep, Color body, Color light) {
    void petal(Offset at, double turn, double size, double face, Color color) {
      _shape(
        at,
        [
          for (final (x, y) in const [
            (-1.0, 0.0),
            (-0.4, 0.5),
            (0.3, 0.66),
            (0.9, 0.42),
            (0.62, 0.0),
            (0.9, -0.42),
            (0.3, -0.66),
            (-0.4, -0.5),
          ])
            Offset.fromDirection(turn, x * size) +
                Offset.fromDirection(turn + math.pi / 2, y * size * face),
        ],
        color,
        line: _shade,
        wide: _s * 0.65,
      );
    }

    _halo(body, 0.5, _s * 18);
    // Two shoots that wind around each other.
    final turns = _fit(34);
    for (final (color, half) in [(_shade, 1.35), (deep, 0.7)]) {
      for (final side in const [0.0, math.pi]) {
        _band([
          for (var i = 0; i <= 180; i++)
            if (_rim(i / 180) case (final at, final out))
              (
                at +
                    out *
                        _s *
                        (1.6 + 1.9 * math.sin(_tau * turns * i / 180 + side)),
                _s * half,
              ),
        ], color);
      }
    }
    // Petals in the wind.
    for (var i = 0; i < 46; i++) {
      final way = _chance(i) + _t * (0.045 + 0.05 * _chance(i, 1));
      final wind = _tau * 3 * _chance(i, 2) + _t * (1.6 + _chance(i, 3));
      final (at, out) = _rim(way);
      petal(
        at + out * _s * (5.5 + 5.5 * math.sin(wind)),
        wind * 0.9 + i,
        _s * (2.2 + 1.3 * _chance(i, 4)),
        0.45 + 0.55 * math.cos(wind * 1.7).abs(),
        switch (i % 3) {
          0 => light,
          1 => body,
          _ => deep,
        },
      );
    }
    // Flowers that open and close, away from the numbers of the card.
    for (final (i, (way, size)) in const [
      (0.5, 1.35),
      (0.71, 1.5),
      (0.61, 0.85),
      (0.36, 0.95),
      (0.86, 0.9),
      (0.12, 0.8),
    ].indexed) {
      final (at, out) = _rim(way);
      final middle = at + out * _s * 3.4;
      final open = size * (1 + 0.1 * math.sin(_t * 2 + i * 1.3));
      for (final (count, reach, long, color) in [
        (6, 3.4, 3.1, body),
        (6, 1.9, 2.1, light),
      ]) {
        for (var k = 0; k < count; k++) {
          final turn = k * _tau / count + _t * 0.4 + reach + i;
          petal(
            middle + Offset.fromDirection(turn, _s * reach * open),
            turn,
            _s * long * open,
            1,
            color,
          );
        }
      }
      _dot(
        middle,
        _s * 1.3 * open,
        const Color(0xFFFFD23C),
        line: _shade,
        wide: _s * 0.5,
      );
    }
  }

  static final _heart = [
    for (var i = 0; i < 20; i++)
      if (i * _tau / 20 case final a)
        Offset(
          math.pow(math.sin(a), 3) * 1.08,
          -(13 * math.cos(a) -
                  5 * math.cos(2 * a) -
                  2 * math.cos(3 * a) -
                  math.cos(4 * a)) /
              15.5,
        ),
  ];

  void _heartAt(
    Offset at,
    double size,
    double turn,
    Color color, {
    bool isPlain = false,
  }) {
    final (c, s) = (math.cos(turn) * size, math.sin(turn) * size);
    final corners = [
      for (final p in _heart) Offset(p.dx * c - p.dy * s, p.dx * s + p.dy * c),
    ];
    if (!isPlain) {
      _mesh.addShape(at, corners, _shade, grow: _s * 1.5);
      _shape(at, corners, color, line: _white, wide: _s * 0.7);
    } else {
      _shape(at, corners, color, line: _shade, wide: _s * 0.6);
    }
    _dot(at + Offset(-size * 0.45, -size * 0.4), size * 0.17, _white);
  }

  void _hearts(Color deep, Color body, Color light) {
    final beat = math.pow(math.sin(_t * 3.2).abs(), 5).toDouble();
    _halo(body, 0.45 + 0.35 * beat, _s * 22);
    _ring(_shade, (_) => -_s * 1.5, (_) => _s * 1.9);
    _ring(light, (_) => -_s * 0.8, (_) => _s * 1.1);
    for (var i = 0; i < 16; i++) {
      final (born, age) = _life(i, 0.42);
      final (at, out) = _rim(_chance(i, born));
      _heartAt(
        at +
            out * _s * (6 + 4 * age) +
            Offset(math.sin(_t * 3 + i) * _s * 1.6, -_s * 20 * age),
        _s * 2.5 * math.sin(math.pi * age),
        0.5 * math.sin(_t * 2 + i),
        i.isEven ? light : body,
        isPlain: true,
      );
    }
    final count = _fit(13.5) ~/ 2 * 2;
    for (var i = 0; i < count; i++) {
      final (at, out) = _rim(i / count + _t * 0.022);
      // The beat runs around with them.
      final own =
          math.pow(math.sin(_t * 3.2 - i * math.pi * 2 / count).abs(), 8) * 0.3;
      _heartAt(
        at + out * _s * 2.6,
        _s * (i.isEven ? 4.4 : 3.4) * (1 + own),
        0.22 * math.sin(_t * 2.4 + i * 2),
        i.isEven ? body : deep,
      );
    }
  }

  void _music(Color deep, Color body, Color light) {
    final beat = math.exp(-5 * ((_t * 1.9) % 1));
    _halo(deep, 0.5 + 0.35 * beat, _s * (18 + 6 * beat));
    final waves = _fit(68);
    double lineAt(double way, int k) =>
        _s *
        (k * 3.1 +
            2 * math.sin(_tau * waves * way - _t * 2.4) +
            0.9 * beat * (k + 1));
    for (final (color, half) in [(_shade, 1.15), (body, 0.5)]) {
      for (var k = 0; k < 4; k++) {
        _ring(
          color,
          (way) => lineAt(way, k) - _s * half,
          (way) => lineAt(way, k) + _s * half,
          steps: 160,
        );
      }
    }
    void note(Offset at, double size, bool isPair, Color color) {
      List<Offset> rect(double l, double t, double r, double b) => [
        for (final (x, y) in [(l, t), (r, t), (r, b), (l, b)])
          Offset((x - (l + r) / 2) * size, (y - (t + b) / 2) * size),
      ];
      final parts = <(Offset, List<Offset>)>[
        for (final x in isPair ? const [-0.8, 0.75] : const [0.0])
          (
            at + Offset(x, 0.9) * size,
            [
              for (final c in _circle)
                Offset(c.dx * 0.62 * size, c.dy * 0.48 * size),
            ],
          ),
        for (final (l, t, r, b)
            in isPair
                ? const [
                    (-0.5, -1.3, -0.2, 0.9),
                    (1.05, -1.3, 1.35, 0.9),
                    (-0.5, -1.45, 1.35, -0.8),
                  ]
                : const [(0.3, -1.4, 0.6, 0.9), (0.3, -1.4, 1.3, -0.75)])
          (at + Offset((l + r) / 2, (t + b) / 2) * size, rect(l, t, r, b)),
      ];
      for (final (tone, more) in [
        (_shade, 1.5),
        (_white, 0.75),
        (color, 0.0),
      ]) {
        for (final (middle, corners) in parts) {
          _mesh.addShape(middle, corners, tone, grow: _s * more);
        }
      }
    }

    final count = _fit(24);
    for (var i = 0; i < count; i++) {
      final way = i / count + _t * 0.03;
      final (at, out) = _rim(way);
      final hop = math.sin(_t * 1.9 * math.pi + i * 1.4).abs();
      note(
        at + out * (lineAt(way, 1) + _s * 1.5) - Offset(0, _s * 2 * hop),
        _s * 2.9,
        i.isEven,
        deep,
      );
    }
    for (var i = 0; i < 9; i++) {
      final (born, age) = _life(i, 0.5);
      final (at, out) = _rim(_chance(i, born));
      note(
        at + out * _s * (9 + 6 * age) - Offset(0, _s * 9 * age),
        _s * 2.1 * math.sin(math.pi * age),
        i.isOdd,
        light,
      );
    }
  }
}
