part of 'attack_arrow.dart';

/// What is made, done, or played, and not an element.
extension on _PowerPen {
  void _rubber(Color deep, Color body, Color light) {
    final fist = math.min(w * 2.5, length * 0.25);
    final end = length - fist * 0.4;
    // The longer it is pulled, the thinner it gets in the middle.
    double half(double part, int _) =>
        w * (0.62 + 0.5 * math.pow((2 * part - 1).abs(), 2.4));
    pen
      .._fillBand(pen._band(end, half, around: w * 0.42), _shade)
      .._fillBand(pen._band(end, half), body)
      .._fillBand([
        for (final (:at, :side, :left, :right) in pen._band(end, half))
          (
            at: at + side * left * 0.35,
            side: side,
            left: left * 0.28,
            right: right * 0.28,
          ),
      ], light);
    // The sleeve.
    final cuff = math.min(length * 0.16, w * 5);
    pen
      .._fillBand(pen._band(cuff, (p, s) => w * 1.45, around: w * 0.42), _shade)
      .._fillBand(pen._band(cuff, (p, s) => w * 1.45), deep);
    // Lines of speed beside it.
    final speed = isStill ? 0.0 : math.exp(-2 * (time % 2.2));
    for (var i = 0; i < 6; i++) {
      final (from, to) = (
        length * (0.35 + 0.07 * i),
        length * (0.55 + 0.07 * i),
      );
      pen._fillBand([
        for (var k = 0; k <= 10; k++)
          if (at(from + (to - from) * k / 10) case (final here, final side))
            (
              at: here + side * w * (i.isEven ? 1 : -1) * (2.1 + i * 0.3),
              side: side,
              left: w * 0.13 * math.sin(math.pi * k / 10),
              right: w * 0.13 * math.sin(math.pi * k / 10),
            ),
      ], _white.withValues(alpha: 0.3 + 0.7 * speed));
    }
    // The fist.
    final (tip, side) = at(length);
    canvas
      ..save()
      ..translate(tip.dx, tip.dy)
      ..rotate(forward(side).direction)
      ..scale(fist * (1 + 0.12 * speed));
    RRect box(double l, double t, double r, double b, double round) =>
        RRect.fromLTRBR(l, t, r, b, Radius.circular(round));
    final parts = [
      box(-1.05, -0.95, 0.45, 0.95, 0.4),
      for (var i = 0; i < 4; i++)
        box(0, -1.02 + i * 0.51, 0.98, -0.5 + i * 0.51, 0.24),
    ];
    final thumb = box(-0.55, 0.1, 0.62, 0.72, 0.3);
    Paint line(double width) => Paint()
      ..color = _shade
      ..style = .stroke
      ..strokeWidth = width;
    for (final part in parts) {
      canvas.drawRRect(part, line(0.42));
    }
    for (final part in parts) {
      canvas
        ..drawRRect(part, Paint()..color = body)
        ..drawRRect(part, line(0.09));
    }
    canvas
      ..drawRRect(box(-1, -0.9, 0.2, 0.9, 0.4), Paint()..color = body)
      ..drawRRect(thumb.shift(const Offset(0, 0.1)), line(0.12))
      ..drawRRect(thumb.shift(const Offset(0, 0.1)), Paint()..color = body)
      ..drawRRect(box(-0.75, -0.78, -0.1, -0.55, 0.1), Paint()..color = light)
      ..restore();
    if (!isStill && time % 2.2 < 0.35) {
      canvas.drawCircle(
        goal,
        fist * (1.2 + 3 * (time % 2.2)),
        Paint()
          ..color = _white.withValues(alpha: 1 - (time % 2.2) / 0.35)
          ..style = .stroke
          ..strokeWidth = w * 0.6,
      );
    }
  }

