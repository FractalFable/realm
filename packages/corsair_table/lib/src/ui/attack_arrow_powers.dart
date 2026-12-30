part of 'attack_arrow.dart';

/// As [attackLineBetween], but the way of [power] after [time] seconds. One that
/// goes from corner to corner also has its corners.
({Path line, double width, List<Offset>? corners}) _powerLineBetween(
  Rect from,
  Rect to,
  Power power, {
  required double time,
}) {
  final (line: plain, :width) = attackLineBetween(from, to);
  final way = to.center - from.center;
  if (way.distance < 1) return (line: plain, width: 0, corners: null);
  final size = math.min(from.width, to.width);
  final along = way / way.distance;
  final across = Offset(-along.dy, along.dx) * (along.dy < 0 ? -1 : 1);
  final start = from.center + along * from.height * 0.08;
  final goal = to.center;
  final long = (goal - start).distance;
  Offset at(double forward, double side) =>
      start + along * (long * forward) + across * side;
  final line = Path()..moveTo(start.dx, start.dy);
  List<Offset>? corners;
  void follow(Offset Function(double part) place, [int steps = 90]) {
    for (var i = 1; i <= steps; i++) {
      final next = place(i / steps);
      line.lineTo(next.dx, next.dy);
    }
  }

  void bend(
    double share, {
    double wave = 0,
    double waves = 1,
    double pace = 0,
  }) => follow((part) {
    final hold = math.sin(math.pi * part);
    return at(
      part,
      hold * (long * share).clamp(size * share, size * share * 4) +
          hold *
              size *
              wave *
              math.sin(math.pi * 2 * waves * part - time * pace),
    );
  });

  /// Sharp corners, at other places [pace] times a second.
  void jag(double reach, double each, double pace) {
    final count = (long / (size * each)).round().clamp(3, 14);
    final turn = (time * pace).floor();
    corners = [start];
    for (var i = 1; i <= count; i++) {
      final next = at(
        (i + 0.6 * (sparkChance(i, turn) - 0.5)) / (count + 1),
        (i.isOdd ? 1 : -1) * size * reach * (0.35 + sparkChance(i + 30, turn)) +
            size * 0.12 * math.sin(math.pi * i / (count + 1)),
      );
      corners!.add(next);
      line.lineTo(next.dx, next.dy);
    }
    corners!.add(goal);
    line.lineTo(goal.dx, goal.dy);
  }

  final waves = (long / (size * 2.2)).clamp(1.0, 3.0);
  switch (power) {
    case .fire:
      bend(0.24, wave: 0.03, waves: waves * 2, pace: 7);
    case .magma:
      bend(0.32);
    case .lightning:
      jag(0.17, 0.42, 7);
    case .aura:
      jag(0.12, 0.34, 9);
    case .quake:
      bend(0.12);
    case .ice:
      bend(0.1);
    case .smoke:
      bend(0.16, wave: 0.2, waves: waves, pace: 1.1);
    case .sand:
      bend(0.2, wave: 0.1, waves: waves, pace: 2.4);
    case .water:
      bend(0.14, wave: 0.17, waves: waves * 1.2, pace: 4.5);
    case .poison:
      bend(0.2, wave: 0.1, waves: waves, pace: 1.6);
    // Is drawn into a whirl around the target.
    case .darkness:
      const turns = 1.25;
      final reach = size * 0.36;
      final arrival = (goal - start).direction + math.pi;
      final rim = goal + Offset.fromDirection(arrival + math.pi / 2, reach);
      final bow = across * size * 0.35;
      follow((part) {
        final p = part.clamp(0.0, 1.0);
        return Offset.lerp(start, rim, p)! + bow * math.sin(math.pi * p);
      }, 50);
      for (var i = 1; i <= 50; i++) {
        final p = i / 50;
        final next =
            goal +
            Offset.fromDirection(
              arrival + math.pi / 2 + p * turns * 2 * math.pi,
              reach * (1 - p * 0.75),
            );
        line.lineTo(next.dx, next.dy);
      }
    // Shoots out and swings, again every 2.2 seconds.
    case .rubber:
      final since = time % 2.2;
      final swing = math.exp(-2.6 * since) * math.sin(since * 21);
      follow((part) {
        final hold = math.sin(math.pi * part);
        return at(
          part,
          hold * size * 0.28 +
              size * 0.3 * swing * math.sin(math.pi * 2 * part),
        );
      });
    case .strings:
      bend(0.12);
    case .room:
      bend(0.2);
    case .slash:
      bend(0.16);
    case .metal:
      bend(0.26, wave: 0.03, waves: waves * 2, pace: 5);
    case .petals:
      bend(0.2, wave: 0.15, waves: waves, pace: 1.8);
    case .hearts:
      bend(0.3);
    case .music:
      bend(0.12, wave: 0.15, waves: waves, pace: 2.6);
  }
  return (line: line, width: width, corners: corners);
}

