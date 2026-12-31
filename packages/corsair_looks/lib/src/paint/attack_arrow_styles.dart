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

  /// The size of a pixel of the screen.
  required final double pixel,

  /// How many places along [line] are known.
  required final int pieces,
}) {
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
    _ => throw StateError('$style looks like a power.'),
  };

  /// Places along [line], because it takes long to ask for each.
  late final List<(Offset, Offset)> _places = [
    for (var i = 0; i <= pieces; i++)
      if (line.getTangentForOffset(line.length * i / pieces)! case Tangent(
        :final position,
        :final vector,
      ))
        (position, Offset(-vector.dy, vector.dx)),
  ];

  /// The place after [way], and the direction to its side.
  (Offset, Offset) _at(double way) {
    final place = (way / line.length).clamp(0.0, 1.0) * pieces;
    final here = math.min(place.floor(), pieces - 1);
    final ((from, side), (to, nextSide)) = (_places[here], _places[here + 1]);
    final rest = place - here;
    return (from + (to - from) * rest, side + (nextSide - side) * rest);
  }

  /// A band along the line up to [end]. [half] is how far it reaches to one
  /// side, 1 or -1, after a part of the way. With [around], it also has a line
  /// around it that is as thick to each side.
  ///
  /// Everything long is made of bands: see [Meshes].
  List<BandStop> _band(
    double end,
    double Function(double part, int side) half, {
    double start = 0,
    int steps = 60,
    double around = 0,
  }) {
    BandStop stop(double way, {double? part, double back = 0, double? out}) {
      final (here, side) = _at(way);
      final at = part ?? (way - start) / math.max(end - start, 0.001);
      return (
        at: here + Offset(side.dy, -side.dx) * back,
        side: side,
        left: half(at, 1) + (out ?? around),
        right: half(at, -1) + (out ?? around),
      );
    }

    /// The round end of the line around it.
    Iterable<BandStop> cap(double way, double part, int sign) sync* {
      if (around <= 0) return;
      const corners = 4;
      for (var i = 0; i < corners; i++) {
        final angle = i / corners * math.pi / 2;
        final back = around * math.cos(angle) * sign;
        yield stop(way, part: part, back: back, out: around * math.sin(angle));
      }
    }

    return [
      ...cap(start, 0, -1),
      for (var i = 0; i <= steps; i++)
        stop(start + (end - start) * i / steps, part: i / steps),
      ...cap(end, 1, 1).toList().reversed,
    ];
  }

  void _fillBand(List<BandStop> stops, Color color) =>
      canvas.drawBands([stops], color, feather: pixel);

  /// The tip of [_tip] as a band, from its widest place to its point.
  List<BandStop> _tipBand(double head, double spread, {double around = 0}) {
    final (tip, _) = _at(length);
    final (foot, _) = _at(length - head);
    final along = (tip - foot) / math.max((tip - foot).distance, 0.001);
    final side = Offset(-along.dy, along.dx);
    BandStop at(double back, double out) => (
      at: tip - along * back,
      side: side,
      left: out + around,
      right: out + around,
    );
    const steps = 10;
    return [
      for (var i = steps; i >= 0; i--)
        if (i / steps case final t)
          at(
            head * (2 * t * (1 - t) * 0.45 + t * t),
            head * spread * (2 * t * (1 - t) * 0.36 + t * t),
          ),
      if (around > 0) (at: tip + along * around, side: side, left: 0, right: 0),
    ];
  }

  /// Light around the tip, [head] long, and around the band before it, which
  /// reaches [half] to each side.
  void _glowArrow(
    Color color, {
    required double head,
    required double spread,
    required double reach,
    required double alpha,
    double Function(double way, int side)? half,
  }) {
    final glow = glowOf(reach: reach, alpha: alpha);
    final foot = length - head;
    // Half of the tip, as its place on the way and how far it is from it.
    final (point, bend, corner) = (
      Offset(length, 0),
      Offset(length - head * 0.475, head * spread * 0.43),
      Offset(foot, head * spread),
    );
    double fromTip(double way, double out) {
      if (way >= foot && way <= length) {
        // Its edge is bent a little.
        final edge = way > bend.dx
            ? bend.dy * (length - way) / (length - bend.dx)
            : bend.dy +
                  (corner.dy - bend.dy) * (bend.dx - way) / (bend.dx - foot);
        if (out <= edge) return 0;
      }
      final place = Offset(way, out);
      return [
        _distance(place, (point, bend)),
        _distance(place, (bend, corner)),
        _distance(place, (Offset(foot, 0), corner)),
      ].reduce(math.min);
    }

    final wide = head * spread + reach;
    _shineAlong(
      color,
      start: half == null ? foot - reach : -reach,
      end: length + reach,
      // Close to the tip, the light needs more places across.
      across: (way, side) => half == null || way > foot - reach
          ? (0, wide)
          : (half(way, side), reach),
      strengthsAt: (way) => (side, out) {
        var away = way > foot - reach ? fromTip(way, out) : double.infinity;
        if (half != null && way < length - head / 2) {
          final beside = math.max<double>(0, out - half(way, side));
          final before = math.max<double>(0, -way);
          away = math.min(away, math.sqrt(beside * beside + before * before));
        }
        return glow(away);
      },
    );
  }

  /// How far [place] is from a straight line.
  static double _distance(Offset place, (Offset, Offset) line) {
    final way = line.$2 - line.$1;
    final from = place - line.$1;
    final part =
        ((from.dx * way.dx + from.dy * way.dy) /
                math.max(way.distanceSquared, 0.001))
            .clamp(0.0, 1.0);
    return (from - way * part).distance;
  }

  /// Light along the line from [start] to [end], as strong as [strengthsAt] says
  /// for each place. [across] says where it begins on each side, and how wide it
  /// is from there on.
  void _shineAlong(
    Color color, {
    required double start,
    required double end,
    required (double, double) Function(double way, int side) across,
    required double Function(int side, double out) Function(double way)
    strengthsAt,
  }) {
    const columns = 6;
    final steps = ((end - start) / (thick * 0.6)).ceil().clamp(2, 160);
    final mesh = Mesh(color);
    for (var row = 0; row <= steps; row++) {
      final way = start + (end - start) * row / steps;
      final (here, side) = _at(way);
      // The light goes on where the line does not.
      final past = way - way.clamp(0, line.length);
      final x = here.dx + side.dy * past;
      final y = here.dy - side.dx * past;
      if (row > 0) mesh.join(2 * columns);
      final strengthAt = strengthsAt(way);
      for (final sign in const [1, -1]) {
        final (from, wide) = across(way, sign);
        for (var i = 0; i < columns; i++) {
          final part = (sign > 0 ? columns - 1 - i : i) / (columns - 1);
          final out = from + wide * part;
          mesh.add(x, y, side, out * sign, strengthAt(sign, out));
        }
      }
    }
    mesh.drawOn(canvas);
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
    final dashes = [
      for (var way = shift - gap; way < end; way += gap)
        if ((math.max<double>(0, way), math.min(end, way + gap * 0.5))
            case (final start, final stop) when stop > start)
          (start, stop),
    ];
    final (goal, _) = _at(length);
    final cross = Path();
    final bars = <(Offset, Offset, Offset)>[];
    if (isSure) {
      final size = reach * (time == null ? 1 : 1 + 0.08 * math.sin(time * 6));
      Offset at(double x, double y) => goal + Offset(x, y) * size;
      // Drawn by hand.
      for (final (start, middle, end) in [
        (at(-1, -0.95), at(0.1, -0.1), at(1, 1.05)),
        (at(0.95, -1), at(-0.1, 0), at(-1.05, 0.95)),
      ]) {
        bars.add((start, middle, end));
        cross
          ..moveTo(start.dx, start.dy)
          ..quadraticBezierTo(middle.dx, middle.dy, end.dx, end.dy);
      }
    }
    _glowDashes(dashes, thick * 1.8, 0.1);
    if (isSure) _glowBars(bars, thick * 2.4, 0.12);
    final tip = isSure ? null : _tip(_headOf(4), 0.6);
    for (final (color, extra) in [
      (_shade, 1.0),
      (_white, 0.55),
      (color == .red ? const Color(0xFFE3142A) : _body, 0.0),
    ]) {
      canvas.drawBands(
        [
          for (final (start, stop) in dashes)
            _band(
              stop,
              start: start,
              steps: 2,
              around: thick * (0.85 + extra) / 2,
              (_, _) => 0,
            ),
        ],
        color,
        feather: pixel,
      );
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

  /// Light around the parts of the line in [dashes].
  void _glowDashes(List<(double, double)> dashes, double reach, double alpha) {
    if (dashes.isEmpty) return;
    final glow = glowOf(reach: reach, alpha: alpha);
    _shineAlong(
      _body,
      start: dashes.first.$1 - reach,
      end: dashes.last.$2 + reach,
      across: (_, _) => (0, reach),
      strengthsAt: (way) {
        var away = double.infinity;
        for (final (start, stop) in dashes) {
          away = math.min(away, math.max(start - way, way - stop));
        }
        if (away <= 0) return (_, out) => glow(out);
        return (_, out) => glow(math.sqrt(away * away + out * out));
      },
    );
  }

  /// Light around [bars], each from a place over another to a third.
  void _glowBars(
    List<(Offset, Offset, Offset)> bars,
    double reach,
    double alpha,
  ) {
    // Bent so little that two straight halves are as good.
    final parts = [
      for (final (start, bend, end) in bars)
        if (start * 0.25 + bend * 0.5 + end * 0.25 case final middle) ...[
          (start, middle),
          (middle, end),
        ],
    ];
    final glow = glowOf(reach: reach, alpha: alpha);
    final box = parts
        .map((part) => Rect.fromPoints(part.$1, part.$2))
        .reduce((a, b) => a.expandToInclude(b))
        .inflate(reach);
    const cells = 14;
    final mesh = Mesh(_body);
    for (var row = 0; row <= cells; row++) {
      if (row > 0) mesh.join(cells + 1);
      for (var column = 0; column <= cells; column++) {
        final place =
            box.topLeft +
            Offset(box.width * column / cells, box.height * row / cells);
        mesh.add(
          place.dx,
          place.dy,
          .zero,
          0,
          glow(parts.map((part) => _distance(place, part)).reduce(math.min)),
        );
      }
    }
    mesh.drawOn(canvas);
  }

  /// A bold ray of light, with stars that run along it.
  void _drawRay() {
    final head = _headOf(4.6);
    double half(double part, int _) => thick * (0.2 + 0.5 * part);
    final tip = _tip(head, 0.6);
    final end = length - head * 0.6;
    _glowArrow(
      _body,
      head: head,
      spread: 0.6,
      reach: thick * 2.4,
      alpha: 0.13,
      half: (way, side) => half((way / end).clamp(0, 1), side),
    );
    for (final (color, width) in [
      (_shade, thick * 0.95),
      (_light, thick * 0.42),
      (_body, 0.0),
    ]) {
      _fillBand(_band(end, half, around: width / 2), color);
      if (width > 0) _stroke(tip, color, width);
      _fill(tip, color);
    }
    _fillBand(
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
    final end = length - head * 0.55;
    double lick(
      double part,
      int side,
      double scale,
      double phase,
      double wild,
    ) {
      final x = part * length / thick;
      final flicker =
          math.sin(x * 0.75 - time * 11 + side * 1.7 + phase) +
          0.6 * math.sin(x * 1.55 - time * 17 + side * 2.9 + phase * 2);
      return math.max(
        thick * 0.05,
        thick *
            scale *
            (0.25 + math.sin(math.pi * (0.12 + part * 0.62))) *
            (1 + wild * flicker * (0.35 + 0.65 * (1 - part))),
      );
    }

    List<BandStop> flame(
      double scale,
      double phase,
      double wild, {
      double around = 0,
    }) => _band(
      end,
      steps: 90,
      around: around,
      (part, side) => lick(part, side, scale, phase, wild),
    );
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
    final whole = _tip(head, 0.62);
    _glowArrow(
      middle,
      head: head,
      spread: 0.62,
      reach: thick * 2.6,
      alpha: 0.12,
      half: (way, side) => lick((way / end).clamp(0, 1), side, 1, 0, 0.34),
    );
    _fillBand(flame(1, 0, 0.34, around: thick * 0.35), _shade);
    _stroke(whole, _shade, thick * 0.7);
    _fillBand(flame(1, 0, 0.34), outer);
    _fill(whole, outer);
    for (final (color, scale, tip, phase) in [
      (middle, 0.72, 0.78, 1.3),
      (inner, 0.44, 0.54, 2.3),
      (core, 0.2, 0.3, 3.3),
    ]) {
      _fillBand(flame(scale, phase, 0.3), color);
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
    _glowArrow(_body, head: head, spread: 0.68, reach: thick * 2, alpha: 0.13);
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
    List<BandStop> stroke(double around) => _band(
      length - head * 0.62,
      steps: 110,
      around: around,
      (part, side) => half(part) * (1 + rough(part, side)),
    );
    final tip = _tip(head, 0.6);
    final shift = Offset(thick * 0.45, thick * 0.55);
    // In one piece, because what lies on top of each other would be darker.
    _fillBand([
      for (final (:at, :side, :left, :right) in [
        // Up to where the tip begins.
        ...stroke(thick * 0.45)
            .take(5 + (110 * (length - head) / (length - head * 0.62)).floor()),
        ..._tipBand(head, 0.6, around: thick * 0.45),
      ])
        (at: at + shift, side: side, left: left, right: right),
    ], _shade.withValues(alpha: 0.55));
    for (final (color, width) in [
      (_shade, thick * 1.25),
      (_white, thick * 0.7),
      (color == .red ? const Color(0xFFD90F24) : _body, 0.0),
    ]) {
      _fillBand(stroke(width / 2), color);
      if (width > 0) _stroke(tip, color, width);
      _fill(tip, color);
    }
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
      _fillBand([
        for (var i = 0; i <= 40; i++)
          if (start + (0.93 - start) * i / 40 case final part)
            if (_at(part * (length - head * 0.55)) case (
              final here,
              final side,
            ))
              (
                at: here + side * half(part) * place,
                side: side,
                left: thick * width / 2,
                right: thick * width / 2,
              ),
      ], color);
    }
    if (time case final time?) {
      final part = (time * 0.9) % 1.3; // With a pause.
      if (part < 1) {
        final end = (length - head * 0.3) * part;
        _fillBand(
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