  void _strings(Color deep, Color body, Color light) {
    for (var k = -2; k <= 2; k++) {
      // Out of one hand, wide apart, and into the target from all sides.
      List<BandStop> thread(double half) => [
        for (var i = 0; i <= 50; i++)
          if (i / 50 case final part)
            if (at(length * part) case (final here, final side))
              (
                at:
                    here +
                    side *
                        w *
                        k.toDouble() *
                        (1.9 * math.sin(math.pi * math.pow(part, 0.8)) +
                            1.15 * part * part) +
                    side *
                        w *
                        0.3 *
                        math.sin(part * 25 + k) *
                        math.sin(time * 26 + k * 2) *
                        math.sin(math.pi * part) *
                        math.exp(-2 * ((time + k * 0.3) % 2)),
                side: side,
                left: half,
                right: half,
              ),
      ];
      pen
        .._fillBand(thread(w * 0.62), deep.withValues(alpha: 0.35))
        .._fillBand(thread(w * 0.42), _shade)
        .._fillBand(thread(w * 0.24), body);
      final stops = thread(0);
      final last = stops.last.at;
      final angle = (last - stops[46].at).direction;
      _outlined(
        _shape(last, angle, w * 1.15, const [
          (1.9, 0),
          (-0.9, 0.62),
          (-0.4, 0),
          (-0.9, -0.62),
        ]),
        k == 0 ? deep : body,
      );
      // A gleam that runs along it.
      final gleam = (time * 0.9 + k * 0.23) % 1.4;
      if (gleam < 1) {
        paintStar(canvas, stops[(gleam * 50).floor()].at, w * 2, _white);
      }
    }
  }

  /// A blade of air, open to the back.
  Path _crescent(Offset at, double angle, double size, double thin) {
    final (d, n) = (
      Offset.fromDirection(angle) * size,
      Offset.fromDirection(angle + math.pi / 2) * size,
    );
    final (a, b) = (at + n - d * 0.55, at - n - d * 0.55);
    final (out, back) = (at + d * 1.1, at + d * (1.1 - thin));
    return Path()
      ..moveTo(a.dx, a.dy)
      ..quadraticBezierTo(out.dx, out.dy, b.dx, b.dy)
      ..quadraticBezierTo(back.dx, back.dy, a.dx, a.dy)
      ..close();
  }

  void _slash(Color deep, Color body, Color light) {
    void blade(Offset place, double angle, double size, double alpha) {
      for (final (color, extra) in [
        (deep.withValues(alpha: 0.4 * alpha), 2.4),
        (_shade.withValues(alpha: alpha), 1.0),
        (deep.withValues(alpha: alpha), 0.35),
      ]) {
        pen._stroke(_crescent(place, angle, size, 0.8), color, w * extra);
      }
      pen
        .._fill(
          _crescent(place, angle, size, 0.8),
          body.withValues(alpha: alpha),
        )
        .._fill(
          _crescent(
            place + Offset.fromDirection(angle, size * 0.06),
            angle,
            size * 0.86,
            0.34,
          ),
          light.withValues(alpha: alpha),
        );
    }

    // The trace that they leave.
    pen._fillBand(
      pen._band(length, (part, _) => w * 2.6 * part * part),
      deep.withValues(alpha: 0.28),
    );
    for (final k in const [-0.8, 0.0, 0.8]) {
      pen._fillBand([
        for (var i = 0; i <= 40; i++)
          if (at(length * i / 40) case (final here, final side))
            (
              at: here + side * w * k * (0.6 + 2.2 * i / 40),
              side: side,
              left: w * 0.16 * i / 40,
              right: w * 0.16 * i / 40,
            ),
      ], light.withValues(alpha: 0.75));
    }
    final flying =
        pen.time == null
              ? [0.3, 0.55, 0.78]
              : [for (var i = 0; i < 3; i++) (time * 1.25 + i / 3) % 1]
          ..sort();
    for (final part in flying) {
      final (place, side) = at(length * part * 0.93);
      blade(
        place,
        forward(side).direction,
        w * (2.1 + 3.0 * part),
        math.min(1, part * 5),
      );
    }
    // Two cuts through the target.
    final flash = 1 + 0.25 * math.exp(-6 * ((time * 1.25) % (1 / 3)) * 3);
    for (final (turn, long) in const [(-0.85, 5.6), (0.75, 4.8)]) {
      List<(double, double)> cut(double wide) => [
        (-long * flash, 0),
        (0, -wide),
        (long * flash, 0),
        (0, wide),
      ];
      final (_, side) = at(length);
      final angle = forward(side).direction + turn;
      _outlined(_shape(goal, angle, w, cut(0.72)), body, line: 0.8);
      pen._fill(_shape(goal, angle, w * 0.88, cut(0.32)), light);
    }
  }

