import 'dart:math' as math;
import 'dart:ui' show PointMode;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../look/player_look.dart';
import 'band_mesh.dart';
import 'custom_frame.dart' show sparkChance;

/// The colors of what shows who has to act, for each board.
typedef PriorityColors = ({Color bottom, Color top});

/// Paints who has to act, over both boards of a table, in one
/// [PriorityStyle]: how that goes over from one board to the other, and what is
/// there while a player thinks.
class PriorityPainter({
  required final PriorityStyle style,

  /// Whether the lower board has it now.
  required final bool isBottom,

  /// How far it has gone over, from 0 to 1. At 1, nothing of that is left.
  required final Animation<double> shift,

  /// Where the upper board starts, and how high each of the two is.
  required final double top,
  required final double boardHeight,

  required final PriorityColors colors,

  /// What moves again and again while a player thinks, from 0 to 1. Both ends
  /// look the same. Null while it stands still.
  final Animation<double>? beat,

  /// Seconds that go on all the time, for a style that never rests.
  final ValueListenable<double>? clock,

  /// How much room the cards leave on each side.
  final double edge = 0,

  /// How dark the board of the player who waits is, if the style does that.
  final double darkness = 0.4,

  /// One pixel of the screen.
  final double pixel = 1,
}) extends CustomPainter {
  this : super(repaint: Listenable.merge([shift, beat, clock]));

  /// How long it takes until everything about a change is over.
  static Duration timeOf(PriorityStyle style) => Duration(
    milliseconds: switch (style) {
      .spotlight => 600,
      .lights => 1250,
      .ink => 750,
      .page => 950,
      .clash => 620,
      .corners => 700,
      .cut => 720,
      .fire => 950,
      .lines => 480,
    },
  );

  /// How much of [timeOf] it takes until the other board has it.
  static double _wayOf(PriorityStyle style) => switch (style) {
    .lights => 0.68,
    .page => 0.74,
    _ => 1,
  };

  /// Where to start when it goes back before it has arrived, so that it goes on
  /// from about where it is. It can go back in another style, [to].
  static double turnedBack(
    PriorityStyle style,
    double shift, {
    PriorityStyle? to,
  }) => (1 - math.min(1, shift / _wayOf(style))) * _wayOf(to ?? style);

  /// The board that has it, or that gets it.
  @visibleForTesting
  Rect boardIn(Size size) => Rect.fromLTWH(
    0,
    top + (isBottom ? boardHeight : 0),
    size.width,
    boardHeight,
  );

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || boardHeight <= 0) return;
    final scene = _Scene(this, canvas, size);
    canvas
      ..save()
      ..clipRect(
        Rect.fromLTWH(0, 0, size.width, size.height).inflate(24 * scene.unit),
      );
    switch (style) {
      case .spotlight:
        scene.spotlight();
      case .lights:
        scene.lights();
      case .ink:
        scene.ink();
      case .page:
        scene.page();
      case .clash:
        scene.clash();
      case .corners:
        scene.corners();
      case .cut:
        scene.cut();
      case .fire:
        scene.fire();
      case .lines:
        scene.lines();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(PriorityPainter old) =>
      old.style != style ||
      old.isBottom != isBottom ||
      old.shift != shift ||
      old.beat != beat ||
      old.clock != clock ||
      old.top != top ||
      old.boardHeight != boardHeight ||
      old.edge != edge ||
      old.colors != colors ||
      old.darkness != darkness ||
      old.pixel != pixel;
}

const _white = Color(0xFFFFFFFF);
const _black = Color(0xFF0D0909);

double _lerp(double a, double b, double t) => a + (b - a) * t;
double _clamp(double x) => math.min(1, math.max(0, x));

/// How much of the way from [a] to [b] is behind [x].
double _part(double x, double a, double b) => _clamp((x - a) / (b - a));
double _inOut(double t) => Curves.easeInOutCubic.transform(_clamp(t));
double _out(double t) => 1 - math.pow(1 - _clamp(t), 3).toDouble();
double _in(double t) => t * t * t;
double _hump(double t) => math.sin(_clamp(t) * math.pi);
double _chance(int index, [int count = 0]) => sparkChance(index, count);

Path _polygon(List<Offset> points) => Path()..addPolygon(points, true);

/// One moment of a [PriorityPainter].
class _Scene {
  _Scene(this.paint, this.canvas, this.size)
    : unit = (paint.boardHeight / 365).clamp(0.3, 1.4),
      p = _clamp(paint.shift.value / PriorityPainter._wayOf(paint.style)),
      since =
          paint.shift.value *
          PriorityPainter.timeOf(paint.style).inMilliseconds /
          1000,
      beat = paint.beat?.value ?? 0,
      isBottom = paint.isBottom;

