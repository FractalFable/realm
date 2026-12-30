import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

/// What the picture of a way to play shows.
enum LobbyScene {
  /// A ship on the open sea.
  voyage,

  /// A chart with a route from island to island.
  route,

  /// A goldfish, alone in its pond.
  goldfish,

  /// Cards that are laid out once more.
  replay,

  /// Two ships that meet.
  duel,

  /// Ships at a pier.
  harbor,

  /// A light that searches the sea.
  lighthouse,

  /// A flag on the highest mountain.
  summit,

  /// A ship above its own picture in the water.
  mirror,

  /// Three cards of which one is chosen, in front of round arches.
  arena,
}

/// A drawn picture of a [scene] in the colors of the theme.
///
/// Only for the eye: screen readers skip it. It fills the room that it gets.
class const LobbyScenePicture({
  /// What there is to see.
  required final LobbyScene scene,

  /// The light of the picture, or `null` for one that fits the [scene].
  final Color? tint,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors, :brightness, :isInk) = RealmStyle.of(context);
    final light =
        tint ??
        switch (scene) {
          .route || .harbor || .mirror when isInk => _inkGreen,
          .goldfish || .summit || .arena when isInk => _inkYellow,
          .replay when isInk => _inkPink,
          _ when isInk => colors.splash,
          .voyage || .duel || .lighthouse => colors.brand,
          .route || .harbor || .mirror => colors.leaf,
          .goldfish || .summit || .arena => colors.ember,
          .replay => colors.rare,
        };
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: StillPicture(
          // Each color by itself, because two themes can count as the same if
          // only some of their colors differ.
          look: (
            scene,
            light,
            brightness,
            isInk,
            (colors.ground, colors.surface, colors.ink),
            (colors.brand, colors.ember, colors.rare),
          ),
          child: CustomPaint(
            size: .infinite,
            painter: _ScenePainter(
              scene,
              colors,
              light,
              isNight: brightness == .dark,
              isInk: isInk,
            ),
          ),
        ),
      ),
    );
  }
}

/// The colors of cheap print. They are the same by day and by night, because
/// each picture is all of what is around them.
const _inkGreen = Color(0xFF5FD37A);
const _inkYellow = Color(0xFFFFD23C);
const _inkPink = Color(0xFFFF7FC4);
const _ink = Color(0xFF14090A);