  void _aura(Color deep, Color body, Color light) {
    final path = [_bent()];
    final forks = _forks(12, 1.7, 9);
    final turn = (time * 9).floor();
    // A dark wave that spreads from the target.
    for (var i = 0; i < 2; i++) {
      final age = (time * 0.9 + i / 2) % 1;
      canvas.drawCircle(
        goal,
        w * (2 + 7 * age),
        Paint()
          ..color = deep.withValues(alpha: 0.75 * (1 - age))
          ..style = .stroke
          ..strokeWidth = w * 1.1 * (1 - age),
      );
    }
    final star = _burst(goal, w * 4.4, 11, turn % 9, 0.42);
    for (final (color, wide, thin) in [
      (deep.withValues(alpha: 0.25), 5.0, 2.8),
      (light, 2.7, 1.45),
      (deep, 2.2, 1.05),
      (body, 1.25, 0.5),
    ]) {
      _sharp(forks, color, w * thin);
      _sharp(path, color, w * wide);
      pen._stroke(star, color, w * (wide - 1.2).clamp(0.05, 9));
    }
    pen._fill(star, body);
    _sharp(_forks(5, 0.9, 13), _white, w * 0.2);
  }

  void _quake(Color deep, Color body, Color light) {
    final beat = isStill ? 0.3 : (time * 1.1) % 1;
    final shake =
        Offset(math.sin(time * 71) * w * 0.3, math.cos(time * 57) * w * 0.3) *
        math.exp(-5 * beat);
    canvas
      ..save()
      ..translate(shake.dx, shake.dy);
    // The blow goes through the air, which breaks around it like glass.
    double half(double part, int _) => w * (0.5 + 2.1 * part);
    final ball = w * 5.6 * math.min(1, length / (w * 14));
    pen
      .._fillBand(
        pen._band(length, half, around: w * 0.4),
        deep.withValues(alpha: 0.35),
      )
      .._fillBand(pen._band(length, half), body.withValues(alpha: 0.38));
    canvas
      ..drawCircle(
        goal,
        ball + w * 0.4,
        Paint()..color = deep.withValues(alpha: 0.35),
      )
      ..drawCircle(goal, ball, Paint()..color = body.withValues(alpha: 0.42));

    /// A crack that gets thinner and thinner.
    void crack(Offset from, double angle, double long, double thick, int seed) {
      const joints = 5;
      final places = [from];
      for (var k = 0; k < joints; k++) {
        final turn = angle + (chance(seed, k + 3) - 0.5) * 1.5;
        places.add(places.last + Offset.fromDirection(turn, long / joints));
      }
      Path shape(double extra) {
        final left = <Offset>[];
        final right = <Offset>[];
        for (final (k, place) in places.indexed) {
          final n = Offset.fromDirection(
            angle + math.pi / 2,
            thick * (1 - k / joints) + extra,
          );
          left.add(place + n);
          right.add(place - n);
        }
        return Path()..addPolygon([...left, ...right.reversed], true);
      }

      pen
        .._fill(shape(w * 0.24), _shade)
        .._fill(shape(0), body);
      if (thick > w * 0.3) {
        crack(places[2], angle + 0.8, long * 0.5, thick * 0.5, seed + 50);
        crack(places[3], angle - 0.7, long * 0.4, thick * 0.4, seed + 90);
      }
    }

    final count = (length / (w * 5)).floor();
    for (var i = 1; i < count; i++) {
      final part = i / count;
      final (place, side) = at(length * part);
      final ahead = forward(side).direction;
      crack(
        place,
        ahead + (i.isEven ? 0.75 : -0.75),
        w * (3 + 4.5 * part),
        w * (0.2 + 0.3 * part),
        i,
      );
    }
    for (var i = 0; i < 9; i++) {
      crack(
        goal,
        i * 2 * math.pi / 9 + 0.5 * chance(i),
        ball * (0.95 + 0.7 * chance(i, 2)),
        w * 0.5,
        i + 20,
      );
    }
    canvas
      ..drawCircle(goal, w * 1.1, Paint()..color = body)
      ..restore();
    for (final late in const [0.0, 0.18]) {
      final age = beat - late;
      if (age < 0) continue;
      canvas.drawCircle(
        goal,
        w * (3 + 10 * age),
        Paint()
          ..color = body.withValues(alpha: 0.9 * (1 - age))
          ..style = .stroke
          ..strokeWidth = w * 1.3 * (1 - age),
      );
    }
  }