  final PriorityPainter paint;
  final Canvas canvas;
  final Size size;

  /// The table was drawn with boards that are 365 pixels high.
  final double unit;

  /// How far it has gone over.
  final double p;

  /// Seconds since it began to go over.
  final double since;
  final double beat;
  final bool isBottom;

  double get width => size.width;
  double get middle => paint.top + paint.boardHeight;
  double get center => width / 2;

  /// The direction from the middle line to the board that has it.
  double get way => isBottom ? 1 : -1;

  Color colorOf({required bool bottom}) =>
      bottom ? paint.colors.bottom : paint.colors.top;
  Color get now => colorOf(bottom: isBottom);
  Color get before => colorOf(bottom: !isBottom);
  Color _bright(Color color, double part) => Color.lerp(color, _white, part)!;

  Rect boardOf({required bool bottom}) => Rect.fromLTWH(
    0,
    paint.top + (bottom ? paint.boardHeight : 0),
    width,
    paint.boardHeight,
  );

  /// Around the cards of a board, and not over what is beside them.
  Rect boxOf({required bool bottom}) {
    final side = math.max<double>(3, paint.edge - 5);
    final board = boardOf(bottom: bottom);
    return Rect.fromLTRB(
      side,
      board.top + (bottom ? 14 : 10) * unit,
      width - side,
      board.bottom - (bottom ? 11 : 14) * unit,
    );
  }

  /// The corners of the way around a board. It starts in the middle of the edge
  /// that is next to the other board, and goes to the right.
  List<Offset> _wayAround({required bool bottom}) {
    final box = boxOf(bottom: bottom);
    final (near, far) = bottom ? (box.top, box.bottom) : (box.bottom, box.top);
    return [
      Offset(center, near),
      Offset(box.right, near),
      Offset(box.right, far),
      Offset(box.left, far),
      Offset(box.left, near),
      Offset(center, near),
    ];
  }

  /// The part of that way from [a] to [b], both from 0 to 1. With a [step], it
  /// has a point at least that often.
  List<Offset> around(
    double a,
    double b, {
    required bool bottom,
    double? step,
  }) {
    final corners = _wayAround(bottom: bottom);
    var whole = 0.0;
    for (var i = 1; i < corners.length; i++) {
      whole += (corners[i] - corners[i - 1]).distance;
    }
    final (from, to) = (_clamp(a) * whole, _clamp(b) * whole);
    final points = <Offset>[];
    var passed = 0.0;
    for (var i = 1; i < corners.length; i++) {
      final (start, end) = (corners[i - 1], corners[i]);
      final length = (end - start).distance;
      final (first, last) = (
        math.max(from, passed) - passed,
        math.min(to, passed + length) - passed,
      );
      if (length > 0 && last >= first && last >= 0 && first <= length) {
        final parts = step == null
            ? 1
            : math.max(1, ((last - first) / step).round());
        for (var k = points.isEmpty ? 0 : 1; k <= parts; k++) {
          points.add(
            Offset.lerp(start, end, _lerp(first, last, k / parts) / length)!,
          );
        }
      }
      passed += length;
    }
    return points;
  }

  Offset spot(double at, {required bool bottom}) =>
      around(at, at, bottom: bottom).first;

  /// A line that shines to both sides.
  void shine(
    Mesh mesh,
    List<Offset> points,
    Color color, {
    double width = 5,
    double alpha = 1,
    double core = 0.55,
    bool isClosed = false,
  }) {
    if (alpha <= 0 || points.length < 2) return;
    final w = math.max(1.5, width * unit);
    final light = _bright(color, core);
    final profile = <(double, double, Color)>[
      (w * 4.5, 0, color),
      (w * 2.6, 0.1, color),
      (w * 1.4, 0.28, color),
      (w * 0.8, 0.55, color),
      (w * 0.5, 1, light),
    ];
    final last = points.length - 1;
    for (final (index, point) in points.indexed) {
      Offset direction(Offset from, Offset to) {
        final d = to - from;
        return d.distance == 0 ? Offset.zero : d / d.distance;
      }

      final into = index > 0
          ? direction(points[index - 1], point)
          : isClosed
          ? direction(points[last - 1], point)
          : direction(point, points[1]);
      final out = index < last
          ? direction(point, points[index + 1])
          : isClosed
          ? direction(point, points[1])
          : into;
      final sum = into + out;
      final cosine = into.dx * out.dx + into.dy * out.dy;
      final side = cosine < -0.9
          ? Offset(-into.dy, into.dx)
          : Offset(-sum.dy, sum.dx) / (1 + cosine);
      if (index > 0) mesh.join(profile.length * 2);
      for (final (out, power, color) in profile) {
        mesh.add(point.dx, point.dy, side, out, power * alpha, color: color);
      }
      for (final (out, power, color) in profile.reversed) {
        mesh.add(point.dx, point.dy, side, -out, power * alpha, color: color);
      }
    }
  }