class const _ScenePainter(
  final LobbyScene scene,
  final RealmColors colors,
  final Color tint, {
  required final bool isNight,
  required final bool isInk,
}) extends CustomPainter {
  /// [tint] on the surface, as strong as [strength] says.
  Color _tone(double strength) => isInk
      ? Color.lerp(tint, _ink, strength < 0.2 ? 0 : strength * 0.9)!
      : Color.lerp(colors.surface, tint, strength)!;

  /// The moon or the sun, and what shines in its light.
  Color get _pale => isInk
      ? const Color(0xFFFFFFFF)
      : isNight
      ? Color.lerp(tint, colors.ink, 0.75)!
      : _tone(0.07);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final area = Offset.zero & size;
    canvas
      ..save()
      ..clipRect(area)
      ..drawRect(
        area,
        Paint()
          ..shader = LinearGradient(
            begin: .topRight,
            end: .bottomLeft,
            colors: [_tone(0.42), _tone(0.14)],
          ).createShader(area),
      );
    if (isInk) _paintRays(canvas, size);
    switch (scene) {
      case .voyage:
        _paintVoyage(canvas, size);
      case .route:
        _paintRoute(canvas, size);
      case .goldfish:
        _paintGoldfish(canvas, size);
      case .replay:
        _paintReplay(canvas, size);
      case .duel:
        _paintDuel(canvas, size);
      case .harbor:
        _paintHarbor(canvas, size);
      case .lighthouse:
        _paintLighthouse(canvas, size);
      case .summit:
        _paintSummit(canvas, size);
      case .mirror:
        _paintMirror(canvas, size);
      case .arena:
        _paintArena(canvas, size);
    }
    if (isInk) {
      paintHalftone(canvas, area, _ink.withValues(alpha: 0.55), reach: 0.5);
    }
    canvas.restore();
  }

  /// Something happens here: rays from where the eye should go.
  void _paintRays(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = tint);
    final from = Offset(size.width * 0.55, size.height * 0.42);
    final far = size.width + size.height;
    final rays = Path();
    const count = 17;
    for (var i = 0; i < count; i++) {
      final turn = i * 2 * math.pi / count + 0.1;
      final wide = 0.07 + 0.05 * math.sin(i * 2.7);
      rays.addPolygon([
        from,
        from + Offset.fromDirection(turn - wide, far),
        from + Offset.fromDirection(turn + wide, far),
      ], true);
    }
    canvas.drawPath(rays, Paint()..color = Color.lerp(tint, _ink, 0.22)!);
  }

  void _paintVoyage(Canvas canvas, Size size) {
    final Size(:width, :height) = size;
    _paintLight(canvas, Offset(width * 0.76, height * 0.34), height * 0.17);
    _paintWaves(canvas, size, y: 0.66, strength: 0.3, phase: 0.4);
    _paintShip(canvas, Offset(width * 0.56, height * 0.79), height * 0.66);
    _paintWaves(canvas, size, y: 0.76, strength: 0.42, phase: 2.1);
    _paintWaves(canvas, size, y: 0.88, strength: 0.56, phase: 4);
  }

  void _paintArena(Canvas canvas, Size size) {
    final Size(:width, :height) = size;
    final wall = Paint()..color = _tone(0.5);
    final step = height * 0.36;
    final count = (width / step).ceil() + 1;
    // Two rows of arches, as wide as the picture is.
    for (final (top, high) in const [(0.1, 0.26), (0.42, 0.34)]) {
      final row = Path()
        ..fillType = .evenOdd
        ..addRect(
          Rect.fromLTRB(0, height * (top - 0.04), width, height * (top + high)),
        );
      for (var i = 0; i < count; i++) {
        final middle = width / 2 + (i - count ~/ 2) * step;
        row.addRRect(
          RRect.fromRectAndCorners(
            Rect.fromLTRB(
              middle - step * 0.3,
              height * (top + 0.04),
              middle + step * 0.3,
              height * (top + high),
            ),
            topLeft: .circular(step * 0.3),
            topRight: .circular(step * 0.3),
          ),
        );
      }
      canvas.drawPath(row, wall);
    }
    canvas.drawRect(
      Rect.fromLTRB(0, height * 0.76, width, height),
      Paint()..color = _tone(0.3),
    );
    final shape = Leaf.radius(height * 0.07);
    for (final (x, lift, isChosen) in const [
      (-0.42, 0.0, false),
      (0.42, 0.0, false),
      (0.0, 0.1, true),
    ]) {
      final card = shape.toRRect(
        Rect.fromCenter(
          center: Offset(width / 2 + x * height, height * (0.62 - lift)),
          width: height * 0.36,
          height: height * 0.52,
        ),
      );
      canvas
        ..drawRRect(card, Paint()..color = isChosen ? _pale : _dark)
        ..drawRRect(
          card,
          Paint()
            ..style = .stroke
            ..strokeWidth = height * 0.018
            ..color = isChosen ? colors.rare : _tone(0.6),
        );
      if (isChosen) {
        final Offset(:dx, :dy) = card.center;
        final star = height * 0.13;
        canvas.drawPath(
          Path()
            ..moveTo(dx, dy - star)
            ..quadraticBezierTo(dx, dy, dx + star, dy)
            ..quadraticBezierTo(dx, dy, dx, dy + star)
            ..quadraticBezierTo(dx, dy, dx - star, dy)
            ..quadraticBezierTo(dx, dy, dx, dy - star)
            ..close(),
          Paint()..color = colors.rare,
        );
      }
    }
  }

  void _paintDuel(Canvas canvas, Size size) {
    final Size(:width, :height) = size;
    _paintLight(canvas, Offset(width * 0.5, height * 0.42), height * 0.2);
    _paintWaves(canvas, size, y: 0.66, strength: 0.3, phase: 1);
    // Bow to bow, with a little water between them.
    final ship = math.min(height * 0.6, width * 0.39);
    final gap = ship * 0.78;
    final foot = height * 0.8;
    _paintShip(canvas, Offset(width / 2 - gap, foot), ship);
    _paintShip(canvas, Offset(width / 2 + gap, foot), ship, looksLeft: true);
    _paintWaves(canvas, size, y: 0.77, strength: 0.42, phase: 3);
    _paintWaves(canvas, size, y: 0.89, strength: 0.56, phase: 5);
  }

  /// What stands dark in front of the light.
  Color get _dark => isInk
      ? _ink
      : isNight
      ? Color.lerp(colors.ground, tint, 0.08)!
      : _tone(0.92);

  void _paintHarbor(Canvas canvas, Size size) {
    final Size(:width, :height) = size;
    _paintLight(canvas, Offset(width * 0.24, height * 0.36), height * 0.15);
    _paintWaves(canvas, size, y: 0.66, strength: 0.3, phase: 2);
    _paintShip(canvas, Offset(width * 0.52, height * 0.78), height * 0.62);
    _paintShip(canvas, Offset(width * 0.72, height * 0.8), height * 0.48);
    _paintWaves(canvas, size, y: 0.78, strength: 0.44, phase: 0.6);
    final wood = Paint()..color = _dark;
    final deck = height * 0.7;
    final start = width * 0.82;
    canvas.drawRect(
      Rect.fromLTRB(start, deck, width, deck + height * 0.05),
      wood,
    );
    for (var x = start + height * 0.05; x < width; x += height * 0.22) {
      canvas.drawRect(
        Rect.fromLTWH(x, deck - height * 0.06, height * 0.05, height),
        wood,
      );
    }
  }

  void _paintLighthouse(Canvas canvas, Size size) {
    final Size(:width, :height) = size;
    final foot = Offset(width * 0.76, height * 0.8);
    final lamp = foot - Offset(0, height * 0.6);
    for (final (spread, strength) in const [(0.2, 0.16), (0.1, 0.24)]) {
      canvas.drawPath(
        Path()
          ..moveTo(lamp.dx, lamp.dy)
          ..lineTo(0, lamp.dy - height * (spread - 0.12))
          ..lineTo(0, lamp.dy + height * (spread + 0.22))
          ..close(),
        Paint()..color = _pale.withValues(alpha: strength),
      );
    }
    _paintWaves(canvas, size, y: 0.7, strength: 0.3, phase: 1.4);
    _paintShip(canvas, Offset(width * 0.3, height * 0.8), height * 0.44);
    final dark = Paint()..color = _dark;
    canvas
      ..save()
      ..translate(foot.dx, foot.dy)
      ..scale(height)
      ..drawOval(const Rect.fromLTRB(-0.34, -0.09, 0.34, 0.2), dark)
      ..drawPath(
        Path()
          ..moveTo(-0.055, -0.54)
          ..lineTo(0.055, -0.54)
          ..lineTo(0.09, 0)
          ..lineTo(-0.09, 0)
          ..close(),
        Paint()..color = _pale,
      )
      ..drawRect(const Rect.fromLTRB(-0.071, -0.32, 0.071, -0.2), dark)
      ..drawRect(const Rect.fromLTRB(-0.085, -0.56, 0.085, -0.53), dark)
      ..drawRect(
        const Rect.fromLTRB(-0.045, -0.65, 0.045, -0.56),
        Paint()..color = colors.ember,
      )
      ..drawPath(
        Path()
          ..moveTo(-0.07, -0.65)
          ..lineTo(0, -0.74)
          ..lineTo(0.07, -0.65)
          ..close(),
        dark,
      )
      ..restore();
    _paintWaves(canvas, size, y: 0.84, strength: 0.46, phase: 3.4);
  }

  void _paintSummit(Canvas canvas, Size size) {
    final Size(:width, :height) = size;
    _paintLight(canvas, Offset(width * 0.22, height * 0.34), height * 0.15);
    // From far to near; the middle one is the highest.
    for (final (x, top, wide, strength) in const [
      (0.3, 0.52, 1.1, 0.42),
      (0.84, 0.44, 1.2, 0.5),
      (0.6, 0.28, 1.25, 0.64),
    ]) {
      final peak = Offset(width * x, height * top);
      final half = height * wide;
      canvas
        ..drawPath(
          Path()
            ..moveTo(peak.dx, peak.dy)
            ..lineTo(peak.dx + half, height)
            ..lineTo(peak.dx - half, height)
            ..close(),
          Paint()..color = _tone(strength),
        )
        ..drawPath(
          // The snow.
          Path()
            ..moveTo(peak.dx, peak.dy)
            ..lineTo(peak.dx + half * 0.24, peak.dy + (height - peak.dy) * 0.24)
            ..lineTo(peak.dx + half * 0.08, peak.dy + (height - peak.dy) * 0.19)
            ..lineTo(peak.dx - half * 0.03, peak.dy + (height - peak.dy) * 0.3)
            ..lineTo(peak.dx - half * 0.1, peak.dy + (height - peak.dy) * 0.19)
            ..lineTo(peak.dx - half * 0.2, peak.dy + (height - peak.dy) * 0.2)
            ..close(),
          Paint()..color = _pale,
        );
    }
    final top = Offset(width * 0.6, height * 0.28);
    final pole = height * 0.22;
    canvas
      ..drawLine(
        top,
        top - Offset(0, pole),
        Paint()
          ..color = _dark
          ..strokeWidth = height * 0.02,
      )
      ..drawPath(
        Path()
          ..moveTo(top.dx, top.dy - pole)
          ..lineTo(top.dx + pole * 0.8, top.dy - pole * 0.74)
          ..lineTo(top.dx, top.dy - pole * 0.46)
          ..close(),
        Paint()..color = colors.brand,
      );
  }

  void _paintMirror(Canvas canvas, Size size) {
    final Size(:width, :height) = size;
    final sea = height * 0.54;
    final ship = height * 0.48;
    _paintLight(canvas, Offset(width * 0.72, height * 0.24), height * 0.12);
    canvas
      ..drawRect(
        Rect.fromLTRB(0, sea, width, height),
        Paint()..color = _tone(0.34),
      )
      ..saveLayer(
        Rect.fromLTRB(0, sea, width, height),
        Paint()..color = colors.ink.withValues(alpha: 0.45),
      )
      ..translate(0, sea * 2)
      ..scale(1, -1);
    _paintShip(canvas, Offset(width * 0.46, sea), ship);
    canvas.restore();
    _paintShip(canvas, Offset(width * 0.46, sea), ship);
    // Ripples, wider the closer they are.
    final ripple = Paint()
      ..color = _tone(0.5)
      ..strokeCap = .round
      ..strokeWidth = height * 0.012;
    for (final (x, y, wide) in const [
      (0.16, 0.62, 0.12),
      (0.74, 0.66, 0.16),
      (0.3, 0.77, 0.2),
      (0.66, 0.86, 0.26),
    ]) {
      final start = Offset(width * (x - wide / 2), height * y);
      canvas.drawLine(start, start + Offset(width * wide, 0), ripple);
    }
  }

  void _paintLight(Canvas canvas, Offset center, double radius) {
    for (final (size, strength) in const [(2.1, 0.12), (1.5, 0.18)]) {
      canvas.drawCircle(
        center,
        radius * size,
        Paint()..color = _pale.withValues(alpha: strength),
      );
    }
    canvas.drawCircle(center, radius, Paint()..color = _pale);
  }

  /// Water from [y], a part of the height, down to the lower edge.
  void _paintWaves(
    Canvas canvas,
    Size size, {
    required double y,
    required double strength,
    required double phase,
  }) {
    final top = size.height * y;
    final swell = size.height * 0.022;
    final path = Path()..moveTo(0, size.height);
    for (var x = 0.0; x <= size.width + 6; x += 6) {
      final turn = x / (size.height * 0.16) + phase;
      path.lineTo(
        x,
        top + swell * math.sin(turn) + swell * 0.6 * math.sin(turn * 0.43),
      );
    }
    path
      ..lineTo(size.width + 6, size.height)
      ..close();
    canvas.drawPath(path, Paint()..color = _tone(strength));
  }

  /// A ship with two masts whose keel is at [foot].
  void _paintShip(
    Canvas canvas,
    Offset foot,
    double height, {
    bool looksLeft = false,
  }) {
    final wood = Paint()..color = _dark;
    final rope = Paint()
      ..color = wood.color
      ..style = .stroke
      ..strokeWidth = 0.022;
    final cloth = Paint()..color = Color.lerp(_pale, tint, isInk ? 0 : 0.1)!;
    final edge = Paint()
      ..color = _ink
      ..style = .stroke
      ..strokeJoin = .round
      ..strokeWidth = 0.02;
    canvas
      ..save()
      ..translate(foot.dx, foot.dy)
      ..scale(looksLeft ? -height : height, height)
      ..drawLine(const Offset(0.4, -0.2), const Offset(0.68, -0.36), rope)
      ..drawLine(const Offset(0.66, -0.35), const Offset(0.16, -0.86), rope);
    for (final (x, top) in const [(-0.17, -1.0), (0.15, -0.92)]) {
      canvas
        ..drawLine(Offset(x, -0.15), Offset(x, top), rope)
        ..drawPath(
          Path()
            ..moveTo(x, top)
            ..lineTo(x - 0.15, top + 0.035)
            ..lineTo(x, top + 0.07)
            ..close(),
          wood,
        );
      for (final (from, to, wide) in [
        (top + 0.1, top + 0.33, 0.11),
        (top + 0.36, -0.25, 0.15),
      ]) {
        final middle = (from + to) / 2;
        final sail = Path()
          ..moveTo(x - wide, from)
          ..lineTo(x + wide, from)
          ..quadraticBezierTo(x + wide + 0.09, middle, x + wide, to)
          ..quadraticBezierTo(x + 0.03, to - 0.05, x - wide, to)
          ..quadraticBezierTo(x - wide + 0.08, middle, x - wide, from)
          ..close();
        canvas.drawPath(sail, cloth);
        if (isInk) canvas.drawPath(sail, edge);
      }
    }
    canvas
      ..drawPath(
        Path()
          ..moveTo(-0.46, -0.28)
          ..lineTo(-0.27, -0.26)
          ..lineTo(-0.25, -0.17)
          ..lineTo(0.28, -0.17)
          ..lineTo(0.5, -0.25)
          ..quadraticBezierTo(0.44, -0.04, 0.32, 0.04)
          ..lineTo(-0.34, 0.04)
          ..quadraticBezierTo(-0.44, -0.08, -0.46, -0.28)
          ..close(),
        wood,
      )
      ..restore();
  }

  void _paintRoute(Canvas canvas, Size size) {
    final Size(:width, :height) = size;
    final grid = Paint()
      ..color = _tone(0.34)
      ..strokeWidth = 1;
    final step = height * 0.3;
    for (var x = step / 2; x < width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, height), grid);
    }
    for (var y = step / 2; y < height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(width, y), grid);
    }

    final stops = [
      Offset(width * 0.13, height * 0.68),
      Offset(width * 0.4, height * 0.36),
      Offset(width * 0.62, height * 0.7),
      Offset(width * 0.86, height * 0.42),
    ];
    for (final (index, stop) in stops.indexed) {
      final wide = math.min(height, width * 0.52) * (0.17 + 0.035 * index);
      for (final (grow, strength) in const [(1.45, 0.3), (1.0, 0.55)]) {
        canvas.drawOval(
          Rect.fromCenter(
            center: stop,
            width: wide * 2 * grow,
            height: wide * 1.1 * grow,
          ),
          Paint()..color = _tone(strength),
        );
      }
    }
    final route = Path()..moveTo(stops.first.dx, stops.first.dy);
    for (var i = 1; i < stops.length; i++) {
      final (from, to) = (stops[i - 1], stops[i]);
      final middle = (from.dx + to.dx) / 2;
      route.cubicTo(middle, from.dy, middle, to.dy, to.dx, to.dy);
    }
    final dot = Paint()..color = isInk ? _pale : colors.ink;
    for (final metric in route.computeMetrics()) {
      final gap = height * 0.075;
      for (var at = 0.0; at < metric.length - gap; at += gap) {
        canvas.drawCircle(
          metric.getTangentForOffset(at)!.position,
          height * 0.013,
          dot,
        );
      }
    }
    final goal = stops.last;
    final pole = height * 0.32;
    canvas
      ..drawLine(
        goal,
        goal - Offset(0, pole),
        Paint()
          ..color = isInk ? _ink : colors.ink
          ..strokeCap = .round
          ..strokeWidth = height * 0.018,
      )
      ..drawPath(
        Path()
          ..moveTo(goal.dx, goal.dy - pole)
          ..lineTo(goal.dx - pole * 0.62, goal.dy - pole * 0.78)
          ..lineTo(goal.dx, goal.dy - pole * 0.52)
          ..close(),
        Paint()..color = isInk ? _pale : colors.ember,
      );
  }

  void _paintGoldfish(Canvas canvas, Size size) {
    final Size(:width, :height) = size;
    final center = Offset(width * 0.52, height * 0.52);
    final ring = Paint()
      ..style = .stroke
      ..strokeWidth = height * 0.012;
    for (var i = 1; i <= 4; i++) {
      canvas.drawOval(
        Rect.fromCenter(
          center: center,
          width: height * (0.75 + i * 0.62),
          height: height * (0.36 + i * 0.3),
        ),
        ring..color = _tone(0.44 - i * 0.05),
      );
    }
    canvas
      ..save()
      ..translate(center.dx, center.dy)
      ..rotate(-0.16)
      ..scale(height * 0.62)
      ..drawPath(
        // The tail and the fins, thin as a veil.
        Path()
          ..moveTo(-0.24, 0)
          ..cubicTo(-0.42, -0.1, -0.52, -0.32, -0.74, -0.3)
          ..cubicTo(-0.64, -0.14, -0.62, -0.06, -0.56, 0.01)
          ..cubicTo(-0.64, 0.08, -0.66, 0.2, -0.7, 0.34)
          ..cubicTo(-0.5, 0.3, -0.4, 0.12, -0.24, 0)
          ..moveTo(-0.14, -0.14)
          ..cubicTo(-0.12, -0.32, 0.06, -0.36, 0.2, -0.3)
          ..lineTo(0.18, -0.14)
          ..close()
          ..moveTo(0, 0.14)
          ..cubicTo(-0.04, 0.26, -0.12, 0.32, -0.2, 0.32)
          ..cubicTo(-0.2, 0.22, -0.16, 0.14, -0.1, 0.1)
          ..close(),
        Paint()..color = _tone(0.62),
      )
      ..drawPath(
        Path()
          ..moveTo(-0.3, 0)
          ..cubicTo(-0.14, -0.2, 0.2, -0.26, 0.44, -0.02)
          ..cubicTo(0.26, 0.2, -0.1, 0.2, -0.3, 0)
          ..close(),
        Paint()..color = isInk ? _pale : _tone(0.95),
      )
      ..drawCircle(
        const Offset(0.29, -0.05),
        0.026,
        Paint()..color = isInk ? _ink : colors.surface,
      )
      ..restore();
    for (final (x, y, r) in const [
      (0.42, -0.2, 0.03),
      (0.52, -0.3, 0.02),
      (0.47, -0.39, 0.014),
    ]) {
      canvas.drawCircle(
        center + Offset(x, y) * height,
        r * height,
        ring..color = _tone(0.7),
      );
    }
  }

  void _paintReplay(Canvas canvas, Size size) {
    final Size(:width, :height) = size;
    final hand = Offset(width / 2, height * 1.5);
    final card = Rect.fromCenter(
      center: Offset(0, -height * 0.98),
      width: height * 0.44,
      height: height * 0.62,
    );
    final shape = Leaf.radius(height * 0.09);
    for (final i in const [-2, 2, -1, 1, 0]) {
      final outline = shape.toRRect(card);
      canvas
        ..save()
        ..translate(hand.dx, hand.dy)
        ..rotate(i * 0.27)
        ..drawRRect(
          outline,
          Paint()..color = i == 0 ? _pale : _tone(0.5 - 0.09 * i.abs()),
        )
        ..drawRRect(
          outline,
          Paint()
            ..color = _tone(0.75)
            ..style = .stroke
            ..strokeWidth = height * 0.012,
        );
      if (i == 0) {
        final side = height * 0.1;
        canvas.drawPath(
          Path()
            ..moveTo(-side * 0.7, card.center.dy - side)
            ..lineTo(side, card.center.dy)
            ..lineTo(-side * 0.7, card.center.dy + side)
            ..close(),
          Paint()..color = isNight ? colors.ground : _tone(0.95),
        );
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_ScenePainter old) =>
      old.scene != scene ||
      old.colors != colors ||
      old.tint != tint ||
      old.isNight != isNight ||
      old.isInk != isInk;
}