  void _metal(Color deep, Color body, Color light) {
    const shapes = [
      // A nail, a plate, a nut, a blade.
      [
        (-1.5, -0.45),
        (-1.15, -0.45),
        (-1.15, -0.16),
        (1.0, -0.16),
        (1.6, 0.0),
        (1.0, 0.16),
        (-1.15, 0.16),
        (-1.15, 0.45),
        (-1.5, 0.45),
      ],
      [(-0.9, -0.8), (0.7, -0.95), (1.0, 0.6), (-0.6, 0.9)],
      [
        (-1.0, 0.0),
        (-0.5, -0.87),
        (0.5, -0.87),
        (1.0, 0.0),
        (0.5, 0.87),
        (-0.5, 0.87),
      ],
      [(-1.3, -0.3), (0.6, -0.55), (1.7, 0.1), (-1.3, 0.35)],
    ];
    void scrap(Offset place, double turn, double size, int kind) {
      final path = _shape(place, turn, size, shapes[kind % 4]);
      _outlined(path, kind % 3 == 0 ? deep : body, line: 0.6);
      pen._fill(
        _shape(
          place - Offset(size * 0.12, size * 0.16),
          turn,
          size * 0.55,
          shapes[kind % 4],
        ),
        kind % 3 == 0 ? body : light,
      );
      if (kind % 4 == 2) {
        canvas.drawCircle(place, size * 0.36, Paint()..color = _shade);
      }
    }

    // The field that holds it.
    final sparks = _forks(7, 1.5, 10);
    // Red while it has its own colors, which are those of iron.
    final hum = pen._body;
    _sharp(sparks, hum.withValues(alpha: 0.4), w * 1.1);
    _sharp(sparks, Color.lerp(hum, _white, 0.6)!, w * 0.32);
    final gap = w * 1.35;
    final gone = time * 1.3;
    for (var i = (-gone).floor(); (i + gone) * gap < length - w * 2; i++) {
      final way = (i + gone) * gap;
      if (way < 0) continue;
      final part = way / length;
      final (place, side) = at(way);
      scrap(
        place +
            side * w * (0.5 + 2.1 * part) * (chance(i, 1) * 2 - 1) +
            Offset(math.sin(time * 31 + i), math.cos(time * 27 + i * 2)) *
                w *
                0.12,
        chance(i, 2) * 6.3 + time * (chance(i, 3) - 0.5) * 3,
        w * (0.55 + 0.75 * part) * math.min(1, way / (w * 3)),
        (chance(i, 4) * 12).floor(),
      );
    }
    // It packs together on the target.
    for (var i = 0; i < 13; i++) {
      final press = 1 + 0.12 * math.sin(time * 6);
      scrap(
        goal +
            Offset.fromDirection(
              i * 2.4 + time * 0.5,
              w * 0.8 * math.sqrt(i) * press,
            ),
        i * 1.9 + time * 0.5,
        w * 1.15,
        i,
      );
    }
  }

  void _room(Color deep, Color body, Color light) {
    final r =
        w *
        6.4 *
        Curves.easeOutBack.transform((length / pen.line.length).clamp(0, 1));
    final ball = Rect.fromCircle(center: goal, radius: r);
    canvas.drawCircle(goal, r, Paint()..color = body.withValues(alpha: 0.24));
    // The lines of a ball that turns.
    for (var i = 0; i < 5; i++) {
      final turn = (i / 5 + time * 0.22) % 1;
      canvas.drawOval(
        Rect.fromCenter(
          center: goal,
          width: 2 * r * math.cos(math.pi * turn).abs(),
          height: 2 * r,
        ),
        Paint()
          ..color = light.withValues(alpha: 0.6)
          ..style = .stroke
          ..strokeWidth = w * 0.24,
      );
    }
    for (final (color, wide) in [(_shade, 1.25), (body, 0.75), (light, 0.25)]) {
      canvas.drawArc(
        ball,
        0,
        2 * math.pi,
        false,
        Paint()
          ..color = color
          ..style = .stroke
          ..strokeWidth = w * wide,
      );
    }
    // A cut as clean as with a ruler, and the knife that makes it.
    double half(double part, int _) => w * 0.55 * part;
    pen
      .._fillBand(pen._band(length, half, around: w * 0.36), _shade)
      .._fillBand(pen._band(length, half), body)
      .._fillBand(pen._band(length, (p, s) => half(p, s) * 0.4), _white);
    final flight = isStill ? 1.0 : (time * 0.75) % 1.35;
    final (place, side) = at(length * math.min(1, flight));
    final turn = forward(side).direction;
    _outlined(
      _shape(place, turn, w * 1.15, const [
        (3.2, 0.5),
        (1.4, -0.75),
        (-0.6, -0.6),
        (-0.6, 0.5),
      ]),
      light,
      line: 0.8,
    );
    _outlined(
      _shape(place, turn, w * 1.15, const [
        (-0.6, -0.42),
        (-4.0, -0.42),
        (-4.4, 0.0),
        (-4.0, 0.42),
        (-0.6, 0.42),
      ]),
      deep,
      line: 0.8,
    );
    if (flight > 1) {
      final flash = (flight - 1) / 0.35;
      for (final angle in const [-0.6, 0.9]) {
        final long = r * 1.05 / w;
        pen._fill(
          _shape(goal, turn + angle, w, [
            (-long, 0),
            (0, -0.5 * (1 - flash)),
            (long, 0),
            (0, 0.5 * (1 - flash)),
          ]),
          _white,
        );
      }
    }
  }