  /// A round light.
  void orb(Mesh mesh, Offset at, double radius, Color color, double alpha) {
    if (alpha <= 0 || radius <= 0) return;
    final r = radius * unit;
    mesh
      ..addFan(
        at,
        14,
        0.4 * alpha,
        color,
        (_) => (out: r, alpha: 0, color: color),
      )
      ..addFan(
        at,
        10,
        alpha,
        _white,
        (_) => (out: r * 0.42, alpha: 0, color: _bright(color, 0.4)),
      );
  }

  /// A field of one color that is [from] strong at [y1] and [to] at [y2].
  void fade(
    Mesh mesh,
    double y1,
    double y2,
    double from,
    double to,
    Color color, {
    Color? last,
  }) {
    for (final (index, (y, alpha, color)) in [
      (y1, from, color),
      (y2, to, last ?? color),
    ].indexed) {
      if (index > 0) mesh.join(2);
      mesh
        ..add(0, y, Offset.zero, 0, alpha, color: color)
        ..add(width, y, Offset.zero, 0, alpha, color: color);
    }
  }

  /// Draws [points] as one straight line after the other.
  void _strokes(
    List<Offset> points,
    double width,
    Color color, {
    StrokeCap cap = .square,
  }) => canvas.drawPoints(
    PointMode.polygon,
    points,
    Paint()
      ..strokeWidth = math.max(1, width * unit)
      ..strokeCap = cap
      ..color = color,
  );

  void _shape(Path path, Color color, {double ink = 11}) {
    if (ink > 0) {
      canvas.drawPath(
        path,
        Paint()
          ..style = .stroke
          ..strokeJoin = .round
          ..strokeWidth = ink * unit
          ..color = _black,
      );
    }
    canvas.drawPath(path, Paint()..color = color);
  }

  // The board that waits is dark, and light flows over the other one.
  void spotlight() {
    final gone = _inOut(p);
    final dark = paint.darkness;
    final black = Paint();
    for (final bottom in const [false, true]) {
      final part = bottom == isBottom ? 1 - gone : gone;
      canvas.drawRect(
        boardOf(bottom: bottom),
        black..color = const Color(0xFF050204).withValues(alpha: dark * part),
      );
    }
    final height = paint.boardHeight;
    final mesh = Mesh(now);
    for (final bottom in const [false, true]) {
      final isNow = bottom == isBottom;
      final way = bottom ? 1 : -1;
      final color = colorOf(bottom: bottom);
      final power = isNow
          ? gone * (0.85 + 0.15 * _hump(beat))
          : 0.85 * (1 - gone);
      final bend = middle + way * height * 0.28;
      fade(mesh, middle, bend, 0.42 * power, 0.13 * power, color);
      fade(
        mesh,
        bend,
        middle + way * height,
        0.13 * power,
        0.02 * power,
        color,
      );
    }
    if (p < 1) {
      final front = middle + way * height * gone;
      final back = middle + way * math.max(0, height * gone - 150 * unit);
      final bright = _bright(now, 0.5);
      final wave = 0.55 * _hump(p);
      fade(mesh, back, front, 0, wave, now, last: bright);
      // Its front is soft, and does not leave the board.
      final rest = math.min(24 * unit, height * (1 - gone));
      fade(mesh, front, front + way * rest, wave, 0, bright);
    }
    if (beat > 0) {
      for (var i = 0; i < 26; i++) {
        final v = _part(beat, 0.35 * _chance(i), 0.6 + 0.4 * _chance(i, 1));
        final up = (0.08 + 0.5 * _chance(i, 2)) + 0.3 * v;
        orb(
          mesh,
          Offset(
            width * _chance(i, 3) + 18 * unit * math.sin(v * 3 + i),
            middle + way * height * up,
          ),
          7 + 8 * _chance(i, 4),
          now,
          0.7 * _hump(v),
        );
      }
    }
    shine(
      mesh,
      [Offset(0, middle), Offset(width, middle)],
      Color.lerp(before, now, gone)!,
      width: 4,
    );
    mesh.drawOn(canvas);
  }

