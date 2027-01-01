import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../look/player_look.dart';
import '../look/power.dart';
import 'attack_arrow.dart';
import 'edge_shapes.dart';
import 'glow_powers.dart';
import 'moment_pen.dart';

/// What a [power] does with cards, drawn with [pen] at [time] in milliseconds.
class const PowerTricks(
  final MomentPen pen,
  final Power power,
  final double time,
) {
  static const _white = InkColors.white;
  static const _stone = Color(0xFF8D8A86);

  Canvas get _canvas => pen.canvas;
  PowerTones get _tones => power.colors;

  static double _part(double x, double begin, double end) =>
      ((x - begin) / (end - begin)).clamp(0, 1).toDouble();
  static double _chance(int index) => MomentPen.chance(index);

  static final _bursts = <(Power, bool), PowerGlow>{};

  /// Its places around a card do not change, so they are measured only once.
  static PowerGlow _burstOf(Power power, {required bool isLarge}) =>
      _bursts[(power, isLarge)] ??= () {
        final edge = Rect.fromCenter(
          center: .zero,
          width: MomentPen.cardWidth,
          height: MomentPen.cardHeight,
        );
        final line =
            (Path()..addRRect(
                  RRect.fromRectAndRadius(edge, const Radius.circular(5)),
                ))
                .computeMetrics()
                .single;
        return PowerGlow(
          power,
          edge: edge,
          spots: [
            for (var i = 0; i <= 160; i++)
              if (line.getTangentForOffset(line.length * (i % 160) / 160)
                  case final spot?)
                (
                  at: spot.position,
                  out: Offset(spot.vector.dy, -spot.vector.dx),
                ),
          ],
          reach: isLarge ? 34 : 20,
          line: const Color(0x00000000),
        );
      }();

  /// The power bursts out around a card, as strong as [strength].
  void burst(
    Offset at,
    double strength, {
    double width = MomentPen.cardWidth,
    bool isLarge = false,
    double turn = 0,
  }) {
    if (strength <= 0.02) return;
    pen
      ..glow(at, width * 1.25 * strength, power.color, 0.55 * strength)
      ..placed(
        at,
        turn: turn,
        scale: width / MomentPen.cardWidth,
        () => _burstOf(
          power,
          isLarge: isLarge,
        ).paint(_canvas, time / 1000, math.min(1, strength)),
      );
  }

  /// The arrow of the power, [part] of the way from one place to another, and
  /// [alpha] of it left.
  void bolt(Offset from, Offset to, double part, [double alpha = 1]) {
    if (part <= 0 || alpha <= 0 || (to - from).distance < 20) return;
    Rect card(Offset at) => Rect.fromCenter(
      center: at,
      width: MomentPen.cardWidth,
      height: MomentPen.cardHeight,
    );
    final isClear = alpha < 1;
    if (isClear) {
      _canvas.saveLayer(null, Paint()..color = _white.withValues(alpha: alpha));
    }
    AttackArrowPainter(
      from: () => card(from),
      to: () => card(to),
      progress: AlwaysStoppedAnimation(part),
      moves: const AlwaysStoppedAnimation(0),
      clock: AlwaysStoppedAnimation(time / 1000),
      isSure: true,
      style: ArrowStyle.values.firstWhere((style) => style.power == power),
      color: .own,
      pixelRatio: 2,
    ).paint(_canvas, pen.boards.size);
    if (isClear) _canvas.restore();
  }

  /// The power takes a card away. [gone] goes from 0 to 1, and backwards when
  /// the power brings the card.
  void take(
    CardDrawing drawing,
    Offset at,
    double gone, {
    double width = MomentPen.cardWidth,
  }) {
    void card([CardPose pose = const CardPose(), Offset by = Offset.zero]) =>
        pen.card(drawing, at + by, width: width, pose: pose);
    if (gone <= 0) return card();
    if (gone >= 1) return;
    final wide = width / MomentPen.cardWidth;
    final size = Size(
      width,
      width * MomentPen.cardHeight / MomentPen.cardWidth,
    );
    final (deep, body, light) = _tones;
    final late = _part(gone, 0.4, 1);
    final early = _part(gone, 0, 0.35);
    CardPose tinted(Color color, double strength) =>
        CardPose(tint: color, tinted: strength);
    final shiver = Offset(
      2.5 * wide * math.sin(time * 0.09) * early * (1 - late),
      0,
    );
    switch (power) {
      case .fire || .magma:
        _burn(drawing, at, gone, size);
      case .water:
        _wash(drawing, at, gone, size);
      case .slash:
        pen.halves(
          drawing,
          at,
          40 * Curves.easeOut.transform(_part(gone, 0.28, 1)),
          width: width,
          pose: CardPose(alpha: 1 - _part(gone, 0.6, 1)),
        );
        for (final (turn, begin) in const [(-0.42, 0.0), (0.7, 0.12)]) {
          pen.slash(at, turn, 110 * wide, _part(gone, begin, begin + 0.4));
        }
      case .strings:
        _cutToStrips(drawing, at, gone, size);
      case .darkness:
        final way = Curves.easeIn.transform(_part(gone, 0.12, 0.85));
        final hole = math.sin(math.pi * _part(gone, 0, 1));
        pen
          ..dot(at, 62 * wide * hole + 3, deep)
          ..dot(at, 62 * wide * hole, body);
        for (var i = 0; i < 7; i++) {
          final far = 1.4 - 0.7 * ((time * 0.002 + _chance(i)) % 1);
          final turn = i / 7 * 2 * math.pi - time * 0.006;
          _canvas.drawArc(
            Rect.fromCircle(center: at, radius: 58 * wide * hole * far),
            turn,
            0.8,
            false,
            _line(i.isEven ? deep : light, 3 * wide),
          );
        }
        card(
          CardPose(
            size: 1 - way,
            turn: way * 3.2,
            tint: body,
            tinted: way * 0.8,
          ),
        );
      case .rubber:
        // Hit so hard that it is pressed together, and flies off.
        final hit = math.sin(math.pi * _part(gone, 0, 0.4));
        final off = Curves.easeIn.transform(_part(gone, 0.4, 1));
        card(
          CardPose(
            press: 1 - 0.35 * hit + 0.5 * off,
            size: 1 + 0.15 * hit - 0.55 * off,
            turn: off * 5,
            alpha: 1 - _part(gone, 0.85, 1),
          ),
          Offset(70 * off, -190 * off) * wide,
        );
        pen.ring(
          at,
          (30 + 80 * _part(gone, 0.05, 0.6)) * wide,
          10 * (1 - _part(gone, 0.05, 0.6)),
          _white,
          1 - _part(gone, 0.3, 0.6),
        );
      case .poison:
        // It melts down to a puddle.
        final way = Curves.easeIn.transform(_part(gone, 0.15, 0.9));
        final foot = size.height / 2;
        final left = 1 - _part(gone, 0.85, 1);
        _canvas.drawOval(
          Rect.fromCenter(
            center: at + Offset(0, foot),
            width: size.width * (0.7 + 0.8 * way),
            height: 22 * wide * way,
          ),
          Paint()..color = body.withValues(alpha: left),
        );
        card(
          CardPose(
            press: 1 - 0.92 * way,
            size: 1 + 0.12 * way,
            tint: body,
            tinted: 0.75 * _part(gone, 0, 0.6),
            alpha: left,
          ),
          Offset(0, foot * way),
        );
        for (var i = 0; i < 9; i++) {
          final rise = (time * 0.0014 + _chance(i)) % 1;
          pen.ring(
            at +
                Offset(
                  (_chance(i + 3) - 0.5) * size.width,
                  foot - 70 * wide * rise,
                ),
            (3 + 5 * _chance(i + 7)) * wide,
            2 * wide,
            i.isEven ? light : body,
            (1 - rise) * way * left,
          );
        }
      case .ice || .metal || .quake:
        final tint = switch (power) {
          .ice => const Color(0xFFBFEAFF),
          .metal => body,
          _ => _white,
        };
        if (gone < 0.4) {
          card(tinted(tint, 0.75 * early), shiver);
          if (power == .quake) pen.cracks(at, early);
          break;
        }
        final off = Curves.easeOut.transform(late);
        _pieces(drawing, at, size, tinted(tint, 0.75), (3, 4), (i, middle) {
          final pull = power == .metal
              // All to one side, as if something pulled at them.
              ? Offset(middle.dx * 60 + 150 * late * late, middle.dy * 60 * off)
              : Offset(
                  middle.dx * 190 * off,
                  middle.dy * 150 * off + 90 * late * late,
                );
          return (
            by: pull * wide,
            turn: (_chance(i) - 0.5) * 5 * late,
            size: 1 - 0.3 * late,
            alpha: 1 - late * late,
          );
        });
      case .sand || .hearts:
        final tint = power == .sand ? body : _stone;
        final pose = CardPose(
          gray: power == .sand ? 0 : early,
          tint: tint,
          tinted: (power == .sand ? 0.7 : 0.35) * early,
        );
        if (gone < 0.4) {
          card(pose, shiver);
          break;
        }
        _pieces(drawing, at, size, pose, (4, 5), (i, middle) {
          final fall = math
              .max(0, late * 1.5 - (0.5 - middle.dy) * 0.4 - _chance(i) * 0.1)
              .toDouble();
          return (
            by:
                Offset(
                  middle.dx * 34 * fall + (power == .sand ? 80 * fall : 0),
                  (power == .sand ? 60 : 130) * fall * fall,
                ) *
                wide,
            turn: (_chance(i) - 0.5) * 2 * fall,
            size: power == .sand ? 1 / (1 + fall) : 1,
            alpha: 1 - math.min(1, fall) * math.min(1, fall),
          );
        });
      case .aura || .lightning || .smoke:
        final isBolt = power != .smoke;
        final flash = (time ~/ 50).isEven ? _white : body;
        if (gone < 0.4) {
          card(tinted(isBolt ? flash : light, 0.75 * early), shiver);
          break;
        }
        _pieces(
          drawing,
          at,
          size,
          tinted(isBolt ? body : light, 0.55),
          (4, 5),
          (i, middle) => (
            by:
                Offset(
                  middle.dx * 70 * late + (_chance(i) - 0.5) * 60 * late,
                  -(40 + 90 * _chance(i + 2)) * late,
                ) *
                wide,
            turn: (_chance(i) - 0.5) * 3 * late,
            size: isBolt ? 1 - 0.6 * late : 1 + 0.4 * late,
            alpha: 1 - late,
          ),
        );
      case .petals || .music:
        if (gone < 0.25) {
          card(tinted(body, 0.6 * _part(gone, 0, 0.25)), shiver);
          break;
        }
        final off = _part(gone, 0.25, 1);
        _pieces(drawing, at, size, tinted(body, 0.6), (4, 5), (i, middle) {
          final own = math.max(0, off * 1.4 - 0.4 * _chance(i + 5)).toDouble();
          return (
            by:
                Offset(
                  middle.dx * 80 * own + 22 * math.sin(own * 7 + i),
                  -110 * own * (0.5 + _chance(i + 2)),
                ) *
                wide,
            turn: (_chance(i) - 0.5) * 7 * own,
            size: 1 - 0.7 * math.min(1, own),
            alpha: 1 - math.min(1, own),
          );
        });
      case .room:
        // Cut in blocks that change their places.
        final open = Curves.easeOut.transform(early);
        final left = 1 - _part(gone, 0.75, 1);
        pen
          ..dot(at, 92 * wide * open, body, 0.28 * left)
          ..ring(at, 92 * wide * open, 3 * wide, light, left);
        if (gone < 0.35) {
          card();
          break;
        }
        final way = Curves.easeInOut.transform(_part(gone, 0.35, 0.8));
        _blocks(drawing, at, size, (i, middle) {
          final to = Offset.fromDirection(_chance(i) * 2 * math.pi, 46);
          return (
            by: (to * way + middle * 30 * way) * wide,
            turn: (i.isEven ? 1 : -1) * way * math.pi / 2,
            size: 1 - 0.35 * way,
            alpha: left,
          );
        });
    }
  }

  static Paint _line(Color color, double width) => Paint()
    ..color = color
    ..style = .stroke
    ..strokeWidth = width
    ..strokeCap = .round;

  /// Burns from the lower edge to the upper one.
  void _burn(CardDrawing drawing, Offset at, double gone, Size size) {
    final wide = size.width / MomentPen.cardWidth;
    final foot = at.dy + size.height / 2 - (size.height + 10) * gone;
    double edge(int i) => foot + 4 * wide * math.sin(i * 1.9 + time * 0.012);
    final (left, step) = (at.dx - size.width * 0.6, size.width * 0.12);
    _canvas
      ..save()
      ..clipPath(
        Path()..addPolygon([
          Offset(at.dx - size.width, at.dy - size.height),
          for (var i = 0; i <= 10; i++) Offset(left + step * i, edge(i)),
          Offset(at.dx + size.width, at.dy - size.height),
        ], true),
      );
    pen.card(drawing, at, width: size.width);
    _canvas.restore();
    final (_, _, light) = _tones;
    final high = math.sin(math.pi * _part(gone, -0.15, 1.1));
    for (var i = 0; i < 9; i++) {
      _flame(
        Offset(at.dx + size.width * ((i + 0.5) / 9 - 0.5), edge(i) + 6 * wide),
        (i - 4) * 0.05,
        (26 + 20 * _chance(i)) *
            wide *
            high *
            (1 + 0.2 * math.sin(time * 0.02 + i)),
        9 * wide,
      );
      final rise = (time * 0.0016 + _chance(i)) % 1;
      pen.dot(
        Offset(
          at.dx + (_chance(i + 3) - 0.5) * size.width,
          foot - 60 * wide * rise,
        ),
        2.6 * wide,
        light,
        high * (1 - rise),
      );
    }
  }

  /// A flame on its foot, which leans by [turn].
  void _flame(Offset foot, double turn, double high, double half) {
    if (high <= 1) return;
    pen.placed(foot, turn: turn, () {
      final (deep, body, light) = _tones;
      for (final (color, part) in [(deep, 1.0), (body, 0.72), (light, 0.42)]) {
        final (h, w) = (high * part, half * part);
        _canvas.drawPath(
          Path()
            ..moveTo(0, h * 0.12)
            ..cubicTo(-w * 1.3, h * 0.05, -w, -h * 0.45, 0, -h)
            ..cubicTo(w, -h * 0.45, w * 1.3, h * 0.05, 0, h * 0.12)
            ..close(),
          Paint()..color = color,
        );
      }
    });
  }

  /// A wave goes over it and takes it along.
  void _wash(CardDrawing drawing, Offset at, double gone, Size size) {
    final wide = size.width / MomentPen.cardWidth;
    final (deep, body, light) = _tones;
    final front = at.dx + size.width * (1.3 * gone - 0.65);
    final top = at.dy - size.height * 0.6;
    double edge(int i) => front + 7 * wide * math.sin(i * 0.9 + time * 0.012);
    List<Offset> wave(double by) => [
      for (var i = 0; i <= 12; i++)
        Offset(edge(i) + by, top + size.height * 0.1 * i),
    ];
    final right = at.dx + size.width;
    _canvas
      ..save()
      ..clipPath(
        Path()..addPolygon([
          ...wave(0),
          Offset(right, top + size.height * 1.2),
          Offset(right, top),
        ], true),
      );
    pen.card(drawing, at + Offset(10 * wide * gone, 0), width: size.width);
    _canvas.restore();
    final high = math.sin(math.pi * gone);
    for (final (color, by) in [(deep, 26.0), (body, 17.0), (light, 6.0)]) {
      _canvas.drawPath(
        Path()..addPolygon([
          ...wave(3 * wide),
          ...wave(-by * wide * high).reversed,
        ], true),
        Paint()..color = color.withValues(alpha: math.min(1, 3 * high)),
      );
    }
    for (var i = 0; i < 12; i++) {
      final fly = (time * 0.002 + _chance(i)) % 1;
      pen.dot(
        Offset(
          front + (10 + 34 * fly) * wide,
          at.dy +
              (_chance(i + 4) - 0.5) * size.height +
              (30 * fly * fly - 26 * fly) * wide,
        ),
        (2 + 3 * _chance(i + 8)) * wide,
        i.isEven ? light : body,
        high * (1 - fly),
      );
    }
  }

  /// Threads cut it to strips, which fall one after the other.
  void _cutToStrips(CardDrawing drawing, Offset at, double gone, Size size) {
    const count = 6;
    final wide = size.width / MomentPen.cardWidth;
    final high = size.height / count;
    final (deep, body, _) = _tones;
    final cut = _part(gone, 0, 0.3);
    final all = Rect.fromCenter(
      center: at,
      width: size.width * 1.3,
      height: size.height * 1.2,
    );
    for (var i = 0; i < count; i++) {
      final off = Curves.easeIn.transform(
        _part(
          gone,
          0.3 + 0.05 * (count - 1 - i),
          0.75 + 0.05 * (count - 1 - i),
        ),
      );
      final top = i == 0 ? all.top : at.dy - size.height / 2 + high * i;
      final foot = i == count - 1
          ? all.bottom
          : at.dy - size.height / 2 + high * (i + 1);
      final lean = 9 * wide;
      _canvas
        ..save()
        ..translate((i.isEven ? 1 : -1) * 38 * wide * off, 70 * wide * off)
        ..clipPath(
          Path()..addPolygon([
            Offset(all.left, top + (i == 0 ? 0 : lean)),
            Offset(all.right, top - (i == 0 ? 0 : lean)),
            Offset(all.right, foot - (i == count - 1 ? 0 : lean)),
            Offset(all.left, foot + (i == count - 1 ? 0 : lean)),
          ], true),
        );
      pen.card(
        drawing,
        at,
        width: size.width,
        pose: CardPose(alpha: 1 - off),
      );
      _canvas.restore();
      if (i == 0) continue;
      final reach = 85 * wide;
      final (from, to) = (
        Offset(at.dx - reach, top + lean * reach / (size.width * 0.65)),
        Offset(at.dx + reach, top - lean * reach / (size.width * 0.65)),
      );
      final end = Offset.lerp(from, to, _part(cut, i * 0.1, 0.5 + i * 0.1))!;
      final left = 1 - _part(gone, 0.4, 0.6);
      if (left <= 0 || end == from) continue;
      _canvas
        ..drawLine(from, end, _line(deep.withValues(alpha: left), 4 * wide))
        ..drawLine(from, end, _line(body.withValues(alpha: left), 1.8 * wide));
    }
  }

  /// The card in triangles, each of which goes its own way. [move] gets its
  /// number and its middle, as parts of the width from the middle of the card.
  void _pieces(
    CardDrawing drawing,
    Offset at,
    Size size,
    CardPose pose,
    (int, int) cells,
    _Move move,
  ) {
    final (columns, rows) = cells;
    Offset corner(int i, int j) {
      double shift(int seed, bool isInside) =>
          isInside ? (_chance(seed) - 0.5) * 0.8 : 0;
      return Offset(
        ((i + shift(i * 7 + j * 13, i > 0 && i < columns)) / columns - 0.5) *
            size.width,
        ((j + shift(i * 5 + j * 17, j > 0 && j < rows)) / rows - 0.5) *
            size.height,
      );
    }

    var count = 0;
    for (var j = 0; j < rows; j++) {
      for (var i = 0; i < columns; i++) {
        final (a, b) = (corner(i + 1, j), corner(i, j + 1));
        for (final other in [corner(i, j), corner(i + 1, j + 1)]) {
          _piece(drawing, at, size, pose, [other, a, b], count++, move);
        }
      }
    }
  }

  void _blocks(CardDrawing drawing, Offset at, Size size, _Move move) {
    const columns = 3;
    const rows = 4;
    for (var i = 0; i < columns * rows; i++) {
      final box = Rect.fromLTWH(
        (i % columns / columns - 0.5) * size.width,
        (i ~/ columns / rows - 0.5) * size.height,
        size.width / columns,
        size.height / rows,
      );
      _piece(
        drawing,
        at,
        size,
        const CardPose(),
        [box.topLeft, box.topRight, box.bottomRight, box.bottomLeft],
        i,
        move,
      );
    }
  }

  void _piece(
    CardDrawing drawing,
    Offset at,
    Size size,
    CardPose pose,
    List<Offset> corners,
    int index,
    _Move move,
  ) {
    final middle = corners.reduce((a, b) => a + b) / corners.length.toDouble();
    final (:by, :turn, size: scale, :alpha) = move(index, middle / size.width);
    if (alpha <= 0.02) return;
    pen.placed(at + middle + by, turn: turn, scale: scale, () {
      _canvas
        ..translate(-middle.dx, -middle.dy)
        ..clipPath(Path()..addPolygon(corners, true));
      pen.card(
        drawing,
        .zero,
        width: size.width,
        pose: CardPose(
          gray: pose.gray,
          tint: pose.tint,
          tinted: pose.tinted,
          alpha: alpha,
        ),
      );
    });
  }
}

typedef _Move = ({Offset by, double turn, double size, double alpha}) Function(
  int index,
  Offset middle,
);