/// Draws an arrow that looks like a power, once, with the tools of [pen].
class _PowerPen(
  final _ArrowPen pen, {

  /// Where the arrow turns, if it has corners.
  required final List<Offset>? corners,
}) {
  Canvas get canvas => pen.canvas;
  double get length => pen.length;
  double get w => pen.thick;
  double get time => pen.time ?? 0;

  bool get isStill => pen.time == null;

  /// The colors of [power] itself, or the tones of the chosen one.
  PowerTones _tones(Power power) =>
      pen.color == .own ? power.colors : power.tonesOf(pen._body, pen._light);

  (Offset, Offset) at(double way) => pen._at(way);
  Offset get goal => at(length).$1;

  /// Forward, there.
  Offset forward(Offset side) => Offset(side.dy, -side.dx);
  double chance(int index, [int count = 0]) => sparkChance(index, count);

  void draw(Power power) {
    final (deep, body, light) = _tones(power);
    switch (power) {
      case .fire:
        _fire(deep, body, light);
      case .magma:
        _magma(deep, body, light);
      case .lightning:
        _bolt(deep, body, light);
      case .aura:
        _aura(deep, body, light);
      case .quake:
        _quake(deep, body, light);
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
  }

  // Parts that several of them have.

  /// A tail that grows into a ball at the end.
  List<BandStop> _comet(
    double scale, {
    double ball = 2.3,
    double wild = 0,
    double phase = 0,
    double pace = 11,
    double around = 0,
    double tail = 0.25,
  }) {
    final radius = math.min(w * ball, length * 0.3);
    return pen._band(length, steps: 130, (part, side) {
      final left = length * (1 - part) - radius;
      final x = part * length / w;
      final flicker =
          math.sin(x * 0.8 - time * pace + side * 1.7 + phase) +
          0.6 * math.sin(x * 1.7 - time * pace * 1.5 + side * 2.9 + phase * 2);
      final body = left < 0
          ? 0.0
          : w *
                    (tail + (ball * 0.62 - tail) * part * part) *
                    scale *
                    (1 + wild * flicker) +
                around;
      final r = radius * scale + around;
      final round = left.abs() < r ? math.sqrt(r * r - left * left) : 0.0;
      return math.max(math.max(body, round), 0);
    });
  }

  /// Round shapes that run into each other, with one line around all.
  void _puffs(
    List<(Offset, double)> puffs,
    PowerTones tones, {
    double line = 0.42,
  }) {
    final (deep, body, light) = tones;
    for (final (color, grow, shift, share) in [
      (_shade, w * line, 0.0, 1.0),
      (deep, 0.0, 0.0, 1.0),
      (body, 0.0, 0.14, 0.84),
      (light, 0.0, 0.32, 0.5),
    ]) {
      final paint = Paint()..color = color;
      for (final (place, radius) in puffs) {
        if (radius < 0.3) continue;
        canvas.drawCircle(
          place - Offset(radius * shift * 0.6, radius * shift),
          radius * share + grow,
          paint,
        );
      }
    }
  }

  void _outlined(Path path, Color color, {double line = 0.7}) {
    pen
      .._stroke(path, _shade, w * line)
      .._fill(path, color);
  }

  /// A shape around [at] from points that are as far as [w] times the numbers.
  Path _shape(
    Offset at,
    double turn,
    double scale,
    List<(double, double)> points,
  ) {
    final (c, s) = (math.cos(turn) * scale, math.sin(turn) * scale);
    return Path()..addPolygon([
      for (final (x, y) in points) at + Offset(x * c - y * s, x * s + y * c),
    ], true);
  }

  /// Rays all around a place, of which every other one is short.
  Path _burst(Offset at, double radius, int rays, int seed, double inner) =>
      Path()..addPolygon([
        for (var i = 0; i < rays * 2; i++)
          at +
              Offset.fromDirection(
                i * math.pi / rays + seed * 0.7,
                radius * (i.isEven ? 0.7 + 0.5 * chance(i, seed) : inner),
              ),
      ], true);

  /// What falls down from the line.
  void _drips(int count, Color color, {double size = 0.45}) {
    for (var i = 0; i < count; i++) {
      final lives = time * 0.9 + chance(i, 1);
      final (born, age) = (lives.floor(), lives - lives.floor());
      final (place, _) = at(length * (0.15 + 0.85 * chance(i, born + 2)));
      final radius = w * size * (1 - age * 0.6) * math.min(1, age * 6);
      final drop = place + Offset(0, w * (1 + 5 * age * age));
      canvas
        ..drawCircle(drop, radius + w * 0.22, Paint()..color = _shade)
        ..drawCircle(drop, radius, Paint()..color = color);
    }
  }
}

/// The elements, and what else has no form of its own.
extension on _PowerPen {
  void _fire(Color deep, Color body, Color light) {
    pen._shineAlong(
      body,
      start: 0,
      end: length + w * 2,
      across: (_, _) => (0, w * 5),
      strengthsAt: (way) =>
          (_, out) =>
              0.45 * math.pow(1 - math.min(1, out / (w * 5)), 2) * way / length,
    );
    pen
      .._fillBand(
        _comet(1, wild: 0.5, tail: 0.6, around: w * 0.4, ball: 2.9),
        _shade,
      )
      .._fillBand(_comet(1, wild: 0.5, tail: 0.6, ball: 2.9), deep)
      .._fillBand(
        _comet(0.78, wild: 0.5, tail: 0.6, phase: 1.3, ball: 2.9),
        body,
      )
      .._fillBand(
        _comet(0.52, wild: 0.46, tail: 0.6, phase: 2.3, ball: 2.9),
        light,
      )
      .._fillBand(
        _comet(0.27, wild: 0.4, tail: 0.6, phase: 3.3, ball: 2.9),
        Color.lerp(light, _white, 0.75)!,
      );
    for (var i = 0; i < 15; i++) {
      final part = 0.12 + 0.8 * ((chance(i) + time * 0.35) % 1);
      final (place, side) = at(length * part);
      final out = i.isEven ? side : -side;
      final back = -forward(side);
      final size =
          w * (1.1 + 2.0 * part) * (0.7 + 0.4 * math.sin(time * 13 + i * 2));
      final foot = place + out * w * (0.35 + 0.8 * part * part);
      final tip = foot + out * size * 0.75 + back * size * 1.5;
      for (final (color, share) in [(deep, 1.0), (body, 0.62)]) {
        final end = Offset.lerp(foot, tip, share)!;
        final (a, b) = (
          foot - back * size * 0.55 * share,
          foot + back * size * 0.5 * share,
        );
        final (ca, cb) = (
          foot + out * size * 0.6 * share,
          foot + back * size * 0.8 * share,
        );
        pen._fill(
          Path()
            ..moveTo(a.dx, a.dy)
            ..quadraticBezierTo(ca.dx, ca.dy, end.dx, end.dy)
            ..quadraticBezierTo(cb.dx, cb.dy, b.dx, b.dy)
            ..close(),
          color,
        );
      }
    }
    // Tongues that come loose and rise.
    for (var i = 0; i < 24; i++) {
      final lives = time * 1.5 + chance(i, 1);
      final (born, age) = (lives.floor(), lives - lives.floor());
      final (place, side) = at(length * (0.1 + 0.88 * chance(i, born)));
      final size = w * (1.35 - 1.2 * age) * (0.55 + chance(i, born + 9) * 0.8);
      final here =
          place +
          side * w * (i.isEven ? 1.4 : -1.4) * (0.6 + age) -
          Offset(0, w * 4 * age);
      final flame = _shape(here, math.sin(time * 9 + i) * 0.4, size, const [
        (0, -1.7),
        (0.6, -0.2),
        (0.45, 0.6),
        (0, 0.9),
        (-0.45, 0.6),
        (-0.6, -0.2),
      ]);
      if (i.isEven) pen._stroke(flame, deep, w * 0.45);
      pen._fill(flame, i % 3 == 0 ? light : body);
    }
  }

  void _magma(Color deep, Color body, Color light) {
    _drips(9, body, size: 0.6);
    pen
      .._fillBand(
        _comet(1, wild: 0.1, pace: 3, around: w * 0.4, ball: 2.7),
        _shade,
      )
      .._fillBand(_comet(1, wild: 0.1, pace: 3, ball: 2.7), deep)
      .._fillBand(_comet(0.8, wild: 0.16, pace: 3, phase: 1, ball: 2.7), body)
      .._fillBand(
        _comet(0.42, wild: 0.25, pace: 3, phase: 2, ball: 2.7),
        light,
      );
    // Crust that swims on it.
    for (var i = 0; i < 15; i++) {
      final part = (chance(i) + time * 0.22) % 1;
      final (place, side) = at((length - w * 1.5) * part);
      final reach = w * (0.2 + 1.3 * part * part);
      final crust = _burst(
        place + side * reach * (chance(i, 4) * 2 - 1),
        w * (0.3 + 0.75 * part) * math.sin(math.pi * math.min(1, part * 1.05)),
        5,
        i,
        0.62,
      );
      pen._fill(crust, Color.lerp(deep, _shade, 0.65)!);
    }
    for (var i = 0; i < 5; i++) {
      final age = (time * 0.8 + chance(i, 5)) % 1;
      canvas.drawCircle(
        goal - Offset(w * 4 * (chance(i, 6) - 0.5), w * (1 + 3.5 * age)),
        w * 0.35 * (1 - age),
        Paint()..color = light,
      );
    }
  }

  /// Short bolts that leave the main one.
  List<List<Offset>> _forks(int count, double reach, double pace) {
    final turn = (time * pace).floor();
    List<Offset> fork(int i) {
      final (place, side) = at(length * (0.12 + 0.8 * chance(i, turn + 40)));
      final to = i.isEven ? side : -side;
      final places = [place];
      for (var k = 0; k < 3; k++) {
        final step =
            to * (k == 1 ? 0.2 : 1) + forward(side) * (k == 1 ? 1.1 : 0.5);
        places.add(
          places.last + step * (w * reach * (0.5 + chance(i * 3 + k, turn))),
        );
      }
      return places;
    }

    return [for (var i = 0; i < count; i++) fork(i)];
  }

  /// The part of [corners] that is there.
  List<Offset> _bent() {
    final places = [corners!.first];
    var left = length;
    for (final next in corners!.skip(1)) {
      final way = next - places.last;
      if (way.distance >= left) {
        return places..add(places.last + way * (left / way.distance));
      }
      left -= way.distance;
      places.add(next);
    }
    return places;
  }

  /// Lines from corner to corner. They are bands, as everything long.
  void _sharp(List<List<Offset>> lines, Color color, double width) {
    List<BandStop> band(List<Offset> places) {
      Offset sideAfter(int i) {
        final way = places[i + 1] - places[i];
        return Offset(-way.dy, way.dx) / math.max(way.distance, 0.001);
      }

      return [
        for (final (i, place) in places.indexed)
          if ((
                sideAfter(math.max(0, i - 1)),
                sideAfter(math.min(i, places.length - 2)),
              )
              case (final before, final after))
            if (before + after case final both)
              (
                at: place,
                side: both / math.max(both.distance, 0.001),
                // A corner reaches further out, but not a very sharp one.
                left: width / math.max(both.distance, 1.2),
                right: width / math.max(both.distance, 1.2),
              ),
      ];
    }

    canvas.drawBands(
      [for (final line in lines) band(line)],
      color,
      feather: pen.pixel,
    );
  }

  void _bolt(Color deep, Color body, Color light) {
    final path = [_bent()];
    final forks = _forks(6, 1.5, 7);
    final turn = (time * 14).floor();
    final star = _burst(goal, w * 4.6, 9, turn % 7, 0.36);
    for (final (color, wide, thin) in [
      (deep.withValues(alpha: 0.22), 5.4, 3.0),
      (deep.withValues(alpha: 0.35), 3.4, 2.0),
      (_shade, 2.3, 1.3),
      (body, 1.45, 0.62),
      (light, 0.6, 0.0),
    ]) {
      if (thin > 0) _sharp(forks, color, w * thin);
      _sharp(path, color, w * wide);
      if (wide > 1) pen._stroke(star, color, w * (wide - 1.4).clamp(0.01, 9));
    }
    pen
      .._fill(star, body)
      .._fill(_burst(goal, w * 2.7, 9, turn % 7, 0.36), light);
  }

  void _ice(Color deep, Color body, Color light) {
    /// A crystal with a bright and a dark half.
    void crystal(Offset foot, double angle, double long, double wide) {
      final (d, n) = (
        Offset.fromDirection(angle),
        Offset.fromDirection(angle + math.pi / 2),
      );
      final (tip, waist) = (foot + d * long, foot + d * long * 0.62);
      final whole = Path()
        ..addPolygon([
          foot - n * wide * 0.6,
          waist - n * wide,
          tip,
          waist + n * wide,
          foot + n * wide * 0.6,
        ], true);
      _outlined(whole, body, line: 0.6);
      pen
        .._fill(
          Path()
            ..addPolygon([foot, waist + n * wide, tip], true)
            ..addPolygon([foot, foot + n * wide * 0.6, waist + n * wide], true),
          deep,
        )
        .._fill(
          Path()..addPolygon([
            foot - n * wide * 0.3,
            waist - n * wide * 0.62,
            tip - d * long * 0.12,
            foot,
          ], true),
          light,
        );
    }

    double core(double part, int _) => w * (0.35 + 0.75 * part);
    pen
      .._fillBand(pen._band(length, core, around: w * 0.35), _shade)
      .._fillBand(pen._band(length, core), deep);
    final gap = w * 1.5;
    for (var i = 0; i * gap < length - w * 2; i++) {
      final way = i * gap + w * 0.4;
      final part = way / length;
      final (place, side) = at(way);
      final angle = forward(side).direction;
      // Each comes out of the one before.
      final up = Curves.easeOutBack.transform(
        ((length - way) / (w * 5)).clamp(0.0, 1.0),
      );
      final long = w * (2.4 + 2.9 * part) * (0.55 + 0.95 * chance(i)) * up;
      final lean = 0.22 + 0.62 * chance(i, 2);
      crystal(
        place,
        angle + (i.isEven ? lean : -lean),
        long,
        w * (0.42 + 0.36 * part),
      );
    }
    for (var i = 0; i < 9; i++) {
      crystal(
        goal,
        i * 2 * math.pi / 9 * 4 + 0.3 + 0.4 * chance(i, 8),
        w * (2.6 + 3.4 * chance(i, 6)),
        w * 0.82,
      );
    }
    // Light that runs over it, and cold dust.
    for (var i = 0; i < 9; i++) {
      final age = (time * 0.6 + chance(i, 3)) % 1;
      final (place, side) = at(length * chance(i, 11));
      paintStar(
        canvas,
        place + side * w * 4 * (chance(i, 7) - 0.5) + Offset(0, w * 2 * age),
        w * 1.3 * math.sin(age * math.pi),
        _white,
      );
    }
  }

  /// Rolling clouds along the way, and a larger one at its end.
  List<(Offset, double)> _cloud({double pace = 0.5, double size = 1}) {
    final gap = w * 1.15;
    final gone = time * pace * 2;
    return [
      for (var i = (-gone).floor(); (i + gone) * gap < length; i++)
        if ((i + gone) * gap case final way when way > 0)
          if (at(way) case (final place, final side))
            (
              place +
                  side *
                      w *
                      3 *
                      (chance(i, 2) - 0.5) *
                      (0.45 + 0.8 * way / length),
              w *
                  size *
                  (0.75 + 1.25 * way / length) *
                  (0.6 + 0.8 * chance(i)) *
                  math.min(1, way / (w * 3)),
            ),
      for (var i = 0; i < 8; i++)
        (
          goal +
              Offset.fromDirection(
                i * math.pi / 4 + time * pace,
                w * (1.7 + 0.3 * math.sin(time * 2 + i * 2)) * size,
              ),
          w *
              size *
              (1.2 + 0.5 * chance(i, 9)) *
              math.min(1, length / (w * 12)),
        ),
      (goal, w * size * 1.7 * math.min(1, length / (w * 12))),
    ];
  }

  void _smoke(Color deep, Color body, Color light) {
    // Wisps that leave it.
    for (var i = 0; i < 9; i++) {
      final age = (time * 0.45 + chance(i, 1)) % 1;
      final (place, side) = at(length * chance(i, 4));
      canvas.drawCircle(
        place +
            side * w * (i.isEven ? 1 : -1) * (1 + age) -
            Offset(0, w * 5 * age),
        w * (0.7 + 1.3 * age),
        Paint()
          ..color = body.withValues(
            alpha: 0.55 * (1 - age) * math.min(1, age * 5),
          ),
      );
    }
    _puffs(_cloud(), (deep, body, light));
    // The curl in the cloud at the target.
    final curl = Path();
    for (var i = 0; i <= 30; i++) {
      final p =
          goal +
          Offset.fromDirection(time * 1.2 + i * 0.26, w * (0.25 + i * 0.062));
      i == 0 ? curl.moveTo(p.dx, p.dy) : curl.lineTo(p.dx, p.dy);
    }
    pen._stroke(curl, deep, w * 0.42);
  }

  void _sand(Color deep, Color body, Color light) {
    double wide(double part, int side) =>
        w *
        (0.3 + 1.1 * part) *
        (1 + 0.16 * math.sin(part * 40 - time * 9 + side));
    pen._fillBand(pen._band(length, wide, around: w * 0.3), _shade);
    pen._fillBand(pen._band(length, wide), body);
    pen._fillBand(pen._band(length, (p, s) => wide(p, s + 2) * 0.5), light);
    // A whirl of sand, as seen from the side of a storm.
    for (var i = 5; i >= 0; i--) {
      final r = w * (1.1 + i * 0.75);
      final path = Path()
        ..addArc(
          Rect.fromCircle(center: goal, radius: r),
          time * (5 - i * 0.5) + i * 1.9,
          4.3,
        );
      pen
        .._stroke(path, _shade, w * 1.15)
        .._stroke(path, i.isEven ? deep : body, w * 0.72);
    }
    // Grains in three tones, which wind around the way and then the target.
    for (final (tone, color, size) in [
      (0, _shade, 0.62),
      (0, body, 0.36),
      (1, _shade, 0.56),
      (1, light, 0.32),
      (2, deep, 0.4),
    ]) {
      final grains = <Offset>[];
      for (var i = tone; i < 480; i += 3) {
        final part = (chance(i) + time * (0.5 + 0.35 * chance(i, 1))) % 1.25;
        if (part < 1) {
          final (place, side) = at(length * part);
          grains.add(
            place +
                side *
                    w *
                    (1.0 + 2.1 * part) *
                    (0.5 + 0.6 * chance(i, 5)) *
                    math.sin(part * 16 - time * 5 + chance(i, 2) * 6.3),
          );
        } else {
          final late = (part - 1) * 4;
          grains.add(
            goal +
                Offset.fromDirection(
                  chance(i, 3) * 6.3 + time * 6,
                  w * (1 + 5 * late * chance(i, 4) + 2 * late),
                ),
          );
        }
      }
      canvas.drawPoints(
        PointMode.points,
        grains,
        Paint()
          ..color = color
          ..strokeCap = .round
          ..strokeWidth = w * size,
      );
    }
  }

  void _water(Color deep, Color body, Color light) {
    pen
      .._fillBand(
        _comet(1, wild: 0.12, pace: 6, around: w * 0.4, ball: 2.9, tail: 0.9),
        _shade,
      )
      .._fillBand(_comet(1, wild: 0.12, pace: 6, ball: 2.9, tail: 0.9), deep)
      .._fillBand(
        _comet(0.74, wild: 0.2, pace: 6, phase: 1, ball: 2.9, tail: 0.9),
        body,
      );
    // Lines of light that flow along.
    for (final (place, late) in const [(-0.45, 0.0), (0.15, 0.4), (0.5, 0.7)]) {
      for (var k = 0; k < 3; k++) {
        final start = (time * 0.7 + late + k / 3) % 1.15 - 0.15;
        final (a, b) = (
          math.max<double>(0, start),
          math.min(0.95, start + 0.16),
        );
        if (b <= a) continue;
        pen._fillBand([
          for (var i = 0; i <= 14; i++)
            if (a + (b - a) * i / 14 case final part)
              if (at(length * part) case (final here, final side))
                (
                  at: here + side * w * place * (0.5 + 1.6 * part),
                  side: side,
                  left: w * 0.2 * math.sin(math.pi * i / 14),
                  right: w * 0.2 * math.sin(math.pi * i / 14),
                ),
        ], light);
      }
    }
    // The wave breaks on the target.
    final small = math.min(1, length / (w * 12)).toDouble();
    canvas
      ..drawCircle(goal, w * 3.2 * small, Paint()..color = _shade)
      ..drawCircle(goal, w * 2.9 * small, Paint()..color = deep)
      ..drawCircle(goal, w * 2.2 * small, Paint()..color = body);
    for (final (r, start) in const [(1.3, 0.0), (0.6, 2.0)]) {
      canvas.drawArc(
        Rect.fromCircle(center: goal, radius: w * r * small),
        start + time * 5,
        3.6,
        false,
        Paint()
          ..color = light
          ..style = .stroke
          ..strokeCap = .round
          ..strokeWidth = w * 0.34,
      );
    }
    _puffs(
      [
        for (var i = 0; i < 11; i++)
          (
            goal +
                Offset.fromDirection(
                  i * 2 * math.pi / 11 + time * 0.8,
                  w * (3.0 + 0.4 * math.sin(time * 5 + i * 1.9)),
                ),
            w * (0.75 + 0.45 * chance(i)) * math.min(1, length / (w * 12)),
          ),
      ],
      (body, light, _white),
      line: 0.34,
    );
    for (var i = 0; i < 14; i++) {
      final lives = time * 1.2 + chance(i, 1);
      final (born, age) = (lives.floor(), lives - lives.floor());
      final (place, side) = i < 7
          ? (goal, Offset.fromDirection(chance(i, born) * 6.3))
          : at(length * chance(i, born));
      final drop =
          place +
          side * w * (i.isEven ? 1 : -1) * (1.5 + 3.6 * age) +
          Offset(0, w * (4 * age * age - 2.4 * age));
      final radius = w * 0.42 * (1 - age);
      canvas
        ..drawCircle(drop, radius + w * 0.16, Paint()..color = _shade)
        ..drawCircle(drop, radius, Paint()..color = light);
    }
  }

  void _darkness(Color deep, Color body, Color light) {
    final hole = w * 3.4 * math.min(1, length / (w * 14));
    final eye = at(pen.line.length).$1; // The end of the whirl.
    pen._shineAlong(
      deep,
      start: 0,
      end: length,
      across: (_, _) => (0, w * 3.6),
      strengthsAt: (way) =>
          (_, out) => 0.6 * math.pow(1 - math.min(1, out / (w * 3.6)), 2),
    );
    double wide(double part, int side, double phase) =>
        w *
        (0.35 + 0.95 * math.sin(math.pi * math.min(0.86, part))) *
        (1 + 0.36 * math.sin(part * 34 - time * 7 + side * 2 + phase));
    pen
      .._fillBand(
        pen._band(
          length,
          (p, s) => wide(p, s, 0),
          around: w * 0.42,
          steps: 110,
        ),
        deep,
      )
      .._fillBand(pen._band(length, (p, s) => wide(p, s, 0), steps: 110), body);
    // The hole at the target, with arms that turn into it.
    if (length > pen.line.length * 0.7) {
      for (var arm = 0; arm < 6; arm++) {
        final stops = <BandStop>[
          for (var i = 0; i <= 16; i++)
            if (i / 16 case final p)
              if (arm * math.pi / 3 - time * 2.6 + p * 2.1 case final angle)
                (
                  at:
                      eye +
                      Offset.fromDirection(angle, hole * (1.65 - 1.1 * p)),
                  side: Offset.fromDirection(angle),
                  left: w * 0.75 * p,
                  right: w * 0.75 * p,
                ),
        ];
        pen._fillBand(stops, arm.isEven ? deep : body);
      }
      canvas
        ..drawCircle(eye, hole * 0.86, Paint()..color = deep)
        ..drawCircle(eye, hole * 0.7, Paint()..color = body);
    }
    // Everything near is drawn in.
    for (var i = 0; i < 22; i++) {
      final age = (time * 0.7 + chance(i, 1)) % 1;
      final place =
          eye +
          Offset.fromDirection(
            chance(i, 2) * 6.3 - age * 3,
            hole * 0.7 + w * 7 * (1 - age) * (0.5 + chance(i, 3)),
          );
      canvas.drawCircle(
        place,
        w * 0.38 * math.sin(math.pi * age),
        Paint()..color = i.isEven ? light : deep,
      );
    }
  }

  void _poison(Color deep, Color body, Color light) {
    _drips(12, body, size: 0.55);
    pen
      .._fillBand(
        _comet(1, wild: 0.16, pace: 3.4, around: w * 0.4, ball: 3, tail: 0.75),
        _shade,
      )
      .._fillBand(_comet(1, wild: 0.16, pace: 3.4, ball: 3, tail: 0.75), deep)
      .._fillBand(
        _comet(0.76, wild: 0.2, pace: 3.4, phase: 1, ball: 3, tail: 0.75),
        body,
      );
    for (var i = 0; i < 22; i++) {
      final lives = time * 0.8 + chance(i, 1);
      final (born, age) = (lives.floor(), lives - lives.floor());
      final part = 0.1 + 0.9 * chance(i, born);
      final (place, side) = at(length * part);
      final radius =
          w *
          (0.25 + 0.6 * chance(i, born + 5)) *
          math.sin(math.pi * math.min(1, age * 1.1));
      final bubble =
          place +
          side * w * (0.6 + part) * (chance(i, born + 3) * 2 - 1) -
          Offset(0, w * 3 * age);
      if (radius <= 0) continue;
      canvas
        ..drawCircle(bubble, radius + w * 0.16, Paint()..color = deep)
        ..drawCircle(bubble, radius, Paint()..color = i.isEven ? light : body)
        ..drawCircle(
          bubble - Offset(radius * 0.3, radius * 0.35),
          radius * 0.28,
          Paint()..color = _white,
        );
    }
    // A skull would be too much: two dark eyes in the ball are enough.
    final (ball, side) = at(length - math.min(w * 3, length * 0.3));
    final look = forward(side);
    for (final sign in const [1.0, -1.0]) {
      canvas.drawCircle(
        ball + look * w * 0.5 + side * sign * w * 0.85,
        w * 0.5,
        Paint()..color = _shade,
      );
    }
  }
}