  // Two sparks burn the border down and draw the other one.
  void lights() {
    final left = 0.5 * (1 - _out(_part(p, 0, 0.42)));
    final drawn = 0.5 * _inOut(_part(p, 0.36, 1));
    final mesh = Mesh(now);
    if (left > 0) {
      for (final (a, b, head) in [
        (0.0, left, left),
        (1 - left, 1.0, 1 - left),
      ]) {
        shine(mesh, around(a, b, bottom: !isBottom), before);
        orb(mesh, spot(head, bottom: !isBottom), 60, before, p > 0 ? 1 : 0);
      }
    }
    final jump = _hump(_part(p, 0.3, 0.6));
    orb(
      mesh,
      Offset(center, middle),
      170 * jump,
      Color.lerp(before, now, 0.5)!,
      jump,
    );
    if (p >= 1) {
      shine(mesh, around(0, 1, bottom: isBottom), now, isClosed: true);
      final flash = 1 - _part(since, 0.85, 1.25);
      orb(mesh, spot(0.5, bottom: isBottom), 230 * flash, now, flash);
    } else if (drawn > 0) {
      for (final (a, b, head) in [
        (0.0, drawn, drawn),
        (1 - drawn, 1.0, 1 - drawn),
      ]) {
        shine(mesh, around(a, b, bottom: isBottom), now);
        orb(mesh, spot(head, bottom: isBottom), 80, now, 1);
      }
    }
    // While a player thinks, two lights go half of the way around.
    if (beat > 0) {
      for (final start in const [0.0, 0.5]) {
        for (var i = 0; i < 24; i++) {
          final at = (start + 0.5 * _inOut(beat) - i * 0.003 + 1) % 1;
          orb(
            mesh,
            spot(at, bottom: isBottom),
            42 - i * 1.3,
            now,
            0.5 * (1 - i / 24) * math.min(1, _hump(beat) * 2),
          );
        }
      }
    }
    mesh.drawOn(canvas);
  }

  // A brush draws the border, and the last one dries up.
  void ink() {
    final boil = (beat * 11).floor() % 11;
    void brush(double a, double b, Color color, {required bool bottom}) {
      if (b - a < 0.004) return;
      final points = around(a, b, bottom: bottom, step: 18 * unit);
      final last = points.length - 1;
      List<BandStop> stops(double more) => [
        for (final (i, point) in points.indexed)
          () {
            final d =
                points[math.min(i + 1, last)] - points[math.max(0, i - 1)];
            final n = d.distance == 0 ? Offset.zero : d / d.distance;
            final grain = ((point.dx + point.dy * 3) / (18 * unit)).round();
            // It begins and ends in a point.
            final thin = _clamp(math.min(i, last - i) / 7);
            return (
              at: point,
              side: Offset(-n.dy, n.dx),
              left: ((4 + 7 * _chance(grain, boil)) * thin + more) * unit,
              right: ((4 + 6 * _chance(grain, boil + 13)) * thin + more) * unit,
            );
          }(),
      ];
      canvas
        ..drawBands([stops(5)], _black, feather: paint.pixel)
        ..drawBands([stops(0)], color, feather: paint.pixel);
    }

    final here = _inOut(_part(p, 0.12, 1));
    brush(_in(_part(p, 0, 0.6)), 1, before, bottom: !isBottom);
    brush(0, here, now, bottom: isBottom);
    if (here <= 0 || here >= 1) return;
    for (final (more, color) in [(3.0, _black), (0.0, now)]) {
      for (var i = 0; i < 16; i++) {
        final at = here - i * 0.02;
        if (at < 0) continue;
        final turn = _chance(i, (at * 40).floor()) * 2 * math.pi;
        canvas.drawCircle(
          spot(at, bottom: isBottom) +
              Offset.fromDirection(turn, (20 + 60 * i / 16) * unit),
          ((1 - i / 16) * (4 + 9 * _chance(i, 5)) + more) * unit,
          Paint()..color = color,
        );
      }
    }
  }

