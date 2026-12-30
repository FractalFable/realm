import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import '../look/player_look.dart';
import 'band_mesh.dart';
import 'edge_shapes.dart';
import 'energy_pool_art.dart';

/// Energy that a player got from its deck or returned to it.
@immutable
class const EnergyMove({
  required final bool isGain,

  /// How much it was.
  required final int amount,

  /// What is in the deck afterwards.
  required final int left,

  /// Whether it arrived rested, or was rested when it left.
  final bool isRested = false,
});

/// Where the things are that an [EnergyMove] is about.
@immutable
class const EnergyMovePlaces({
  /// The Energy of the player, with its number.
  required final Rect energy,

  /// The picture of it, if there is one.
  required final Rect? picture,

  /// The side of the table that belongs to the player.
  required final Rect side,

  /// Whether that is the one at the bottom.
  required final bool isMine,
});

/// Paints one moment of an [EnergyMove].
///
/// A gain is golden and goes outward. A return is dark and red, and something
/// breaks.
class const EnergyMovePainter({
  required final EnergyMoveStyle style,
  required final EnergyMove move,
  required final EnergyMovePlaces places,

  /// How much is active at this moment, and how much is in play.
  required final int active,
  required final int total,

  /// The pool that the player sees.
  required final EnergyGiving look,

  /// What stands below the deck, before the number.
  required final String deckLabel,

  /// How far it is, from 0 to 1.
  required final double progress,
}) extends CustomPainter {
  static Duration timeOf(EnergyMoveStyle style) => switch (style) {
    .bang => const Duration(milliseconds: 1650),
    .board => const Duration(milliseconds: 1800),
    .deck => const Duration(milliseconds: 2050),
  };

  /// More cards than this do not leave the deck one by one.
  static const _mostCards = 4;

  double get _now => progress * timeOf(style).inMilliseconds;

  /// How far something is that goes on between two milliseconds.
  double _at(double begin, double end, [Curve curve = Curves.linear]) =>
      curve.transform(((_now - begin) / (end - begin)).clamp(0, 1));

  /// Up and down again, for a while after [begin].
  double _pulse(double begin, [double time = 380]) =>
      math.sin(math.pi * _at(begin, begin + time, Curves.easeOutQuad));

  Color get _tone => move.isGain ? InkColors.yellow : InkColors.coral;

  Rect get _art => places.picture ?? places.energy;

  /// How large what happens at the Energy is. That of the opponent is smaller.
  double get _scale =>
      math.sqrt((places.picture?.width ?? 44) / 104).clamp(0.55, 1.1);

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0 || progress >= 1) return;
    switch (style) {
      case .bang:
        _paintBang(canvas, size);
      case .board:
        _paintBoard(canvas);
      case .deck:
        _paintDeck(canvas, size);
    }
  }

  void _paintBang(Canvas canvas, Size size) {
    const hit = 260.0;
    final scale = _scale;
    final middle = _art.center + Offset(12 * scale, 0);
    final off = _at(1330, 1600, Curves.easeInCubic);
    if (move.isGain) {
      _rays(
        canvas,
        middle,
        90 * scale,
        300 * scale,
        _at(hit, 900, Curves.easeOutCubic),
        InkColors.white,
      );
      final grown = _at(hit, hit + 260, Curves.easeOutBack) * (1 - off);
      _burst(canvas, middle, 128 * scale * grown, InkColors.white);
      _burst(canvas, middle, 104 * scale * grown, InkColors.yellow);
      if (grown > 0) {
        _energy(canvas, 1 + 0.35 * _pulse(hit, 420), isGray: false);
      }
    } else {
      final pull = _at(20, 720, Curves.easeInOut);
      _rays(canvas, middle, 290 * scale, 70 * scale, pull, InkColors.coral);
      final grown =
          _at(hit - 80, hit + 80, Curves.easeOutBack) *
          (1.12 - 0.12 * _at(hit, 700)) *
          (1 - off);
      _burst(canvas, middle, 118 * scale * grown, InkColors.coral);
      _burst(canvas, middle, 108 * scale * grown, InkColors.ink);
      if (grown > 0) {
        _energy(canvas, 1 - 0.22 * _pulse(hit, 700), isGray: true);
      }
      _shreds(canvas, middle, _at(hit, 1250), 120 * scale);
    }
    _sign(canvas, size, hit + 110, 1380);
  }

  /// The Energy again, on top of what is behind it now.
  void _energy(Canvas canvas, double scale, {required bool isGray}) {
    final energy = places.energy;
    final picture = places.picture;
    final art = Rect.fromCenter(
      center: _art.center,
      width: (picture?.width ?? 48) * scale,
      height: (picture?.height ?? 32) * scale,
    );
    // The same as it is on the table. A button has no picture.
    paintEnergyPool(
      canvas,
      picture == null ? art.shift(const Offset(0, -9)) : art,
      look: look.hasPool ? look : .boom,
      count: active,
      total: total,
      isGray: isGray,
    );
    final number = picture == null
        ? energy.center + const Offset(0, 18)
        : energy.bottom - picture.bottom > 14
        ? Offset(energy.center.dx, (picture.bottom + energy.bottom) / 2)
        : Offset((picture.right + energy.right) / 2, energy.center.dy);
    _text(
      canvas,
      '$active/$total',
      number,
      picture == null ? 18 : 22 + 10 * _scale,
      _tone,
      family: RealmTexts.sans,
    );
  }

  void _paintBoard(Canvas canvas) {
    const hit = 330.0;
    final side = places.side;
    final scale = math.min(side.height / 362, side.width / 620);
    final middle = side.center - Offset(80 * scale, 0);
    final open =
        _at(0, 220, Curves.easeOutCubic) * (1 - _at(1540, 1790, Curves.easeIn));
    final half = side.height * 0.4 * open;
    final lean = side.height * 0.07;
    final shake = _now > hit && _now < 560
        ? 5 * scale * math.sin(_now / 11) * (1 - _at(hit, 560))
        : 0.0;
    final corners = [
      side.centerLeft + Offset(0, lean - half + shake),
      side.centerRight + Offset(0, -lean - half + shake),
      side.centerRight + Offset(0, half - lean + shake),
      side.centerLeft + Offset(0, half + lean + shake),
    ];
    final band = Path()..addPolygon(corners, true);
    final edge = _line(_tone, math.max(2, 6 * scale));
    canvas
      ..save()
      ..clipPath(band)
      ..drawPath(
        band,
        Paint()
          ..color = move.isGain
              ? const Color(0xE62A0F12)
              : const Color(0xE60C0607),
      );
    _dots(canvas, side);
    _rays(
      canvas,
      side.center,
      side.width * 0.16,
      side.width * 0.6,
      _at(hit, 1000, Curves.easeOutCubic),
      move.isGain ? InkColors.white : InkColors.coral,
      count: 60,
    );
    final size =
        (3.1 - 1.48 * _at(100, hit, Curves.easeOutCubic)) *
        scale *
        (1 + 0.08 * _pulse(hit, 200));
    if (_now > 100 && !move.isGain) _cutWord(canvas, middle, size, scale);
    canvas
      ..restore()
      ..drawLine(corners[0], corners[1], edge)
      ..drawLine(corners[3], corners[2], edge);
    const leave = 1450.0;
    if (_now > 100 && move.isGain) {
      // It goes to where the Energy is.
      final way = _at(leave, 1780, Curves.easeInOutCubic);
      canvas
        ..save()
        ..clipRect(side.expandToInclude(places.energy.inflate(20)));
      final at = Offset.lerp(middle, _art.center, way)!;
      final end = (places.picture?.width ?? 44) / boomSize.width;
      _turned(
        canvas,
        at,
        -0.05 * (1 - way),
        () => paintBoom(canvas, .zero, size + (end - size) * way),
      );
      canvas.restore();
    }
    final grown = _at(hit, hit + 240, Curves.easeOutBack);
    final fade = 1 - _at(leave, 1640);
    if (grown > 0 && fade > 0) {
      _text(
        canvas,
        _amount,
        side.center + Offset(190 * scale, 0),
        190 * scale * grown,
        _tone,
        alpha: fade,
      );
    }
  }

  void _cutWord(Canvas canvas, Offset middle, double size, double scale) {
    const cut = 820.0;
    final apart = _at(cut, 1100, Curves.easeOutCubic) * 26 * scale;
    final fall = _at(cut, 1700, Curves.easeInCubic);
    for (final side in const [-1, 1]) {
      canvas
        ..save()
        ..translate(
          middle.dx + apart * 1.6 * side,
          middle.dy + apart * 0.35 * side + fall * places.side.height,
        )
        ..rotate(-0.05 + fall * 0.5 * side)
        ..scale(size)
        ..clipPath(
          Path()..addPolygon([
            const Offset(30, -90),
            const Offset(-40, 90),
            Offset(-40.0 + 260 * side, 90),
            Offset(30.0 + 260 * side, -90),
          ], true),
        );
      paintBoom(canvas, .zero, 1, colors: _now > cut ? .gray : .fire);
      canvas.restore();
    }
    final gone = _at(cut, cut + 160);
    if (_now > cut - 110 && gone < 1) {
      Offset on(double p) =>
          middle + Offset(75 - 165 * p, -190 + 380 * p) * scale;
      canvas.drawLine(
        on(gone),
        on(_at(cut - 110, cut)),
        _line(InkColors.white, 12 * scale * (1 - gone)),
      );
    }
    _shreds(canvas, middle, _at(cut, 1650), 190 * scale, count: 20);
  }

  /// The dots of cheap print, larger towards both ends.
  void _dots(Canvas canvas, Rect side) {
    final step = math.max(12, side.width / 120).toDouble();
    final color = move.isGain
        ? const Color(0xFFA5271D)
        : const Color(0xFF453A39);
    for (var column = 0; column * step < side.width; column++) {
      final x = side.left + column * step;
      final wide = (x - side.center.dx).abs() / side.width * 2.2 * step;
      if (wide < 1.5) continue;
      canvas.drawPoints(
        .points,
        [
          for (
            var y = side.top + (column.isOdd ? step : 0);
            y < side.bottom;
            y += step * 2
          )
            Offset(x, y),
        ],
        Paint()
          ..color = color
          ..strokeCap = .round
          ..strokeWidth = math.min(wide, step * 1.3),
      );
    }
  }

  void _paintDeck(Canvas canvas, Size size) {
    final shown = math.min(move.amount, _mostCards);
    final pace = math.min(240, 480 / math.max(1, shown));
    final first = move.isGain ? 920.0 : 960.0;
    const flight = 560.0;
    final ends = [for (var i = 0; i < shown; i++) first + i * pace];
    final last = ends.last;
    final width = (places.side.height * 0.26).clamp(40, 96) * _scale;
    final card = Size(width, width * 1.4);
    final home = _deckPlace(size, card);
    final isLeft = home.dx < size.width / 2;
    final slide =
        _at(0, 280, Curves.easeOutCubic) * (1 - _at(1750, 2040, Curves.easeIn));
    final deck = home + Offset((isLeft ? -1 : 1) * width * 2 * (1 - slide), 0);

    // What has left it, or is back. The last one brings all that is not shown.
    final moved = ends.where((end) {
      return _now > (move.isGain ? end - flight : end);
    }).length;
    final counted = moved == shown ? move.amount : moved;
    final left = move.isGain
        ? move.left + move.amount - counted
        : move.left - move.amount + counted;
    final top = _pile(canvas, deck, card, left);
    final pulse = ends.fold<double>(
      0,
      (most, end) =>
          math.max(most, _pulse(move.isGain ? end - flight : end, 320)),
    );
    _label(
      canvas,
      '$deckLabel $left',
      deck + Offset(0, card.height / 2 + 6 + 6 * _scale),
      13 + 6 * _scale,
      pulse > 0.05 ? _tone : InkColors.white,
    );

    for (final end in ends) {
      final way = _at(end - flight, end, Curves.easeInOutCubic);
      if (way <= 0 || way >= 1) continue;
      final from = move.isGain ? top : _art.center;
      final to = move.isGain ? _art.center : top;
      final arc = math.sin(math.pi * way);
      final near = move.isGain ? way : 1 - way;
      // From -1, its back, to 1, its face.
      final turn = -math.cos(
        math.pi * ((near - 0.1) / 0.45).clamp(0, 1).toDouble(),
      );
      final rest = move.isRested
          ? ((near - 0.6) / 0.35).clamp(0, 1) * math.pi / 2
          : 0.0;
      final scale =
          (1 + 0.75 * arc) * (1 - 0.55 * Curves.easeInCubic.transform(near));
      canvas
        ..save()
        ..translate(
          from.dx +
              (to.dx - from.dx) * way +
              arc * width * (isLeft ? 1.6 : -1.6),
          from.dy + (to.dy - from.dy) * way,
        )
        ..rotate(rest)
        ..scale(scale * math.max(0.04, turn.abs()), scale);
      turn < 0 ? _cardBack(canvas, card) : _cardFace(canvas, card);
      canvas.restore();
    }
    if (move.isGain) {
      for (final end in ends) {
        _rays(
          canvas,
          _art.center,
          50 * _scale,
          170 * _scale,
          _at(end, end + 380, Curves.easeOutCubic),
          InkColors.yellow,
        );
      }
    }
    _sign(canvas, size, move.isGain ? last : first - flight, 1800);
  }

  /// Beside the cards, or where it hides the fewest of them for a moment.
  Offset _deckPlace(Size page, Size card) {
    final Rect(:center, :top, :bottom) = places.energy;
    final x = center.dx.clamp(
      math.min(card.width * 0.65, page.width / 2),
      math.max(page.width - card.width * 0.65, page.width / 2),
    );
    // With what stands below it.
    final need = card.height / 2 + 26;
    final isAtEdge =
        center.dy > places.side.top && center.dy < places.side.bottom;
    final y = places.isMine
        ? isAtEdge && places.side.bottom + need * 2 < page.height
              ? places.side.bottom + card.height / 2 + 6
              : top - need
        : bottom + card.height / 2 + 6;
    return Offset(
      x.toDouble(),
      y.clamp(need - 20, math.max(need - 20, page.height - need)).toDouble(),
    );
  }

  /// Paints a pile of [count] cards, and returns where the highest one is.
  Offset _pile(Canvas canvas, Offset at, Size card, int count) {
    final high = math.min(count, 6);
    if (high == 0) return at;
    final step = card.width * 0.026;
    for (var i = 0; i < high; i++) {
      canvas
        ..save()
        ..translate(at.dx + i * step, at.dy - i * step);
      i == high - 1 ? _cardBack(canvas, card) : _paper(canvas, card);
      canvas.restore();
    }
    return at + Offset(high - 1, 1 - high.toDouble()) * step;
  }

  RRect _paper(Canvas canvas, Size card) {
    final edge = RRect.fromRectAndRadius(
      Rect.fromCenter(center: .zero, width: card.width, height: card.height),
      Radius.circular(card.width * 0.06),
    );
    canvas
      ..drawRRect(edge, Paint()..color = InkColors.white)
      ..drawRRect(edge, _line(InkColors.ink, 2.5));
    return edge.deflate(card.width * 0.07);
  }

  void _cardBack(Canvas canvas, Size card) {
    canvas.drawRRect(_paper(canvas, card), Paint()..color = InkColors.ink);
    _turned(
      canvas,
      .zero,
      -0.35,
      () => paintBoom(canvas, .zero, card.width / 250, colors: .gold),
    );
  }

  void _cardFace(Canvas canvas, Size card) {
    final inner = _paper(canvas, card);
    canvas
      ..save()
      ..clipRRect(inner);
    _rays(
      canvas,
      .zero,
      card.width * 0.42,
      card.width * 1.1,
      0.5,
      InkColors.ink,
      count: 26,
    );
    canvas
      ..restore()
      ..drawRRect(inner, _line(InkColors.ink, card.width * 0.025));
    _turned(
      canvas,
      .zero,
      -0.35,
      () => paintBoom(canvas, .zero, card.width / 215, colors: .ink),
    );
  }

  String get _amount => '${move.isGain ? '+' : '−'}${move.amount}';

  /// How much it was, on a plate beside the Energy, from [begin] to [end].
  void _sign(Canvas canvas, Size page, double begin, double end) {
    final grown =
        _at(begin, begin + 230, Curves.easeOutBack) * (1 - _at(end, end + 200));
    if (grown <= 0) return;
    final size = 24 + 40 * _scale;
    final text = _layout(_amount, size, Paint()..color = _tone);
    final w = text.width / 2 + size * 0.32;
    final h = size * 0.6;
    final reach = w + size * 0.3;
    // Towards the middle of the table.
    final isLeft = _art.center.dx < page.width / 2;
    final x = isLeft ? _art.right + reach : _art.left - reach;
    final y = _art.center.dy - (places.isMine ? 46 * _scale : 0);
    final at = Offset(
      x.clamp(reach, math.max(reach, page.width - reach)),
      y.clamp(h * 1.2, math.max(h * 1.2, page.height - h * 1.2)),
    );
    final plate = Path()
      ..addPolygon([
        Offset(-w, -h * 0.9),
        Offset(w + size * 0.16, -h),
        Offset(w, h),
        Offset(-w - size * 0.16, h * 0.92),
      ], true);
    _turned(canvas, at, -0.06, () {
      canvas
        ..scale(grown)
        ..save()
        ..translate(size * 0.06, size * 0.08)
        ..rotate(0.03)
        ..drawPath(plate, _line(InkColors.white, size * 0.16))
        ..drawPath(plate, Paint()..color = _tone)
        ..restore()
        ..drawPath(plate, Paint()..color = InkColors.ink);
      text.paint(canvas, Offset(-text.width / 2, -text.height / 2));
    });
    text.dispose();
  }

  void _label(
    Canvas canvas,
    String words,
    Offset at,
    double size,
    Color color,
  ) {
    final text = _layout(
      words,
      size,
      Paint()..color = color,
      family: RealmTexts.sans,
    );
    final w = text.width / 2 + size * 0.45;
    // A long word for Energy stays on the page.
    final middle = Offset(math.max(at.dx, w + 6), at.dy);
    canvas.drawPath(
      Path()..addPolygon([
        middle + Offset(-w, -size * 0.72),
        middle + Offset(w + 4, -size * 0.8),
        middle + Offset(w, size * 0.75),
        middle + Offset(-w - 4, size * 0.7),
      ], true),
      Paint()..color = InkColors.ink,
    );
    text
      ..paint(canvas, middle - Offset(text.width / 2, text.height / 2))
      ..dispose();
  }

  /// [words] around [at] with a thick line of ink.
  void _text(
    Canvas canvas,
    String words,
    Offset at,
    double size,
    Color color, {
    String family = RealmTexts.shout,
    double alpha = 1,
  }) {
    final paints = [
      _line(InkColors.ink.withValues(alpha: alpha), size * 0.24),
      Paint()..color = color.withValues(alpha: alpha),
    ];
    for (final paint in paints) {
      final text = _layout(words, size, paint, family: family);
      text
        ..paint(canvas, at - Offset(text.width / 2, text.height / 2))
        ..dispose();
    }
  }

  static TextPainter _layout(
    String words,
    double size,
    Paint paint, {
    String family = RealmTexts.shout,
  }) => TextPainter(
    text: TextSpan(
      text: words,
      style: TextStyle(
        fontFamily: family,
        fontSize: math.max(1, size),
        fontWeight: family == RealmTexts.sans ? .w700 : .w400,
        height: 1,
        leadingDistribution: .even,
        foreground: paint,
      ),
    ),
    textDirection: .ltr,
  )..layout();

  static void _turned(
    Canvas canvas,
    Offset at,
    double angle,
    VoidCallback draw,
  ) {
    canvas
      ..save()
      ..translate(at.dx, at.dy)
      ..rotate(angle);
    draw();
    canvas.restore();
  }

  static void _burst(Canvas canvas, Offset at, double reach, Color color) {
    if (reach < 4) return;
    canvas
      ..save()
      ..translate(at.dx, at.dy)
      ..scale(1.2, 1);
    InkBurst(reach: reach, color: color).paint(canvas, .zero);
    canvas.restore();
  }

  /// Lines of speed around [middle], on their way from [near] to [far].
  static void _rays(
    Canvas canvas,
    Offset middle,
    double near,
    double far,
    double way,
    Color color, {
    int count = 24,
  }) {
    if (way <= 0 || way >= 1) return;
    final length = (far - near).abs() * 0.5 * (1 - (2 * way - 1).abs());
    canvas.drawBands(
      [
        for (var i = 0; i < count; i++)
          if ((
                Offset.fromDirection((i + 0.8 * _odd(i)) / count * 2 * math.pi),
                0.55 + 0.45 * _odd(i + 40),
              )
              case (final out, final part))
            [
              (
                at: middle + out * (near + (far * part - near) * way),
                side: Offset(-out.dy, out.dx),
                left: 0,
                right: 0,
              ),
              (
                at:
                    middle +
                    out * (near + (far * part - near) * way + length * part),
                side: Offset(-out.dy, out.dx),
                left: length * (0.03 + 0.04 * _odd(i + 80)),
                right: length * (0.03 + 0.04 * _odd(i + 80)),
              ),
            ],
      ],
      color,
      feather: 1,
    );
  }

  /// Pieces of torn paper that fly apart and fall.
  static void _shreds(
    Canvas canvas,
    Offset middle,
    double way,
    double reach, {
    int count = 14,
  }) {
    if (way <= 0 || way >= 1) return;
    const colors = [InkColors.white, Color(0xFFB5AFAC), InkColors.coral];
    final piece = Path()
      ..addPolygon(const [
        Offset(-12, -7),
        Offset(9, -10),
        Offset(14, 4),
        Offset(1, 10),
        Offset(-11, 6),
      ], true);
    final out = Curves.easeOutCubic.transform(way);
    for (var i = 0; i < count; i++) {
      final flown = Offset.fromDirection(
        _odd(i) * 2 * math.pi,
        (0.4 + 0.8 * _odd(i + 30)) * reach * out,
      );
      final scale = (1 - way * way) * reach / 100;
      _turned(
        canvas,
        middle + flown + Offset(0, reach * 0.9 * way * way),
        i + way * 7 * (_odd(i + 60) - 0.5),
        () => canvas
          ..scale(scale)
          ..drawPath(piece, _line(InkColors.ink, 4))
          ..drawPath(piece, Paint()..color = colors[i % colors.length]),
      );
    }
  }

  /// A number from 0 to 1 that is always the same for [index].
  static double _odd(int index) {
    final x = math.sin(index * 127.1 + 3.7) * 43758.5;
    return x - x.floorToDouble();
  }

  static Paint _line(Color color, double width) => Paint()
    ..color = color
    ..style = .stroke
    ..strokeWidth = width
    ..strokeJoin = .round;

  // It is above the table, which gets every tap.
  @override
  bool hitTest(Offset position) => false;

  @override
  bool shouldRepaint(EnergyMovePainter old) =>
      old.progress != progress ||
      old.style != style ||
      old.move != move ||
      old.places != places ||
      old.active != active ||
      old.total != total ||
      old.look != look ||
      old.deckLabel != deckLabel;
}
