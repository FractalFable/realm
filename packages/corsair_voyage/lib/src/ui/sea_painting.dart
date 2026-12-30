import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';

/// The colors of the painted sea. It is a picture, so it does not follow the
/// brand, but by night it is dark.
class const SeaColors._({
  required final Color shallow,
  required final Color deep,
  required final Color wave,
  required final Color route,
  required final Color openRoute,
  required final Color wake,

  /// Around the islands that the ship can go to.
  required final Color openGlow,

  /// Around the place where the ship is.
  required final Color hereGlow,

  /// Laid over islands and ships.
  required final Color light,
}) {
  /// Those for [brightness].
  factory SeaColors.of(Brightness brightness) =>
      brightness == .dark ? _night : _day;

  /// For words on one of the glows, by day and by night.
  static const ink = Color(0xFF1C1A22);

  static const _day = SeaColors._(
    shallow: Color(0xFF4DB6D3),
    deep: Color(0xFF1B6FA8),
    wave: Color(0x55FFFFFF),
    route: Color(0x99FFFFFF),
    openRoute: Color(0xFFFFF0B8),
    wake: Color(0xFFFFFFFF),
    openGlow: Color(0xFFFFC814),
    hereGlow: Color(0xFFB6FFC9),
    light: Color(0xFFFFFFFF),
  );

  static const _night = SeaColors._(
    shallow: Color(0xFF1A4D6E),
    deep: Color(0xFF0A2138),
    wave: Color(0x33BFE3FF),
    route: Color(0x77BFD8EE),
    openRoute: Color(0xFFFFDF8A),
    wake: Color(0xFFBFE3FF),
    openGlow: Color(0xFFFFC93C),
    hereGlow: Color(0xFF6DF5A0),
    light: Color(0xFFA9BBDD),
  );
}

/// A way between two islands, in a slight bow, as ships go.
Path seaRoute(Offset from, Offset to, {required bool bendsLeft}) {
  final way = to - from;
  final side = Offset(-way.dy, way.dx) * (bendsLeft ? 0.14 : -0.14);
  final middle = from + way / 2 + side;
  return Path()
    ..moveTo(from.dx, from.dy)
    ..quadraticBezierTo(middle.dx, middle.dy, to.dx, to.dy);
}

/// How a route looks.
enum RouteKind {
  /// Not for now, or never.
  far,

  /// The player can take it next.
  open,

  /// The player came this way.
  sailed,
}

/// Paints water, waves, a compass rose, and the [routes].
class SeaPainter extends CustomPainter {
  /// Creates a [SeaPainter].
  const SeaPainter({
    required this.colors,
    required this.seed,
    required this.routes,
    required this.clearance,
    required this.rose,
    required this.roseSize,
  });

  /// Of the edge of the sea.
  static const corners = BorderRadius.all(.circular(16));

  /// What it is painted with.
  final SeaColors colors;

  /// Decides where the waves are.
  final int seed;

  /// The ways between the islands.
  final List<(Path, RouteKind)> routes;

  /// How much of each end of a route is below an island.
  final double clearance;

  /// Where the compass rose is.
  final Offset rose;