  void _petals(Color deep, Color body, Color light) {
    Path petal(Offset place, double turn, double size) {
      final (d, n) = (
        Offset.fromDirection(turn) * size,
        Offset.fromDirection(turn + math.pi / 2) * size,
      );
      final (foot, l, r) = (
        place - d,
        place + d * 0.9 + n * 0.42,
        place + d * 0.9 - n * 0.42,
      );
      final (cl, cr, dip) = (
        place + n * 1.05,
        place - n * 1.05,
        place + d * 0.62,
      );
      return Path()
        ..moveTo(foot.dx, foot.dy)
        ..quadraticBezierTo(cl.dx, cl.dy, l.dx, l.dy)
        ..lineTo(dip.dx, dip.dy)
        ..lineTo(r.dx, r.dy)
        ..quadraticBezierTo(cr.dx, cr.dy, foot.dx, foot.dy)
        ..close();
    }

    pen
      .._fillBand(pen._band(length, (p, _) => w * 0.3, around: w * 0.3), _shade)
      .._fillBand(pen._band(length, (p, _) => w * 0.3), deep);
    for (var i = 0; i < 46; i++) {
      final part = (chance(i) + time * (0.28 + 0.12 * chance(i, 1))) % 1;
      final (place, side) = at(length * part);
      final wind = part * 14 - time * 3 + chance(i, 2) * 6.3;
      final here =
          place +
          side *
              w *
              (0.8 + 2.2 * part) *
              math.sin(wind) *
              (0.5 + 0.6 * chance(i, 3));
      final path = petal(
        here,
        wind * 0.8 + i,
        w * (0.75 + 0.6 * part) * math.min(1, part * 8),
      );
      _outlined(
        path,
        i % 3 == 0
            ? light
            : i % 3 == 1
            ? body
            : deep,
        line: 0.42,
      );
    }
    for (final (count, reach, size, color) in [
      (6, 2.3, 1.9, body),
      (6, 1.35, 1.3, light),
    ]) {
      for (var i = 0; i < count; i++) {
        final angle = i * 2 * math.pi / count + time * 0.7 + reach;
        _outlined(
          petal(goal + Offset.fromDirection(angle, w * reach), angle, w * size),
          color,
          line: 0.5,
        );
      }
    }
    canvas
      ..drawCircle(goal, w * 0.95, Paint()..color = _shade)
      ..drawCircle(goal, w * 0.68, Paint()..color = const Color(0xFFFFD23C));
  }

  Path _heart(Offset at, double size, double turn) {
    final (c, s) = (math.cos(turn) * size, math.sin(turn) * size);
    Offset p(double x, double y) => at + Offset(x * c - y * s, x * s + y * c);
    final path = Path();
    void to(Offset a, Offset b, Offset end) =>
        path.cubicTo(a.dx, a.dy, b.dx, b.dy, end.dx, end.dy);
    final top = p(0, -0.4);
    path.moveTo(top.dx, top.dy);
    to(p(0.25, -1.1), p(1.15, -1), p(1.1, -0.25));
    to(p(1.05, 0.35), p(0.4, 0.7), p(0, 1.1));
    to(p(-0.4, 0.7), p(-1.05, 0.35), p(-1.1, -0.25));
    to(p(-1.15, -1), p(-0.25, -1.1), top);
    return path..close();
  }