  // The border is a sheet that turns over around the middle line.
  void page() {
    final turn = p < 0.8
        ? _inOut(p / 0.8) * math.pi
        : math.pi - _hump((p - 0.8) / 0.2) * 0.13;
    final lift = math.sin(turn);
    final flat = -math.cos(turn);
    final isDown = flat > 0 == isBottom;
    final box = boxOf(bottom: isDown);
    final (near, far) = isDown ? (box.top, box.bottom) : (box.bottom, box.top);
    final end = _lerp(near, far, flat.abs());
    final half = box.width / 2;
    final wide = half * (1 + 0.13 * lift);
    final color = Color.lerp(before, now, _part(turn / math.pi, 0.4, 0.6))!;
    final mesh = Mesh(color);
    if (lift > 0.02) {
      mesh
        ..add(center - half, near, .zero, 0, 0.12 * lift)
        ..add(center + half, near, .zero, 0, 0.12 * lift)
        ..join(2)
        ..add(
          center - wide,
          end,
          .zero,
          0,
          0.55 * lift,
          color: _bright(color, 0.4),
        )
        ..add(
          center + wide,
          end,
          .zero,
          0,
          0.55 * lift,
          color: _bright(color, 0.4),
        );
    }
    final border = [
      Offset(center - half, near),
      Offset(center + half, near),
      Offset(center + wide, end),
      Offset(center - wide, end),
      Offset(center - half, near),
    ];
    shine(mesh, border, color, width: 5 + 4 * lift, isClosed: true);
    if (p >= 1) {
      shine(
        mesh,
        border,
        color,
        width: 10,
        alpha: 0.4 * _hump(beat),
        isClosed: true,
      );
    }
    final dust = _part(since, 0.56, 0.95);
    if (dust > 0 && dust < 1) {
      for (var i = 0; i < 26; i++) {
        orb(
          mesh,
          Offset(
            _lerp(box.left, box.right, (i + _chance(i)) / 26) +
                (_chance(i, 2) - 0.5) * 60 * dust * unit,
            far - way * dust * (10 + 50 * _chance(i, 4)) * unit,
          ),
          22,
          color,
          1 - dust,
        );
      }
    }
    mesh.drawOn(canvas);
  }

  // The border snaps shut on the middle line, and bursts out on the other side.
  void clash() {
    final open = _part(p, 0.3, 1);
    final mesh = Mesh(now);
    void frame(double part, Color color, double width, {required bool bottom}) {
      final box = boxOf(bottom: bottom);
      final (near, far) = bottom
          ? (box.top, box.bottom)
          : (box.bottom, box.top);
      final half = box.width / 2 * _lerp(0.85, 1, part);
      final end = _lerp(near, far, part);
      shine(
        mesh,
        [
          Offset(center - half, near),
          Offset(center + half, near),
          Offset(center + half, end),
          Offset(center - half, end),
          Offset(center - half, near),
        ],
        color,
        width: width,
        isClosed: true,
      );
    }

    if (p < 0.3) {
      final shut = _in(p / 0.3);
      frame(1 - shut, before, 5 + 5 * shut, bottom: !isBottom);
    } else {
      // A little too far, and back.
      final swing =
          1 + 2.7 * math.pow(open - 1, 3) + 1.7 * math.pow(open - 1, 2);
      frame(swing, now, 5 + 9 * (1 - open), bottom: isBottom);
      if (p >= 1) {
        final pulse = _hump(beat);
        shine(
          mesh,
          around(0, 1, bottom: isBottom),
          now,
          width: 9,
          alpha: 0.35 * pulse,
          isClosed: true,
        );
      }
    }
    final burst = _part(since, 0.17, 0.62);
    final isBursting = burst > 0 && burst < 1;
    if (isBursting) {
      for (var i = 0; i < 54; i++) {
        final away = (i - 26.5) / 27 * width * 0.45;
        final reach = (100 * _out(burst) * (0.4 + _chance(i)) + 30) * unit;
        final color = i % 3 == 0 ? _white : _bright(now, 0.5);
        mesh
          ..add(
            center + away - 5 * unit,
            middle,
            .zero,
            0,
            1 - burst,
            color: color,
          )
          ..add(
            center + away + 5 * unit,
            middle,
            .zero,
            0,
            1 - burst,
            color: color,
          )
          ..join(2)
          ..add(
            center + away * 1.05,
            middle + way * reach,
            .zero,
            0,
            0,
            color: color,
          )
          ..add(
            center + away * 1.05,
            middle + way * reach,
            .zero,
            0,
            0,
            color: color,
          );
      }
    }
    mesh.drawOn(canvas);
    if (!isBursting) return;
    final size = math.min(1, (1 - burst) * 2.2) * unit;
    void star(
      double radius,
      double inner,
      double turn,
      Color color,
      double ink,
    ) => _shape(
      _polygon([
        for (var i = 0; i < 26; i++)
          Offset(center, middle) +
              Offset.fromDirection(
                turn + i * math.pi / 13,
                size * radius * (i.isOdd ? inner : 0.8 + 0.35 * _chance(i, 3)),
              ),
      ]),
      color,
      ink: ink,
    );
    star(60 + 190 * _out(burst), 0.52, 0.2, _white, 12);
    star(34 + 130 * _out(burst), 0.5, 0.45, now, 0);
  }