  /// From the middle of the compass rose to its tips.
  final double roseSize;

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    final random = math.Random(seed);
    canvas
      ..save()
      ..clipRRect(corners.toRRect(bounds))
      ..drawRect(
        bounds,
        Paint()
          ..shader = ui.Gradient.linear(bounds.topLeft, bounds.bottomRight, [
            colors.shallow,
            colors.deep,
          ]),
      );
    // Shoals and deeps, soft and large.
    for (var i = 0; i < size.longestSide / 110; i++) {
      final center = Offset(
        random.nextDouble() * size.width,
        random.nextDouble() * size.height,
      );
      final radius = 70 + random.nextDouble() * 110;
      final color = i.isEven ? colors.shallow : colors.deep;
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..shader = ui.Gradient.radial(center, radius, [
            color.withValues(alpha: 0.5),
            color.withValues(alpha: 0),
          ]),
      );
    }
    final wave = Paint()
      ..color = colors.wave
      ..style = .stroke
      ..strokeWidth = 1.6
      ..strokeCap = .round;
    for (var i = 0; i < size.width * size.height / 5200; i++) {
      final x = random.nextDouble() * size.width;
      final y = random.nextDouble() * size.height;
      final w = 7 + random.nextDouble() * 7;
      canvas.drawPath(
        Path()
          ..moveTo(x - w, y)
          ..quadraticBezierTo(x - w / 2, y - w * 0.55, x, y)
          ..quadraticBezierTo(x + w / 2, y - w * 0.55, x + w, y),
        wave,
      );
    }
    _paintRose(canvas);
    for (final route in routes) {
      _paintRoute(canvas, route);
    }
    canvas.restore();
  }

  void _paintRose(Canvas canvas) {
    final radius = roseSize;
    final line = Paint()
      ..color = colors.route
      ..style = .stroke
      ..strokeWidth = 1.2;
    final fill = Paint()..color = colors.route;
    canvas
      ..save()
      ..translate(rose.dx, rose.dy)
      ..drawCircle(.zero, radius * 0.72, line)
      ..drawCircle(.zero, radius * 0.62, line);
    for (var i = 0; i < 8; i++) {
      final length = i.isEven ? radius : radius * 0.6;
      final tip = Path()
        ..moveTo(0, -length)
        ..lineTo(radius * 0.13, -radius * 0.13)
        ..lineTo(0, 0)
        ..close();
      canvas
        ..drawPath(tip, fill)
        ..drawPath(
          Path()
            ..moveTo(0, -length)
            ..lineTo(-radius * 0.13, -radius * 0.13)
            ..lineTo(0, 0),
          line,
        )
        ..rotate(math.pi / 4);
    }
    canvas.restore();
  }

  void _paintRoute(Canvas canvas, (Path, RouteKind) route) {
    final (path, kind) = route;
    final (color, width, dash, gap) = switch (kind) {
      .far => (colors.route, 2.0, 5.0, 8.0),
      .open => (colors.openRoute, 5.0, 12.0, 9.0),
      .sailed => (colors.wake, 3.0, 1000.0, 0.0),
    };
    final paint = Paint()
      ..color = color
      ..style = .stroke
      ..strokeWidth = width
      ..strokeCap = .round;
    for (final metric in path.computeMetrics()) {
      final end = metric.length - clearance;
      if (kind == .open && end > clearance) {
        canvas.drawPath(
          metric.extractPath(clearance, end),
          Paint()
            ..color = colors.openGlow.withValues(alpha: 0.55)
            ..style = .stroke
            ..strokeWidth = 12
            ..strokeCap = .round
            ..maskFilter = const .blur(.normal, 7),
        );
      }
      for (var at = clearance; at < end; at += dash + gap) {
        canvas.drawPath(
          metric.extractPath(at, math.min(at + dash, end)),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(SeaPainter old) =>
      old.colors != colors ||
      old.seed != seed ||
      old.routes != routes ||
      old.rose != rose ||
      old.roseSize != roseSize;
}

/// Paints a light on the water below an island that matters now, and the rings
/// that go out from it while [rings] runs.
class GlowPainter extends CustomPainter {
  /// Creates a [GlowPainter].
  GlowPainter({required this.color, required this.isHere, required this.rings})
    : super(repaint: rings);

  /// The color of the light.
  final Color color;

  /// Whether the ship is here, which has a line around it as well.
  final bool isHere;

  /// From 0 to 1.
  final Animation<double> rings;

  /// How many rings there are, one after the other.
  static const _count = 4;

  @override
  void paint(Canvas canvas, Size size) {
    final radius = size.shortestSide / 2;
    canvas
      ..translate(size.width / 2, size.height / 2)
      // Seen from the side, like the islands.
      ..scale(1, 0.72)
      ..drawCircle(
        .zero,
        radius,
        Paint()
          ..shader = ui.Gradient.radial(
            .zero,
            radius,
            [
              color.withValues(alpha: 0.85),
              color.withValues(alpha: 0.6),
              color.withValues(alpha: 0),
            ],
            const [0, 0.55, 1],
          ),
      );
    if (isHere) {
      canvas.drawCircle(
        .zero,
        radius * 0.74,
        Paint()
          ..color = color
          ..style = .stroke
          ..strokeWidth = 3.5,
      );
    }
    final part = rings.value * _count % 1;
    if (part > 0) {
      canvas.drawCircle(
        .zero,
        radius * (0.6 + 0.5 * part),
        Paint()
          ..color = color.withValues(alpha: 1 - part)
          ..style = .stroke
          ..strokeWidth = 3,
      );
    }
  }

  @override
  bool shouldRepaint(GlowPainter old) =>
      old.color != color || old.isHere != isHere || old.rings != rings;
}

/// Decides the shape of an island, so that it looks the same on the map of [run]
/// and from close by.
int islandSeed(VoyageRun run, int row, int column) =>
    run.seed + run.sea * 100 + row * 10 + column;

/// Paints an island with what waits there: a village, a fort, a market. Two
/// with another [seed] never look the same.
class IslandPainter extends CustomPainter {
  /// Creates an [IslandPainter].
  const IslandPainter({
    required this.place,
    required this.seed,
    required this.light,
    this.glow,
    this.isFaded = false,
    this.isClose = false,
    this.picture,
  });

  /// What is there.
  final VoyagePlace place;

  /// Decides the shape.
  final int seed;

  /// The light of day or night.
  final Color light;

  /// The light around it, if it matters now.
  final Color? glow;

  /// Whether the player has passed it.
  final bool isFaded;

  /// Whether it is seen from the water, not from above: its land is flatter.
  final bool isClose;

  /// How it looks, if somebody has drawn it. Otherwise it looks like [place].
  final PlacePicture? picture;

  static const _foam = Color(0x88FFFFFF);
  static const _lagoon = Color(0xFF7FDBDA);
  static const _sand = Color(0xFFF1DDA4);
  static const _wetSand = Color(0xFFD9BC7C);
  static const _grass = Color(0xFF6FAE4E);
  static const _darkGrass = Color(0xFF4A8A3F);
  static const _rock = Color(0xFF8C8791);
  static const _darkRock = Color(0xFF5D5866);
  static const _wood = Color(0xFF8A5A33);
  static const _wall = Color(0xFFF4E8D0);
  static const _roof = Color(0xFFC8503C);
  static const _ink = Color(0xFF2B2530);
  static const _gold = Color(0xFFF2B632);

  @override
  void paint(Canvas canvas, Size size) {
    // Everything below is in a square from -1 to 1.
    canvas
      ..saveLayer(
        // Flags, beams of light, and the glow go a little beyond the edges.
        (Offset.zero & size).inflate(size.shortestSide * 0.2),
        Paint()
          ..colorFilter = ColorFilter.mode(light, .modulate)
          ..color = Color.fromRGBO(0, 0, 0, isFaded ? 0.55 : 1),
      )
      ..translate(size.width / 2, size.height / 2)
      ..scale(size.shortestSide / 2);
    final random = math.Random(seed);
    final bumps = [
      for (var i = 0; i < 9; i++) 0.86 + random.nextDouble() * 0.2,
    ];
    Path land(double rx, double ry, [double y = 0.34]) =>
        _blob(bumps, rx, isClose ? ry * 0.5 : ry, y);
    if (glow case final glow?) {
      canvas.drawPath(
        land(1.06, 0.68),
        Paint()
          ..color = glow
          ..maskFilter = const .blur(.normal, 0.09),
      );
    }
    final ground = switch (picture) {
      null => switch (place) {
        .boss => _darkRock,
        .treasure => _sand,
        _ => _grass,
      },
      PlacePicture(:final ground?) => Color(ground),
      _ => null,
    };
    if (ground != null) {
      final shore = switch (picture) {
        null => _sand,
        PlacePicture(:final shore) => Color(shore),
      };
      _fill(canvas, land(0.98, 0.6), _lagoon.withValues(alpha: 0.75));
      _fill(canvas, land(0.9, 0.52), _foam);
      _fill(
        canvas,
        land(0.84, 0.47, 0.37),
        shore == _sand ? _wetSand : Color.lerp(shore, _ink, 0.25)!,
      );
      _fill(canvas, land(0.84, 0.46), shore);
      _fill(canvas, land(0.68, 0.33, 0.29), ground);
    }
    if (picture case final picture?) {
      paintShapes(canvas, picture.shapes);
    } else {
      _paintKind(canvas, random);
    }
    canvas.restore();
  }

  void _paintKind(Canvas canvas, math.Random random) {
    switch (place) {
      case .fight:
        _hill(canvas, -0.28, 0.2, 0.42, 0.42 + random.nextDouble() * 0.16);
        _house(canvas, 0.02, 0.3, 0.26);
        _house(canvas, 0.36, 0.4, 0.22);
        _palm(canvas, -0.5, 0.42, 0.5);
        _flag(canvas, 0.2, 0.1, 0.62);
      case .elite:
        _hill(canvas, 0.38, 0.22, 0.36, 0.4);
        _fort(canvas, -0.08, 0.36);
        _palm(canvas, 0.56, 0.46, 0.44);
      case .boss:
        _peak(canvas, -0.4, 0.3, 0.32, 0.6, _rock);
        _peak(canvas, 0.44, 0.32, 0.3, 0.5, _rock);
        _volcano(canvas);
      case .encounter:
        _peak(canvas, 0.2, 0.3, 0.4, 0.72, _darkGrass);
        _cave(canvas);
        _palm(canvas, -0.46, 0.4, 0.58);
        _palm(canvas, -0.28, 0.46, 0.4);
      case .market:
        _hill(canvas, 0, 0.14, 0.6, 0.3);
        _stall(canvas, -0.38, 0.32, _roof);
        _stall(canvas, 0.04, 0.26, const Color(0xFF3F7CC4));
        _stall(canvas, 0.42, 0.38, _gold);
      case .harbor:
        _hill(canvas, -0.3, 0.2, 0.4, 0.3);
        _lighthouse(canvas, -0.24, 0.3);
        _house(canvas, 0.14, 0.32, 0.26);
        _pier(canvas);
      case .treasure:
        _palm(canvas, -0.36, 0.3, 0.76);
        _palm(canvas, 0.48, 0.28, 0.56);
        _chest(canvas);
    }
  }

  static Path _blob(List<double> bumps, double rx, double ry, double y) {
    Offset at(int i) {
      final angle = 2 * math.pi * i / bumps.length;
      final r = bumps[i % bumps.length];
      return Offset(math.cos(angle) * rx * r, y + math.sin(angle) * ry * r);
    }

    final path = Path();
    for (var i = 0; i < bumps.length; i++) {
      final (a, b, c) = (at(i), at(i + 1), at(i + 2));
      final from = (a + b) / 2;
      final to = (b + c) / 2;
      if (i == 0) {
        path.moveTo(from.dx, from.dy);
      }
      path.quadraticBezierTo(b.dx, b.dy, to.dx, to.dy);
    }
    return path..close();
  }

  static void _fill(Canvas canvas, Path path, Color color) =>
      canvas.drawPath(path, Paint()..color = color);

  static void _polygon(Canvas canvas, List<Offset> points, Color color) =>
      _fill(canvas, Path()..addPolygon(points, true), color);

  static void _box(Canvas canvas, Rect rect, Color color) =>
      canvas.drawRect(rect, Paint()..color = color);

  static void _line(
    Canvas canvas,
    Offset from,
    Offset to,
    Color color, [
    double width = 0.05,
  ]) => canvas.drawLine(
    from,
    to,
    Paint()
      ..color = color
      ..strokeWidth = width
      ..strokeCap = .round,
  );

  /// A round hill whose foot is at ([x], [y]).
  static void _hill(Canvas canvas, double x, double y, double w, double h) {
    Path half(double from) => Path()
      ..moveTo(x + from * w, y)
      ..quadraticBezierTo(x + from * w * 0.8, y - h, x + w * 0.1, y - h)
      ..quadraticBezierTo(x + w * 0.9, y - h, x + w, y)
      ..close();
    _fill(canvas, half(-1), _grass);
    _fill(canvas, half(0.1), _darkGrass);
  }

  /// A steep mountain, with one side in the shade.
  static void _peak(
    Canvas canvas,
    double x,
    double y,
    double w,
    double h,
    Color color,
  ) {
    _polygon(canvas, [
      Offset(x - w, y),
      Offset(x - w * 0.35, y - h * 0.55),
      Offset(x, y - h),
      Offset(x + w * 0.5, y - h * 0.5),
      Offset(x + w, y),
    ], color);
    _polygon(canvas, [
      Offset(x, y - h),
      Offset(x + w * 0.5, y - h * 0.5),
      Offset(x + w, y),
      Offset(x + w * 0.1, y),
      Offset(x + w * 0.18, y - h * 0.45),
    ], const Color(0x40000000));
  }

  static void _house(Canvas canvas, double x, double y, double w) {
    _box(canvas, Rect.fromLTRB(x - w / 2, y - w * 0.6, x + w / 2, y), _wall);
    _box(
      canvas,
      Rect.fromLTRB(x - w * 0.1, y - w * 0.35, x + w * 0.12, y),
      _wood,
    );
    _polygon(canvas, [
      Offset(x - w * 0.65, y - w * 0.55),
      Offset(x, y - w * 1.15),
      Offset(x + w * 0.65, y - w * 0.55),
    ], _roof);
  }

  static void _palm(Canvas canvas, double x, double y, double h) {
    final top = Offset(x + h * 0.16, y - h);
    canvas.drawPath(
      Path()
        ..moveTo(x, y)
        ..quadraticBezierTo(x - h * 0.05, y - h * 0.6, top.dx, top.dy),
      Paint()
        ..color = _wood
        ..style = .stroke
        ..strokeCap = .round
        ..strokeWidth = h * 0.11,
    );
    for (final (dx, dy) in const [
      (-0.5, 0.12), (-0.38, -0.2), (0.0, -0.32), (0.4, -0.18), (0.5, 0.14), //
    ]) {
      final tip = top + Offset(dx * h, dy * h);
      final bend = top + Offset(dx * h * 0.6, dy * h - h * 0.2);
      _fill(
        canvas,
        Path()
          ..moveTo(top.dx, top.dy)
          ..quadraticBezierTo(bend.dx, bend.dy, tip.dx, tip.dy)
          ..quadraticBezierTo(
            bend.dx,
            bend.dy + h * 0.2,
            top.dx,
            top.dy + h * 0.05,
          ),
        dx < 0 ? _grass : _darkGrass,
      );
    }
  }

  static void _flag(Canvas canvas, double x, double y, double h) {
    _line(canvas, Offset(x, y), Offset(x, y - h), _wood, 0.045);
    _fill(
      canvas,
      Path()
        ..moveTo(x, y - h)
        ..quadraticBezierTo(x + 0.14, y - h - 0.07, x + 0.36, y - h + 0.02)
        ..lineTo(x + 0.34, y - h + 0.26)
        ..quadraticBezierTo(x + 0.14, y - h + 0.17, x, y - h + 0.24)
        ..close(),
      _ink,
    );
    // Two crossed bones.
    _line(
      canvas,
      Offset(x + 0.09, y - h + 0.05),
      Offset(x + 0.26, y - h + 0.18),
      _wall,
      0.035,
    );
    _line(
      canvas,
      Offset(x + 0.26, y - h + 0.05),
      Offset(x + 0.09, y - h + 0.18),
      _wall,
      0.035,
    );
  }

  static void _fort(Canvas canvas, double x, double y) {
    void tower(double at, double w, double h) {
      _box(canvas, Rect.fromLTRB(at - w, y - h, at + w, y), _rock);
      _box(
        canvas,
        Rect.fromLTRB(at + w * 0.2, y - h, at + w, y),
        const Color(0x33000000),
      );
      for (final tooth in [-0.7, 0.0, 0.7]) {
        _box(
          canvas,
          Rect.fromLTRB(
            at + (tooth - 0.25) * w,
            y - h - 0.09,
            at + (tooth + 0.25) * w,
            y - h,
          ),
          _rock,
        );
      }
    }

    tower(x, 0.4, 0.38);
    tower(x - 0.4, 0.14, 0.6);
    tower(x + 0.4, 0.14, 0.6);
    _fill(
      canvas,
      Path()
        ..moveTo(x - 0.12, y)
        ..lineTo(x - 0.12, y - 0.14)
        ..arcToPoint(Offset(x + 0.12, y - 0.14), radius: const .circular(0.12))
        ..lineTo(x + 0.12, y),
      _ink,
    );
    _flag(canvas, x, y - 0.38, 0.5);
  }

  static void _volcano(Canvas canvas) {
    canvas.drawCircle(
      const Offset(0.02, -0.62),
      0.3,
      Paint()
        ..color = const Color(0xAAFF7A3C)
        ..maskFilter = const .blur(.normal, 0.12),
    );
    _polygon(canvas, const [
      Offset(-0.52, 0.42),
      Offset(-0.16, -0.56),
      Offset(0.18, -0.56),
      Offset(0.54, 0.42),
    ], _darkRock);
    _polygon(canvas, const [
      Offset(0.06, -0.56),
      Offset(0.18, -0.56),
      Offset(0.54, 0.42),
      Offset(0.12, 0.42),
    ], const Color(0x44000000));
    _polygon(canvas, const [
      Offset(-0.16, -0.56),
      Offset(0.18, -0.56),
      Offset(0.12, -0.3),
      Offset(0.05, -0.42),
      Offset(-0.02, -0.12),
      Offset(-0.09, -0.4),
    ], const Color(0xFFFF7A3C));
    // The mountain looks like a skull.
    for (final x in [-0.15, 0.15]) {
      canvas.drawOval(
        Rect.fromCenter(center: Offset(x, 0.06), width: 0.19, height: 0.22),
        Paint()..color = const Color(0xFFFFB55A),
      );
    }
    _polygon(canvas, const [
      Offset(0, 0.15),
      Offset(-0.05, 0.24),
      Offset(0.05, 0.24),
    ], _ink);
    for (final x in [-0.14, -0.05, 0.04, 0.13]) {
      _line(canvas, Offset(x, 0.31), Offset(x, 0.4), _wall);
    }
  }

  static void _cave(Canvas canvas) {
    _fill(
      canvas,
      Path()
        ..moveTo(0.04, 0.36)
        ..lineTo(0.06, 0.12)
        ..quadraticBezierTo(0.2, -0.14, 0.36, 0.12)
        ..lineTo(0.4, 0.36)
        ..close(),
      _ink,
    );
    for (final x in [0.16, 0.27]) {
      canvas.drawCircle(Offset(x, 0.16), 0.032, Paint()..color = _gold);
    }
    for (final (x, y, w) in const [(-0.1, -0.3, 0.6), (0.3, -0.12, 0.5)]) {
      canvas.drawOval(
        Rect.fromCenter(center: Offset(x, y), width: w, height: 0.12),
        Paint()
          ..color = const Color(0xAAFFFFFF)
          ..maskFilter = const .blur(.normal, 0.04),
      );
    }
  }

  static void _stall(Canvas canvas, double x, double y, Color color) {
    for (final side in [-0.15, 0.15]) {
      _line(canvas, Offset(x + side, y), Offset(x + side, y - 0.32), _wood);
    }
    _box(canvas, Rect.fromLTRB(x - 0.17, y - 0.14, x + 0.17, y), _wood);
    for (var i = 0; i < 4; i++) {
      final left = x - 0.22 + i * 0.11;
      _polygon(canvas, [
        Offset(x - 0.15 + i * 0.075, y - 0.5),
        Offset(x - 0.15 + (i + 1) * 0.075, y - 0.5),
        Offset(left + 0.11, y - 0.3),
        Offset(left, y - 0.3),
      ], i.isEven ? color : _wall);
    }
  }

  static void _lighthouse(Canvas canvas, double x, double y) {
    _polygon(canvas, [
      Offset(x, y - 0.86),
      Offset(x + 1.1, y - 1.16),
      Offset(x + 1.1, y - 0.62),
    ], const Color(0x44FFE58A));
    for (var i = 0; i < 4; i++) {
      double half(int at) => 0.15 - at * 0.017;
      _polygon(canvas, [
        Offset(x - half(i), y - i * 0.19),
        Offset(x + half(i), y - i * 0.19),
        Offset(x + half(i + 1), y - (i + 1) * 0.19),
        Offset(x - half(i + 1), y - (i + 1) * 0.19),
      ], i.isEven ? _wall : _roof);
    }
    _box(canvas, Rect.fromLTRB(x - 0.08, y - 0.9, x + 0.08, y - 0.76), _gold);
    _polygon(canvas, [
      Offset(x - 0.13, y - 0.9),
      Offset(x, y - 1.04),
      Offset(x + 0.13, y - 0.9),
    ], _ink);
  }

  static void _pier(Canvas canvas) {
    for (final x in [0.5, 0.68, 0.86]) {
      _line(canvas, Offset(x, 0.5), Offset(x, 0.66), _wood);
    }
    _box(canvas, const Rect.fromLTRB(0.34, 0.44, 0.94, 0.52), _wood);
  }

  static void _chest(Canvas canvas) {
    // The cross that marks the spot.
    for (final side in [1.0, -1.0]) {
      _line(
        canvas,
        Offset(-0.36, 0.42 - side * 0.09),
        Offset(-0.1, 0.42 + side * 0.09),
        _roof,
        0.07,
      );
    }
    canvas.drawCircle(
      const Offset(0.16, 0.14),
      0.3,
      Paint()
        ..color = _gold.withValues(alpha: 0.5)
        ..maskFilter = const .blur(.normal, 0.1),
    );
    _box(canvas, const Rect.fromLTRB(-0.06, 0.12, 0.38, 0.38), _wood);
    _polygon(canvas, const [
      Offset(-0.06, 0.1),
      Offset(-0.02, -0.14),
      Offset(0.42, -0.14),
      Offset(0.38, 0.1),
    ], const Color(0xFF6B4426));
    _box(canvas, const Rect.fromLTRB(-0.04, 0.05, 0.36, 0.14), _gold);
    _box(canvas, const Rect.fromLTRB(0.12, 0.14, 0.2, 0.26), _gold);
  }

  @override
  bool shouldRepaint(IslandPainter old) =>
      old.place != place ||
      old.seed != seed ||
      old.light != light ||
      old.glow != glow ||
      old.isFaded != isFaded ||
      old.isClose != isClose ||
      old.picture != picture;
}

/// Paints the ship of the player, with its bow to the right.
class ShipPainter extends CustomPainter {
  /// Creates a [ShipPainter].
  const ShipPainter({required this.light});

  /// The light of day or night.
  final Color light;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..saveLayer(
        (Offset.zero & size).inflate(size.width),
        Paint()..colorFilter = ColorFilter.mode(light, .modulate),
      )
      ..translate(size.width / 2, size.height / 2)
      ..scale(size.shortestSide / 2);
    const wood = Color(0xFF9A5B2E);
    const sail = Color(0xFFFFF8E6);
    // Foam around the hull.
    canvas.drawOval(
      const Rect.fromLTRB(-0.98, 0.52, 0.98, 0.92),
      Paint()..color = const Color(0x99FFFFFF),
    );
    for (final (x, top) in const [(-0.3, -0.82), (0.3, -0.98)]) {
      IslandPainter._line(
        canvas,
        Offset(x, 0.3),
        Offset(x, top),
        const Color(0xFF6B4426),
        0.07,
      );
    }
    for (final (x, top, w, bottom) in const [
      (-0.36, -0.66, 0.5, 0.2),
      (0.24, -0.8, 0.6, 0.2),
    ]) {
      IslandPainter._fill(
        canvas,
        Path()
          ..moveTo(x - w * 0.3, top)
          ..lineTo(x + w * 0.45, top)
          ..quadraticBezierTo(x + w, (top + bottom) / 2, x + w * 0.5, bottom)
          ..lineTo(x - w * 0.4, bottom)
          ..quadraticBezierTo(x, (top + bottom) / 2, x - w * 0.3, top),
        sail,
      );
    }
    // Two crossed swords on the large sail.
    for (final side in [1.0, -1.0]) {
      IslandPainter._line(
        canvas,
        Offset(0.24, -0.3 - side * 0.16),
        Offset(0.52, -0.3 + side * 0.16),
        const Color(0xFF2B2530),
        0.055,
      );
    }
    IslandPainter._polygon(canvas, const [
      Offset(0.3, -1),
      Offset(-0.02, -0.92),
      Offset(0.3, -0.82),
    ], const Color(0xFFC8303C));
    IslandPainter._fill(
      canvas,
      Path()
        ..moveTo(-0.86, 0.12)
        ..lineTo(-0.5, 0.12)
        ..lineTo(-0.46, 0.3)
        ..lineTo(0.5, 0.3)
        ..lineTo(0.96, 0.14)
        ..quadraticBezierTo(0.86, 0.66, 0.56, 0.74)
        ..lineTo(-0.6, 0.74)
        ..quadraticBezierTo(-0.84, 0.6, -0.86, 0.12)
        ..close(),
      wood,
    );
    IslandPainter._line(
      canvas,
      const Offset(-0.78, 0.44),
      const Offset(0.78, 0.44),
      const Color(0xFFF2B632),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(ShipPainter old) => old.light != light;
}