  void _hearts(Color deep, Color body, Color light) {
    pen
      .._fillBand(
        pen._band(length, (p, _) => w * 0.34, around: w * 0.32),
        _shade,
      )
      .._fillBand(pen._band(length, (p, _) => w * 0.34), light);
    final gap = w * 3.6;
    final gone = time * 0.8;
    void heart(Offset place, double size, double turn, Color color) {
      final path = _heart(place, size, turn);
      pen
        .._stroke(path, _shade, w * 1.05)
        .._stroke(path, _white, w * 0.5)
        .._fill(path, color);
      canvas.drawCircle(
        place + Offset(-size * 0.5, -size * 0.45),
        size * 0.17,
        Paint()..color = _white,
      );
    }

    for (var i = (-gone).floor(); (i + gone) * gap < length - w * 5; i++) {
      final way = (i + gone) * gap;
      if (way < 0) continue;
      heart(
        at(way).$1,
        w * (0.9 + 0.9 * way / length) * math.min(1, way / (w * 3)),
        0.3 * math.sin(time * 3 + i * 2),
        i.isEven ? body : deep,
      );
    }
    final beat = 1 + 0.13 * math.pow(math.sin(time * 4).abs(), 6).toDouble();
    for (var i = 0; i < 8; i++) {
      final age = (time * 0.7 + chance(i, 1)) % 1;
      pen._fill(
        _heart(
          goal + Offset(w * 9 * (chance(i, 2) - 0.5), w * (1 - 7 * age)),
          w * 0.75 * math.sin(math.pi * age),
          chance(i, 3) - 0.5,
        ),
        i.isEven ? light : body,
      );
    }
    heart(goal, w * 3 * beat * math.min(1, length / (w * 12)), 0, body);
  }

  void _music(Color deep, Color body, Color light) {
    for (final (color, half) in [(_shade, 0.4), (body, 0.17)]) {
      for (var k = -2; k <= 2; k++) {
        pen._fillBand([
          for (var i = 0; i <= 60; i++)
            if (i / 60 case final part)
              if (at(length * part) case (final here, final side))
                (
                  at:
                      here +
                      side *
                          w *
                          k.toDouble() *
                          1.05 *
                          math.sin(math.pi * (0.1 + 0.55 * part)),
                  side: side,
                  left: w * half,
                  right: w * half,
                ),
        ], color);
      }
    }
    void note(Offset place, double size, bool isPair, Color color) {
      final path = Path();
      void head(double x) => path.addOval(
        Rect.fromCenter(
          center: place + Offset(x * size, size * 0.9),
          width: size * 1.15,
          height: size * 0.85,
        ),
      );
      void bar(double l, double t, double r, double b) => path.addRect(
        Rect.fromLTRB(
          place.dx + l * size,
          place.dy + t * size,
          place.dx + r * size,
          place.dy + b * size,
        ),
      );
      if (isPair) {
        head(-0.8);
        head(0.75);
        bar(-0.48, -1.3, -0.24, 0.9);
        bar(1.07, -1.3, 1.31, 0.9);
        bar(-0.48, -1.4, 1.31, -0.85);
      } else {
        head(0);
        bar(0.34, -1.3, 0.58, 0.9);
        path.addPolygon([
          place + const Offset(0.5, -1.35) * size,
          place + const Offset(1.3, -0.5) * size,
          place + const Offset(1.1, 0) * size,
          place + const Offset(0.5, -0.65) * size,
        ], true);
      }
      pen
        .._stroke(path, _shade, w * 0.95)
        .._stroke(path, _white, w * 0.4)
        .._fill(path, color);
    }

    final gap = w * 4.2;
    final gone = time * 0.75;
    for (var i = (-gone).floor(); (i + gone) * gap < length - w * 5; i++) {
      final way = (i + gone) * gap;
      if (way < 0) continue;
      final (place, side) = at(way);
      note(
        place +
            side * w * 2.4 * (chance(i, 1) - 0.5) -
            Offset(0, w * 0.6 * math.sin(time * 6 + i).abs()),
        w * 1.15 * math.min(1, way / (w * 3)),
        i.isEven,
        deep,
      );
    }
    for (var i = 0; i < 3; i++) {
      final age = (time * 0.8 + i / 3) % 1;
      canvas.drawCircle(
        goal,
        w * (2.4 + 5 * age),
        Paint()
          ..color = light.withValues(alpha: 1 - age)
          ..style = .stroke
          ..strokeWidth = w * 0.55,
      );
    }
    canvas
      ..drawCircle(goal, w * 3.1, Paint()..color = _shade)
      ..drawCircle(goal, w * 2.7, Paint()..color = deep);
    note(
      goal - Offset(w * 0.3, 0),
      w * 1.35 * (1 + 0.1 * math.sin(time * 6)),
      true,
      _shade,
    );
  }
}