  // Four corners let go, leap over, and clamp the other board.
  void corners() {
    final from = boxOf(bottom: !isBottom);
    final to = boxOf(bottom: isBottom);
    final breath = -6 * _hump(beat) * unit;
    final glow = Mesh(now);
    for (final isRight in const [false, true]) {
      for (final isLow in const [false, true]) {
        final start = (isRight ? 0.12 : 0.0) + (isLow == isBottom ? 0 : 0.16);
        final t = _part(p, start, start + 0.72);
        final gone = _inOut(t / 0.75);
        final hop = _hump(t / 0.75);
        final landed = _part(t, 0.75, 1);
        final scale = 1 + 0.55 * hop - 0.18 * _hump(landed);
        final color = Color.lerp(before, now, _part(gone, 0.4, 0.6))!;
        Offset corner(Rect box) => Offset(
          isRight ? box.right : box.left,
          isLow ? box.bottom : box.top,
        );
        final (sx, sy) = (isRight ? -1.0 : 1.0, isLow ? -1.0 : 1.0);
        // They stay on the screen.
        final at =
            Offset.lerp(corner(from), corner(to), gone)! +
            Offset(sx, sy) * (3 * unit - breath);
        final long = math.min<double>(112, to.width / unit * 0.2);
        const thick = 17.0;
        canvas
          ..save()
          ..translate(at.dx, at.dy)
          ..rotate(hop * 0.5 * sx * -way)
          ..scale(sx * scale * unit, sy * scale * unit);
        final path = _polygon([
          Offset.zero,
          Offset(long, 0),
          Offset(long - thick, thick),
          const Offset(thick, thick),
          Offset(thick, long - thick),
          Offset(0, long),
        ]);
        canvas
          ..drawPath(
            path,
            Paint()
              ..style = .stroke
              ..strokeJoin = .round
              ..strokeWidth = 11
              ..color = _black,
          )
          ..drawPath(path, Paint()..color = color)
          ..drawPoints(
            PointMode.polygon,
            [Offset(long - 14, 5), const Offset(5, 5), Offset(5, long - 14)],
            Paint()
              ..strokeWidth = 3
              ..color = _white.withValues(alpha: 0.85),
          )
          ..restore();
        if (landed > 0 && landed < 1) {
          orb(glow, at + Offset(sx, sy) * 20 * unit, 120, color, 1 - landed);
        }
      }
    }
    glow.drawOn(canvas);
  }

