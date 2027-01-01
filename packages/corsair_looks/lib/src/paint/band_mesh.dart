import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show VertexMode, Vertices;

import 'package:flutter/widgets.dart';

/// One place along a band: its middle, the direction to its left side, and how
/// far it reaches to the left and the right.
typedef BandStop = ({Offset at, Offset side, double left, double right});

/// Paints bands and light of triangles.
///
/// A browser draws triangles on the graphics card. It has to work out every long
/// path with bends as a picture as large as the box around it, and send that
/// there again for each frame. A blur is several pictures. With some of them on
/// top of each other, phones could not keep up with a moving arrow.
extension Meshes on Canvas {
  /// Fills each of [bands], one after the other. Their edges are smooth over
  /// [feather], which should be one pixel of the screen.
  void drawBands(
    List<List<BandStop>> bands,
    Color color, {
    required double feather,
  }) {
    final mesh = Mesh(color);
    for (final band in bands) {
      for (final (index, (:at, :side, :left, :right)) in band.indexed) {
        final size = left + right;
        // One that is thinner than a pixel is paler instead.
        final alpha = math.min(1, size / feather).toDouble();
        final inLeft = math.max<double>(0, left - feather / 2);
        final inRight = math.max<double>(0, right - feather / 2);
        final edge = size > 0 ? feather : 0;
        if (index > 0) mesh.join(4);
        mesh
          ..add(at.dx, at.dy, side, inLeft + edge, 0)
          ..add(at.dx, at.dy, side, inLeft, alpha)
          ..add(at.dx, at.dy, side, -inRight, alpha)
          ..add(at.dx, at.dy, side, -inRight - edge, 0);
      }
    }
    mesh.drawOn(this);
  }

  /// Light along [edge], as strong as [alphaAt] says for each distance out of it
  /// between [from] and [to]. A distance below zero is inside.
  void drawShine(
    RRect edge,
    Color color, {
    required double from,
    required double to,
    required double Function(double out) alphaAt,
  }) {
    const rings = 10;
    const steps = 4;
    // A sharp corner that shines to the outside is round there.
    final corners = [
      (Offset(edge.right, edge.bottom), const Offset(-1, -1), edge.brRadiusX),
      (Offset(edge.left, edge.bottom), const Offset(1, -1), edge.blRadiusX),
      (Offset(edge.left, edge.top), const Offset(1, 1), edge.tlRadiusX),
      (Offset(edge.right, edge.top), const Offset(-1, 1), edge.trRadiusX),
    ];
    final mesh = Mesh(color);
    for (var ring = 0; ring <= rings; ring++) {
      final out = from + (to - from) * ring / rings;
      final alpha = alphaAt(out);
      if (ring > 0) mesh.join(corners.length * (steps + 1) + 1);
      for (var i = 0; i <= corners.length; i++) {
        final (corner, inward, radius) = corners[i % corners.length];
        // Further inside than the bend, the corner is sharp.
        final bend = math.max<double>(0, radius + out);
        final middle = corner + inward * (bend - out);
        for (var step = 0; step <= steps; step++) {
          final angle = (i + step / steps) * math.pi / 2;
          final side = Offset(math.cos(angle), math.sin(angle));
          mesh.add(middle.dx, middle.dy, side, bend, alpha);
          if (i == corners.length) break; // Back at the start.
        }
      }
    }
    mesh.drawOn(this);
  }

  /// The shadow of [card] that a blur of [blur] gives, without what the card
  /// covers.
  void drawShadowAround(
    RRect card,
    Color color, {
    required double blur,
    double spread = 0,
  }) {
    final sigma = Shadow.convertRadiusToSigma(blur);
    drawShine(
      card,
      color,
      from: math.min(-1, spread - sigma),
      to: spread + sigma * 2.4,
      alphaAt: (out) => bellBelow((spread - out) / sigma),
    );
  }
}

/// The part of a bell curve that is below [x], closely enough for light.
double bellBelow(double x) => 1 / (1 + math.exp(-1.7 * x));

/// One corner of what [Mesh.addFan] adds: how far out, how strong, and which
/// color.
typedef MeshRay = ({double out, double alpha, Color? color});

/// Triangles that can have another color, and be weaker, at each corner.
class Mesh {
  /// Creates one without any triangles. They have this [_color] where no other
  /// one is given.
  Mesh(this._color) {
    _use(_color);
  }

  final Color _color;

  // Many corners in a row have the same color, and to convert it takes longer
  // than all else.
  late Color _used;
  late int _rgb;
  late double _alpha;

  void _use(Color color) {
    _used = color;
    _rgb = color.toARGB32() & 0xFFFFFF;
    _alpha = color.a * 255;
  }

  final _places = <double>[];
  final _colors = <int>[];
  final _indices = <int>[];

