part of 'attack_arrow.dart';

/// Draws one arrow, once.
///
/// Every style is made of shapes in one color, with a dark edge around them so
/// that they are clear on any picture. There are no gradients: one along a line
/// that goes straight up has no width to be laid over, and the arrow was gone.
class _ArrowPen({
  required final Canvas canvas,
  required final PathMetric line,

  /// How much of [line] is there.
  required final double length,

  /// What all sizes are a multiple of.
  required final double thick,

  /// Seconds, or `null` while it stands still.
  required final double? time,
  required final bool isSure,
  required final ArrowColor color,
}) {
  static const _white = Color(0xFFFFFFFF);
  static const _shade = Color(0xFF14060A);

  Color get _body => color.body;
  Color get _light => color.light;

  /// [_body] closer to [other], the more the higher [part] is.
  Color _mix(Color other, double part) => Color.lerp(_body, other, part)!;

  void draw(ArrowStyle style) => switch (style) {
    .map => _drawMap(),
    .ray => _drawRay(),
    .fire => _drawFire(),
    .chevrons => _drawChevrons(),
    .brush => _drawBrush(),
  };

  /// The place after [way], and the direction to its side.
  (Offset, Offset) _at(double way) {
    final Tangent(:position, :vector) = line.getTangentForOffset(
      way.clamp(0, line.length),
    )!;
    return (position, Offset(-vector.dy, vector.dx));
  }

  /// A band along the line up to [end]. [half] is how far it reaches to one
  /// side, 1 or -1, after a part of the way.
  Path _band(
    double end,
    double Function(double part, int side) half, {
    double start = 0,
    int steps = 60,
  }) {
    final left = <Offset>[];
    final right = <Offset>[];
    for (var i = 0; i <= steps; i++) {
      final part = i / steps;
      final (here, side) = _at(start + (end - start) * part);
      left.add(here + side * half(part, 1));
      right.add(here - side * half(part, -1));
    }
    return Path()..addPolygon([...left, ...right.reversed], true);
  }

  /// How long the tip is if it should be [wanted] times as long as the line is
  /// thick. A short arrow has a smaller one.
  double _headOf(double wanted) => math.min(thick * wanted, length * 0.7);

  /// The tip, [head] long, and [spread] times that wide to each side. With a
  /// smaller [scale] it fits into the same one.
  Path _tip(double head, double spread, [double scale = 1]) {
    final (tip, _) = _at(length);
    final (foot, _) = _at(length - head);
    final along = (tip - foot) / math.max((tip - foot).distance, 0.001);
    final across = Offset(-along.dy, along.dx);
    final middle = tip - along * head * 0.55;
    Offset at(double back, double out) =>
        middle +
        (tip - along * head * back + across * head * out - middle) * scale;
    final (point, notch) = (at(0, 0), at(0.7, 0));
    final (left, right) = (at(1, spread), at(1, -spread));
    final (inLeft, inRight) = (
      at(0.45, spread * 0.36),
      at(0.45, -spread * 0.36),
    );
    return Path()
      ..moveTo(point.dx, point.dy)
      ..quadraticBezierTo(inLeft.dx, inLeft.dy, left.dx, left.dy)
      ..lineTo(notch.dx, notch.dy)
      ..lineTo(right.dx, right.dy)
      ..quadraticBezierTo(inRight.dx, inRight.dy, point.dx, point.dy)
      ..close();
  }

  void _fill(Path path, Color color) =>
      canvas.drawPath(path, Paint()..color = color);

  void _stroke(Path path, Color color, double width) => canvas.drawPath(
    path,
    Paint()
      ..color = color
      ..style = .stroke
      ..strokeWidth = width
      ..strokeCap = .round
      ..strokeJoin = .round,
  );

  /// Light around [path], up to [reach] away.
  void _glow(Path path, Color color, double reach, double alpha) {
    for (var i = 1; i <= 8; i++) {
      final part = i / 8;
      _stroke(
        path,
        color.withValues(alpha: alpha * (1.6 - 1.3 * part)),
        reach * 2 * part,
      );
    }
  }

  /// Sparks that fly off, up to [reach], or that rise as from a fire.
  void _sparks(int count, double reach, {bool rises = false}) {
    final time = this.time;
    if (time == null) return;
    for (var i = 0; i < count; i++) {
      final lives = time / (0.7 + 0.7 * sparkChance(i, 0)) + sparkChance(i, 1);
      final born = lives.floor();
      final age = lives - born;
      final chance = sparkChance(i, born + 3);
      final (start, side) = _at(
        length * (0.1 + 0.9 * sparkChance(i, born + 2)),
      );
      final strength = math.sin(math.sqrt(age) * math.pi);
      final away = thick * (0.6 + reach * (0.4 + chance) * age);
      final place =
          start +
          side * (i.isEven ? away : -away) -
          Offset(0, rises ? thick * 3 * age : 0);
      final radius = thick * (0.16 + 0.16 * chance) * strength;
      final color = Color.lerp(_light, _white, chance * 0.5)!;
      if (i % 3 == 0 && !rises) {
        paintStar(
          canvas,
          place,
          radius * 3.4,
          color.withValues(alpha: strength),
        );
      } else {
        canvas
          ..drawCircle(
            place,
            radius * 2,
            Paint()..color = _body.withValues(alpha: 0.4 * strength),
          )
          ..drawCircle(place, radius, Paint()..color = color);
      }
    }
  }

  /// The way on a treasure map: dashes that walk to a cross. Until there is a
  /// target, they have a tip.
  void _drawMap() {
    final time = this.time;
    final reach = thick * 1.9;
    final end = length - (isSure ? reach * 1.5 : thick * 2.2);
    final gap = thick * 3.4;
    final shift = time == null ? 0.0 : (time * 0.9) % 1 * gap;
    final dashes = Path();
    for (var way = shift - gap; way < end; way += gap) {
      final double start = math.max(0, way);
      final stop = math.min(end, way + gap * 0.5);
      if (stop > start) dashes.addPath(line.extractPath(start, stop), .zero);
    }
    final (goal, _) = _at(length);
    final cross = Path();
    if (isSure) {
      final size = reach * (time == null ? 1 : 1 + 0.08 * math.sin(time * 6));
      Offset at(double x, double y) => goal + Offset(x, y) * size;
      // Drawn by hand.
      for (final (start, middle, end) in [
        (at(-1, -0.95), at(0.1, -0.1), at(1, 1.05)),
        (at(0.95, -1), at(-0.1, 0), at(-1.05, 0.95)),
      ]) {
        cross
          ..moveTo(start.dx, start.dy)
          ..quadraticBezierTo(middle.dx, middle.dy, end.dx, end.dy);
      }
    }
    _glow(dashes, _body, thick * 1.8, 0.1);
    _glow(cross, _body, thick * 2.4, 0.12);
    final tip = isSure ? null : _tip(_headOf(4), 0.6);
    for (final (color, extra) in [
      (_shade, 1.0),
      (_white, 0.55),
      (color == .red ? const Color(0xFFE3142A) : _body, 0.0),
    ]) {
      _stroke(dashes, color, thick * (0.85 + extra));
      _stroke(cross, color, thick * (1.15 + extra));
      if (tip != null) {
        _stroke(tip, color, thick * (0.05 + extra));
        _fill(tip, color);
      }
    }
    if (isSure && time != null) {
      final part = (time * 1.1) % 1;
      canvas.drawCircle(
        goal,
        reach * (1.3 + 1.5 * part),
        Paint()
          ..color = _white.withValues(alpha: 1 - part)
          ..style = .stroke
          ..strokeWidth = thick * 0.45,
      );
    }
  }

  /// A bold ray of light, with stars that run along it.
  void _drawRay() {
    final head = _headOf(4.6);
    double half(double part, int _) => thick * (0.2 + 0.5 * part);
    final shape = Path.combine(
      .union,
      _band(length - head * 0.6, half),
      _tip(head, 0.6),
    );
    _glow(shape, _body, thick * 2.4, 0.13);
    _stroke(shape, _shade, thick * 0.95);
    _stroke(shape, _light, thick * 0.42);
    _fill(shape, _body);
    _fill(
      _band(length - head * 0.5, (part, side) => half(part, side) * 0.42),
      _white,
    );
    _fill(_tip(head, 0.6, 0.5), _white);
    if (time case final time?) {
      for (var i = 0; i < 3; i++) {
        final part = (time * 0.8 + i / 3) % 1;
        final (place, _) = _at((length - head * 0.5) * part);
        paintStar(
          canvas,
          place,
          thick * 2.2 * math.sin(part * math.pi),
          _white,
        );
      }
    }
    _sparks(12, 2.6);
  }

  /// Flames, from dark ones at the edge to bright ones in the middle.
  void _drawFire() {
    final time = this.time ?? 0;
    final head = _headOf(5);
    Path flame(double scale, double phase, double wild) =>
        _band(length - head * 0.55, steps: 90, (part, side) {
          final x = part * length / thick;
          final lick =
              math.sin(x * 0.75 - time * 11 + side * 1.7 + phase) +
              0.6 * math.sin(x * 1.55 - time * 17 + side * 2.9 + phase * 2);
          return math.max(
            thick * 0.05,
            thick *
                scale *
                (0.25 + math.sin(math.pi * (0.12 + part * 0.62))) *
                (1 + wild * lick * (0.35 + 0.65 * (1 - part))),
          );
        });
    final (outer, middle, inner, core) = switch (color) {
      .red => const (
        Color(0xFFD01212),
        Color(0xFFFF5A14),
        Color(0xFFFFB52E),
        Color(0xFFFFF3C4),
      ),
      .gold => const (
        Color(0xFFC76A08),
        Color(0xFFFFA41C),
        Color(0xFFFFD65A),
        Color(0xFFFFFBE0),
      ),
      _ => (
        _mix(_shade, 0.2),
        _body,
        _mix(_light, 0.6),
        Color.lerp(_light, _white, 0.6)!,
      ),
    };
    final whole = Path.combine(.union, flame(1, 0, 0.34), _tip(head, 0.62));
    _glow(whole, middle, thick * 2.6, 0.12);
    _stroke(whole, _shade, thick * 0.7);
    _fill(whole, outer);
    for (final (color, scale, tip, phase) in [
      (middle, 0.72, 0.78, 1.3),
      (inner, 0.44, 0.54, 2.3),
      (core, 0.2, 0.3, 3.3),
    ]) {
      _fill(flame(scale, phase, 0.3), color);
      _fill(_tip(head, 0.62, tip), color);
    }
    _sparks(16, 1.6, rises: true);
  }

  /// Chevrons that run to the target.
  void _drawChevrons() {
    final gap = thick * 2.7;
    final head = _headOf(4.6);
    final marks = <({Path path, double size, double alpha})>[];
    final first = switch (time) {
      final time? => (time * 1.6) % 1 * gap,
      null => 0.0,
    };
    for (var way = first; way < length - head * 0.75; way += gap) {
      final part = way / length;
      final size = thick * (0.75 + 0.75 * part);
      final (here, side) = _at(way);
      final along = Offset(side.dy, -side.dx);
      marks.add((
        path: Path()
          ..addPolygon([
            here - along * size * 0.9 + side * size * 1.15,
            here + along * size * 0.35,
            here - along * size * 0.9 - side * size * 1.15,
          ], false),
        size: size,
        alpha: math.min(1, part * 7), // They appear on the attacker.
      ));
    }
    final tip = _tip(head, 0.68);
    _glow(tip, _body, thick * 2, 0.13);
    for (final (color, extra) in [
      (_body.withValues(alpha: 0.3), 1.7),
      (_shade, 0.85),
      (_white, 0.45),
      (_body, 0.0),
    ]) {
      for (final (:path, :size, :alpha) in marks) {
        _stroke(
          path,
          color.withValues(alpha: color.a * alpha),
          size * 0.55 + thick * extra,
        );
      }
      _stroke(tip, color, thick * (extra + 0.05));
      _fill(tip, color);
    }
    _fill(_tip(head, 0.68, 0.45), _light);
  }

  /// One stroke of a wide brush, with a light that runs over the wet paint.
  void _drawBrush() {
    final head = _headOf(5.6);
    double half(double part) => thick * (0.12 + 1.05 * math.pow(part, 0.8));
    double rough(double part, int side) =>
        0.05 * math.sin(part * 47 + side * 2 + 1) +
        0.035 * math.sin(part * 119 + side * 5 + 1);
    final shape = Path.combine(
      .union,
      _band(
        length - head * 0.62,
        steps: 110,
        (part, side) => half(part) * (1 + rough(part, side)),
      ),
      _tip(head, 0.6),
    );
    _stroke(
      shape.shift(Offset(thick * 0.45, thick * 0.55)),
      _shade.withValues(alpha: 0.55),
      thick * 0.9,
    );
    _stroke(shape, _shade, thick * 1.25);
    _stroke(shape, _white, thick * 0.7);
    _fill(shape, color == .red ? const Color(0xFFD90F24) : _body);
    // The hairs of the brush.
    final dark = Color.lerp(
      switch (color) {
        .red => const Color(0xFFE0102E),
        .gold => const Color(0xFFE08A1E),
        _ => _mix(_shade, 0.15),
      },
      _shade,
      0.45,
    )!;
    for (final (color, width, start, place) in [
      (dark, 0.2, 0.12, -0.62),
      (_light, 0.13, 0.38, -0.25),
      (dark, 0.2, 0.25, 0.2),
      (_light, 0.13, 0.12, 0.55),
    ]) {
      _stroke(
        Path()..addPolygon([
          for (var i = 0; i <= 40; i++)
            if (start + (0.93 - start) * i / 40 case final part)
              if (_at(part * (length - head * 0.55)) case (
                final here,
                final side,
              ))
                here + side * half(part) * place,
        ], false),
        color,
        thick * width,
      );
    }
    if (time case final time?) {
      final part = (time * 0.9) % 1.3; // With a pause.
      if (part < 1) {
        final end = (length - head * 0.3) * part;
        _fill(
          _band(
            end,
            start: math.max(0, end - thick * 6),
            (part, _) => thick * 0.4 * math.sin(part * math.pi),
          ),
          _white.withValues(alpha: 0.9),
        );
      }
    }
  }
}