  // A cut breaks the border into pieces, and closes the other one.
  void cut() {
    final broken = _part(p, 0.12, 0.85);
    if (p < 0.12) {
      for (final (width, color) in [
        (20.0, _black),
        (9.0, before),
        (2.5, _white),
      ]) {
        _strokes(around(0, 1, bottom: !isBottom), width, color);
      }
    } else if (broken < 1) {
      for (var i = 0; i < 44; i++) {
        final piece = around(i / 44, (i + 0.8) / 44, bottom: !isBottom);
        final at = piece.first;
        canvas
          ..save()
          ..translate(
            at.dx + (_chance(i) - 0.5) * 170 * broken * unit,
            at.dy +
                (330 * broken * broken - 60 * _chance(i, 1) * broken) * unit,
          )
          ..rotate((_chance(i, 2) - 0.5) * 4 * broken)
          ..translate(-at.dx, -at.dy);
        _strokes(piece, 14, _black.withValues(alpha: 1 - broken), cap: .butt);
        _strokes(piece, 8, before.withValues(alpha: 1 - broken), cap: .butt);
        canvas.restore();
      }
    }
    final box = boxOf(bottom: isBottom);
    final tilt = 6 * unit;
    final panel = [
      Offset(box.left, box.top + tilt),
      Offset(box.right - tilt, box.top),
      Offset(box.right, box.bottom - tilt / 2),
      Offset(box.left + tilt, box.bottom),
      Offset(box.left, box.top + tilt),
    ];
    final closed = _out(_part(p, 0.3, 1));
    if (closed > 0) {
      for (final isLeft in closed >= 1 ? const [true] : const [true, false]) {
        final half = closed >= 1 ? width : center * closed;
        canvas
          ..save()
          ..clipRect(
            Rect.fromLTRB(
              isLeft ? 0 : width - half,
              box.top - 20 * unit,
              isLeft ? half : width,
              box.bottom + 20 * unit,
            ),
          );
        _strokes(panel, 20, _black);
        _strokes(panel, 9, now);
        _strokes(panel, 2.5, _white);
        canvas.restore();
      }
    }
    final light = Mesh(_white);
    if (closed > 0 && closed < 1) {
      for (final x in [center * closed, width - center * closed]) {
        for (final y in [box.top, box.bottom]) {
          orb(light, Offset(x, y), 70, now, 1 - closed);
        }
      }
    }
    if (p >= 1 && beat > 0) {
      // A gleam on both long edges.
      final x = _lerp(-150 * unit, width + 150 * unit, _inOut(beat));
      for (final (a, b) in [(panel[0], panel[1]), (panel[3], panel[2])]) {
        double onEdge(double x) => _lerp(a.dy, b.dy, _part(x, a.dx, b.dx));
        for (final (index, (away, alpha)) in const [
          (-150.0, 0.0),
          (0.0, 1.0),
          (150.0, 0.0),
        ].indexed) {
          final at = (x + away * unit).clamp(a.dx, b.dx);
          if (index > 0) light.join(2);
          light
            ..add(at, onEdge(at), const Offset(0, 1), 4.5 * unit, alpha)
            ..add(at, onEdge(at), const Offset(0, 1), -4.5 * unit, alpha);
        }
      }
    }
    light.drawOn(canvas);
    final slash = _part(since, 0, 0.34);
    if (p <= 0 || slash >= 1) return;
    final (tail, tip) = (_in(_part(slash, 0.35, 1)), _out(slash * 1.6));
    double across(double part) =>
        _lerp(-60, width + 60, isBottom ? part : 1 - part);
    final (x0, x1) = (across(tail), across(tip));
    double height(double x) => middle + (x - center) * 0.05;
    final thick = 26 * (1 - slash) * unit;
    final mid = (x0 + x1) / 2;
    _shape(
      _polygon([
        Offset(x0, height(x0)),
        Offset(mid, height(mid) - thick),
        Offset(x1, height(x1)),
        Offset(mid, height(mid) + thick),
      ]),
      _white,
      ink: 14,
    );
    for (var i = 0; i < 14; i++) {
      final x = _lerp(x0, x1, _chance(i));
      canvas.drawRect(
        Rect.fromCenter(
          center: Offset(x, height(x) + (_chance(i, 2) - 0.5) * 130 * unit),
          width: (120 + 260 * _chance(i, 1)) * unit,
          height: 3 * unit,
        ),
        Paint()..color = _bright(now, 0.4).withValues(alpha: 0.8 * (1 - slash)),
      );
    }
  }

