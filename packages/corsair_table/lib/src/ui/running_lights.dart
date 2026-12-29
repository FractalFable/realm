import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'band_mesh.dart';
import 'custom_frame.dart' show sparkChance;

/// A place on the edge of something: the direction out of it, and how much of
/// the way around it is before it, from 0 to 1.
typedef _Spot = ({Offset at, Offset out, double way});

/// Two lights that run around the edge of something, each with a tail and sparks that fall off
/// it. Everything is made of a few triangles, so that phones keep up.
class RunningLights {
  /// Lights that shine up to about `reach` out of `edge`. With a `reach` of 0,
  /// all of it stays inside, for what is cut off at its edge.
  RunningLights({
    required RRect edge,
    required Color color,
    required double reach,
  }) : _edge = edge,
       _isInside = reach <= 0,
       _far = reach > 0 ? reach * 1.35 : -13,
       _star = reach > 0 ? reach * 1.25 : 15,
       _line = color,
       _spots = _around(edge) {
    // A dark color of the light theme would look like dirt, not like light.
    final hsl = HSLColor.fromColor(color);
    _color = hsl
        .withSaturation(math.min(1, hsl.saturation * 2))
        .withLightness(hsl.lightness.clamp(0.52, 0.62))
        .toColor();
    final bright = HSLColor.fromColor(_color);
    _deep = bright
        .withHue((bright.hue - 26 + 360) % 360)
        .withLightness(0.48)
        .toColor();
    _hot = Color.lerp(_color, _white, 0.8)!;
  }

  static const _white = Color(0xFFFFFFFF);

  /// How much of the way around each light runs in a beat. Together they pass
  /// every place.
  static const _run = 0.84;
  static const _sparks = 7;

  final RRect _edge;
  final bool _isInside;

  /// How far the light reaches. Below zero, that is into the edge.
  final double _far;
  final double _star;
  final Color _line;
  final List<_Spot> _spots;
  late final Color _color;
  late final Color _deep;
  late final Color _hot;

  /// Paints the lights at [time] of the beat, from 0 to 1. At both ends, only a
  /// thin border is there.
  void paint(Canvas canvas, double time) {
    final strength = _ease(time / 0.22) * (1 - _ease((time - 0.68) / 0.32));
    final heads = [
      for (final from in const [0.0, 0.5]) _headAt(time, from),
    ];
    final heats = [
      for (final spot in _spots)
        strength *
            heads
                .map((head) {
                  final behind = (head - spot.way) % 1.0;
                  return math.max(
                    math.exp(-behind * 5.5),
                    math.exp((behind - 1) * 60),
                  );
                })
                .reduce(math.max),
    ];
    final mesh = Mesh(_color);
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
    _border(mesh, 4, _white, (index) => heats[index]);
    for (final (light, head) in heads.indexed) {
      mesh.addStar(_spotAt(head).at, _star, alpha: strength);
      for (var spark = 0; spark < _sparks; spark++) {
        final start = 0.12 + spark * 0.1;
        final age = (time - start) / 0.32;
        if (age <= 0 || age >= 1) continue;
        final from = _spotAt(_headAt(start, light / 2));
        final along = Offset(-from.out.dy, from.out.dx);
        mesh.addStar(
          from.at +
              from.out * (_far * (0.2 + 0.7 * sparkChance(spark, 3)) * age) +
              along * (_star * 0.4 * age),
          _star * 0.34 * (0.6 + 0.6 * sparkChance(spark, 5)),
          alpha: strength * math.sin(math.pi * age),
        );
      }
    }
    if (_isInside) {
      canvas
        ..save()
        ..clipRRect(_edge);
    }
    mesh.drawOn(canvas);
    if (_isInside) canvas.restore();
  }

  /// Light from the edge on, which gets weaker and changes its color on its way.
  void _shine(
    Mesh mesh,
    ({double power, double far}) Function(int index) at, {
    required Color from,
    required Color to,
  }) {
    const rings = 6;
    for (var ring = 0; ring <= rings; ring++) {
      final part = ring / rings;
      final color = Color.lerp(from, to, _ease(part / 0.4))!;
      final fade = math.pow(1 - part, 1.8);
      if (ring > 0) mesh.join(_spots.length);
      for (final (index, spot) in _spots.indexed) {
        final (:power, :far) = at(index);
        mesh.add(
          spot.at.dx,
          spot.at.dy,
          spot.out,
          far * part,
          power * fade,
          color: color,
        );
      }
    }
  }

  /// A line just inside of the edge.
  void _border(
    Mesh mesh,
    double width,
    Color color,
    double Function(int index) alphaAt,
  ) {
    for (final (row, out) in [0.0, -1.0, 1 - width, -width].indexed) {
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

  _Spot _spotAt(double way) => _spots[(way * (_spots.length - 1)).round()];

  static double _headAt(double time, double from) =>
      (from - 0.1 + _run * time) % 1.0;

  static double _ease(double part) =>
      Curves.easeInOut.transform(part.clamp(0, 1));

  /// Places all around [edge], clockwise from the middle of the top. The last is
  /// the first again. A corner that is round gets some of them.
  static List<_Spot> _around(RRect edge) {
    final radius = math.min(edge.tlRadiusX, edge.shortestSide / 2);
    final inner = edge.outerRect.deflate(radius);
    final arc = math.pi / 2 * radius;
    final total = 2 * (inner.width + inner.height) + 4 * arc;
    // Where each side starts, on the line through the middles of the corners.
    final sides = [
      (inner.topLeft, inner.width),
      (inner.topRight, inner.height),
      (inner.bottomRight, inner.width),
      (inner.bottomLeft, inner.height),
    ];
    _Spot spotAt(double way) {
      var rest = way % 1.0 * total + inner.width / 2;
      if (rest >= total) rest -= total;
      for (final (side, (start, length)) in sides.indexed) {
        final angle = (side - 1) * math.pi / 2;
        final isOnSide = rest <= length;
        if (isOnSide || rest <= length + arc) {
          final turned = isOnSide ? angle : angle + (rest - length) / radius;
          final out = Offset(math.cos(turned), math.sin(turned));
          final along = Offset(-math.sin(angle), math.cos(angle));
          final middle = start + along * math.min(rest, length);
          return (at: middle + out * radius, out: out, way: way);
        }
        rest -= length + arc;
      }
      return (at: edge.outerRect.topLeft, out: const Offset(0, -1), way: way);
    }

    final count = (total / 6).round().clamp(48, 240);
    return [for (var i = 0; i <= count; i++) spotAt(i / count)];
  }
}