  /// Adds a corner that is [out] from a place in the direction of [side].
  void add(
    double x,
    double y,
    Offset side,
    double out,
    double alpha, {
    Color? color,
  }) {
    final wanted = color ?? _color;
    if (!identical(wanted, _used)) _use(wanted);
    _places
      ..add(x + side.dx * out)
      ..add(y + side.dy * out);
    _colors.add(
      (_alpha * math.min(1, math.max(0, alpha))).round() * 0x1000000 + _rgb,
    );
  }

  /// Fills what is between the last row of [columns] corners and the one that
  /// comes next.
  void join(int columns) {
    final below = _colors.length;
    final here = below - columns;
    for (var i = 0; i < columns - 1; i++) {
      _indices
        ..add(here + i)
        ..add(here + i + 1)
        ..add(below + i)
        ..add(here + i + 1)
        ..add(below + i + 1)
        ..add(below + i);
    }
  }

  /// Adds what is all around [at]: from the middle, with its [strength] and
  /// color, to as many [corners] as [ray] tells about.
  void addFan(
    Offset at,
    int corners,
    double strength,
    Color? middle,
    MeshRay Function(int index) ray, {
    double turn = 0,
  }) {
    final start = _colors.length;
    add(at.dx, at.dy, Offset.zero, 0, strength, color: middle);
    for (var i = 0; i <= corners; i++) {
      final angle = turn + i * 2 * math.pi / corners;
      final (:out, :alpha, :color) = ray(i % corners);
      final side = Offset(math.sin(angle), math.cos(angle));
      add(at.dx, at.dy, side, out, alpha, color: color);
      if (i > 0) _indices.addAll([start, start + i, start + i + 1]);
    }
  }

  /// Adds a shape whose [corners] can all be seen from [at]. They are [scale]
  /// times as far and [grow] further out, and the edge fades over a pixel.
  void addShape(
    Offset at,
    List<Offset> corners,
    Color color, {
    double scale = 1,
    double grow = 0,
    double alpha = 1,
  }) {
    if (!identical(color, _used)) _use(color);
    final start = _colors.length;
    final full =
        (_alpha * math.min(1, math.max(0, alpha))).round() * 0x1000000 + _rgb;
    _places
      ..add(at.dx)
      ..add(at.dy);
    _colors.add(full);
    final count = corners.length;
    for (var i = 0; i < count; i++) {
      final corner = corners[i];
      final far = corner.distance;
      final (x, y) = far < 0.001
          ? (0.0, 0.0)
          : (corner.dx / far, corner.dy / far);
      final inner = math.max(0, far * scale + grow - 0.4);
      final outer = far * scale + grow + 0.6;
      _places
        ..add(at.dx + x * inner)
        ..add(at.dy + y * inner)
        ..add(at.dx + x * outer)
        ..add(at.dy + y * outer);
      _colors
        ..add(full)
        ..add(_rgb);
      final here = start + 1 + 2 * i;
      final next = start + 1 + 2 * ((i + 1) % count);
      _indices
        ..add(start)
        ..add(here)
        ..add(next)
        ..add(here)
        ..add(here + 1)
        ..add(next)
        ..add(here + 1)
        ..add(next + 1)
        ..add(next);
    }
  }

  /// Adds a white star with four long rays that fade, and light around it.
  void addStar(
    Offset at,
    double radius, {
    required double alpha,
    Color? color,
  }) {
    const white = Color(0xFFFFFFFF);
    addFan(
      at,
      10,
      0.55 * alpha,
      color,
      (_) => (out: radius * 0.6, alpha: 0, color: color),
    );
    addFan(
      at,
      8,
      alpha,
      white,
      (i) => i.isEven
          ? (out: radius, alpha: 0, color: color)
          : (out: radius * 0.16, alpha: 0.8 * alpha, color: white),
    );
  }

  /// Draws all of it.
  void drawOn(Canvas canvas) {
    if (_indices.isEmpty) return;
    assert(_colors.length <= 0xFFFF, 'The indices have 16 bits.');
    final vertices = Vertices.raw(
      VertexMode.triangles,
      Float32List.fromList(_places),
      colors: Int32List.fromList(_colors),
      indices: Uint16List.fromList(_indices),
    );
    // Only the colors of the corners count.
    canvas.drawVertices(vertices, BlendMode.dst, Paint());
    vertices.dispose();
  }
}

/// How strong light is at a distance if it is made of 8 lines on top of each
/// other, the narrow ones the strongest. That looks like a blur.
double Function(double distance) glowOf({
  required double reach,
  required double alpha,
}) {
  const lines = 8;
  final strengths = [
    for (var here = 0; here <= lines; here++)
      1 -
          [
            for (var i = 1; i <= lines; i++)
              // On the edge of a line, half of it.
              1 -
                  alpha *
                      (1.6 - 1.3 * i / lines) *
                      (i > here
                          ? 1
                          : i == here
                          ? 0.5
                          : 0),
          ].reduce((a, b) => a * b),
  ];
  strengths[lines] = 0;
  return (distance) {
    final place = distance / reach * lines;
    if (place >= lines) return 0;
    final here = place.floor();
    final rest = place - here;
    return strengths[here] * (1 - rest) + strengths[here + 1] * rest;
  };
}