  // The border burns, and sparks set the other one on fire.
  void fire() {
    final time = paint.clock?.value ?? 0;
    final mesh = Mesh(now);
    void burn(double size, double reach, {required bool bottom}) {
      if (size <= 0.02 || reach <= 0) return;
      final color = colorOf(bottom: bottom);
      final hot = Color.lerp(color, const Color(0xFFFFD65A), 0.6)!;
      final isBlue = color.b > color.r;
      final spots = around(0, 1, bottom: bottom, step: 20 * unit);
      final box = boxOf(bottom: bottom);
      for (final (layer, (scale, tint, alpha)) in [
        (1.0, color, 0.55),
        (0.62, isBlue ? _bright(color, 0.5) : hot, 0.6),
        (0.32, _white, 0.7),
      ].indexed) {
        for (final (i, spot) in spots.indexed) {
          final part = i / spots.length;
          if (math.min(part, 1 - part) * 2 > reach) continue;
          // Flames beside each other hide each other's feet, those above each
          // other do not.
          final isFlank =
              (spot.dx - center).abs() > box.width / 2 - 1 &&
              spot.dy > box.top + 20 * unit;
          final wave =
              0.5 + 0.5 * math.sin(time * (7 + 5 * _chance(i, 1)) + i * 2.1);
          final life = time * 2.2 + _chance(i, 7);
          final high = _lerp(
            _chance(i, life.floor()),
            _chance(i, life.floor() + 1),
            life - life.floor(),
          );
          final height =
              (30 + 52 * high) * (0.55 + 0.45 * wave) * size * scale * unit;
          final half = (20 * scale * size + 4) * unit;
          final sway = 9 * math.sin(time * 5 + i * 0.7) * scale * size * unit;
          final power = alpha * (isFlank ? (layer == 2 ? 0.2 : 0.6) : 1);
          final foot = spot.dy + 3 * unit;
          mesh
            ..add(spot.dx - half, foot, .zero, 0, power, color: tint)
            ..add(spot.dx + half, foot, .zero, 0, power, color: tint)
            ..join(2)
            ..add(
              spot.dx - half * 0.55 + sway * 0.3,
              foot - height * 0.5,
              .zero,
              0,
              power * 0.9,
              color: tint,
            )
            ..add(
              spot.dx + half * 0.55 + sway * 0.3,
              foot - height * 0.5,
              .zero,
              0,
              power * 0.9,
              color: tint,
            )
            ..join(2)
            ..add(spot.dx + sway, foot - height, .zero, 0, 0, color: tint)
            ..add(spot.dx + sway, foot - height, .zero, 0, 0, color: tint);
        }
      }
    }

    burn(1 - _out(_part(p, 0, 0.5)), 1, bottom: !isBottom);
    final lit = _part(p, 0.4, 1);
    burn(0.35 + 0.65 * lit, lit <= 0 ? 0 : _out(lit) + 0.02, bottom: isBottom);
    if (p < 1) {
      final (from, to) = (boxOf(bottom: !isBottom), boxOf(bottom: isBottom));
      for (var i = 0; i < 46; i++) {
        final t = _part(
          p,
          0.02 + 0.25 * _chance(i, 1),
          0.45 + 0.3 * _chance(i, 2),
        );
        final start = _lerp(from.top, from.bottom, _chance(i, 4));
        final end = isBottom
            ? to.top + _chance(i, 5) * 30 * unit
            : to.bottom - _chance(i, 5) * 30 * unit;
        orb(
          mesh,
          Offset(
            _lerp(from.left, from.right, _chance(i)) +
                60 * unit * math.sin(t * 4 + i),
            _lerp(start, end, _inOut(t)),
          ),
          16 + 14 * _chance(i, 6),
          now,
          _hump(t),
        );
      }
    } else if (paint.clock != null) {
      for (var i = 0; i < 22; i++) {
        final life = time * (0.4 + 0.4 * _chance(i)) + _chance(i, 1);
        final v = life - life.floor();
        orb(
          mesh,
          spot(_chance(i, life.floor()), bottom: isBottom) +
              Offset(16 * math.sin(v * 6 + i), -90 * v) * unit,
          7 * (1 - v) + 2,
          now,
          1 - v,
        );
      }
    }
    mesh.drawOn(canvas);
  }

  // Two lines slide over to the other board.
  void lines() {
    final gone = _inOut(p);
    final place = isBottom ? gone : 1 - gone;
    final speed = p <= 0 ? 0.0 : _hump(p);
    final start = paint.top + paint.boardHeight * place;
    final mesh = Mesh(now);
    final color = Color.lerp(before, now, gone)!;
    final line = Paint()..color = color;
    for (final isUpper in const [true, false]) {
      final at = isUpper ? start : start + paint.boardHeight;
      final inward = isUpper ? 1.0 : -1.0;
      canvas.drawRect(Rect.fromLTWH(0, isUpper ? at : at - 4, width, 4), line);
      fade(mesh, at, at + inward * 9, 0.4 + 0.3 * speed, 0.2, color);
      fade(mesh, at + inward * 9, at + inward * 36, 0.2, 0, color);
      if (speed > 0) {
        fade(mesh, at, at - way * 120 * unit * speed, 0.5 * speed, 0, color);
      }
      if (beat > 0) {
        final part = -0.05 + 1.75 * beat;
        final head = (isUpper ? part : 1 - part) * width;
        final tail = head - (isUpper ? 1 : -1) * 0.35 * width;
        final y = at + inward * 2;
        mesh
          ..add(tail, y, const Offset(0, 1), 2, 0, color: _white)
          ..add(tail, y, const Offset(0, 1), -2, 0, color: _white)
          ..join(2)
          ..add(head, y, const Offset(0, 1), 2, 0.95, color: _white)
          ..add(head, y, const Offset(0, 1), -2, 0.95, color: _white)
          ..addStar(Offset(head, y), 24, alpha: _hump(beat), color: color);
      }
    }
    mesh.drawOn(canvas);
  }
}
