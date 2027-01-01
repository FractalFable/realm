import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../look/moment_look.dart';
import '../look/power.dart';
import 'edge_shapes.dart';
import 'moment_pen.dart';
import 'power_tricks.dart';

part 'moment_powers.dart';

/// A card in a [MomentScene], and where it lies.
class const MomentCard({
  /// How it looks until it is hit.
  required final CardDrawing before,
  required final Offset at,

  /// How it looks after that, if that is another way.
  final CardDrawing? changed,
  final double width = MomentPen.cardWidth,
}) {
  CardDrawing get after => changed ?? before;
}

/// A place to which a card goes, or from which it comes.
typedef MomentPlace = ({Offset at, double width});

/// A card to which something happens.
class const MomentTarget(
  final MomentCard card, {

  /// Where it goes, if it leaves its place.
  final MomentPlace? goesTo,

  /// Whether it is knocked out, and not only taken away.
  final bool isKnockedOut = false,

  /// What happens to it, in a few words, such as "−3000".
  final String? label,

  /// Whether that is good for it.
  final bool isGood = false,
});

/// All that a [CardMoment] shows, in the units of a [MomentPen].
class const MomentScene({
  required final CardMoment moment,
  required final MomentStyle style,
  required final Rect boards,

  /// How a target is knocked out, if not in [style].
  final MomentStyle? knockOut,

  /// The card that does it, if it can be seen.
  final MomentCard? card,

  /// The card that does an effect, if it is not in play any more. It is shown
  /// at [from] as long as its name is.
  final CardDrawing? gone,

  /// Where [card] comes from, if it moves.
  final MomentPlace? from,

  /// Where [card] goes after it was used.
  final MomentPlace? to,
  final List<MomentTarget> targets = const [],

  /// What is said in large letters.
  final String word = '',

  /// The Energy that [card] gets.
  final List<CardDrawing> energy = const [],

  /// What does it in the style [MomentStyle.power].
  final Power power = .fire,

  /// Whether the side at the bottom does it.
  final bool isMine = true,
}) {
  MomentStyle get _last => knockOut ?? style;

  /// From the player who does it to the other one.
  double get _ahead => isMine ? -1 : 1;

  /// When the first target is hit, or the card is where it has to be, in
  /// milliseconds.
  int get hit => switch ((moment, style)) {
    (_, .plain) => 0,
    (.play, .quiet) => 400,
    (.play, .slam) => 430,
    (.play, .comic) => 200,
    (.effect, .quiet) => 330,
    (.effect, .slam) => 240,
    (.effect, .comic) => 480,
    (.event, .quiet) => 880,
    (.event, .slam) => 230,
    (.event, .comic) => 880,
    (.counter, .quiet) => 330,
    (.counter, .slam) => 200,
    (.counter, .comic) => 330,
    (.block, .slam) => 220,
    (.block, _) => 0,
    (.energy, .quiet) => 300,
    (.energy, .slam) => 170,
    (.energy, .comic) => 260,
    (.play, .power) => 700,
    (.effect, .power) => 470,
    (.event, .power) => 840,
    (.counter, .power) => 420,
    (.energy, .power) => 330,
    // The power has to get there.
    (.knockOut || .life, .power) => from == null ? 0 : 320,
    (.knockOut || .life, _) => 0,
  };

  /// How long a target takes to be gone.
  static int _leaves(MomentStyle style) => switch (style) {
    .plain => 340,
    .quiet => 700,
    .slam => 720,
    .comic => 1050,
    .power => 1000,
  };

  int get _after {
    if (targets.isEmpty) return 0;
    final longest = targets
        .map(
          (target) => target.isKnockedOut
              ? _wait + _leaves(_last)
              : target.goesTo != null
              ? _wait + 340
              : style == .comic
              ? 700
              : 380,
        )
        .reduce(math.max);
    return longest + (targets.length - 1) * _between;
  }

  /// Between the hit and when the target goes.
  int get _wait => moment == .knockOut ? 0 : 220;

  /// From one target to the next.
  static const _between = 60;

  /// How long all of it takes.
  Duration get duration => Duration(
    milliseconds: switch (moment) {
      .play => switch (style) {
        .plain => 340,
        .quiet => 640,
        .slam => 760,
        .comic => 900,
        .power => 950,
      },
      .effect => math.max(style == .comic ? 620 : 520, hit + _after),
      .event => math.max(1000, hit + _after),
      .knockOut => hit + _after,
      .counter => switch (style) {
        .comic => 1000,
        .power => 950,
        _ => 820,
      },
      .block => switch (style) {
        .plain => 240,
        .quiet => 520,
        .slam => 820,
        .comic || .power => 950,
      },
      .life => switch (style) {
        .plain => 480,
        .quiet => 520,
        .slam => 420,
        .comic => 900,
        .power => hit + 460,
      },
      .energy => switch (style) {
        .plain => 560,
        .quiet => 640 + _later(energy.length),
        .slam => 740 + _later(energy.length),
        .comic || .power => 900,
      },
    },
  );

  /// How much later the last of [count] Energy comes than the first.
  int _later(int count) =>
      math.max(0, count - 1) * (style == .slam ? 230 : 100);

  /// When what comes after this can begin.
  Duration get leads => Duration(
    milliseconds: moment == .life
        ? switch (style) {
            .comic => 420,
            .power => hit + 180,
            _ => 80,
          }
        : duration.inMilliseconds * 7 ~/ 10,
  );

  /// How the table shakes after [time] milliseconds.
  Offset shakeAt(double time) {
    if (style != .slam) return .zero;
    final (double start, double strength, double length) = switch (moment) {
      .play => (430, 9, 320),
      .effect => (240, 6, 320),
      .event => (200, 9, 320),
      .knockOut => (0, 8, 320),
      .counter => (200, 7, 320),
      .block => (220, 8, 320),
      .life => (0, 12, 420),
      .energy => (170 + _later(energy.length).toDouble(), 6, 240),
    };
    final part = (time - start) / length;
    if (part < 0 || part >= 1) return .zero;
    final now = math.pow(1 - part, 2) * strength;
    return Offset(
      math.sin(time * 0.09) * now * 0.6,
      math.cos(time * 0.115) * now,
    );
  }
}

/// Paints a [MomentScene].
class MomentPainter extends CustomPainter {
  /// Paints [scene] at [time] in milliseconds, which is below 0 before it
  /// begins. One of its units has the size
  /// [scale] on the screen.
  const MomentPainter({
    required this.scene,
    required this.time,
    required this.scale,
  });

  final MomentScene scene;
  final double time;
  final double scale;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..scale(scale);
    _Play(scene, MomentPen(canvas, boards: scene.boards), time).draw();
    canvas.restore();
  }

  @override
  bool shouldRepaint(MomentPainter old) => true;

  @override
  bool hitTest(Offset position) => false;
}

double _in(double x) => x * x * x;
double _out(double x) => 1 - _in(1 - x);
double _inOut(double x) => x < 0.5 ? 4 * _in(x) : 1 - 4 * _in(1 - x);
double _linear(double x) => x;

/// A little too far, and back.
double _back(double x) =>
    1 + 2.7 * math.pow(x - 1, 3) + 1.7 * math.pow(x - 1, 2);

/// What is drawn for a card, from below to above: no color and no light lies on
/// the picture of a card, and no card on words. Only what flies or cuts is above
/// a card, and the sign of a block, which says something as words do.
enum _Layer { effect, card, words }

class const _Play(
  final MomentScene scene,
  final MomentPen pen,

  /// Milliseconds since it began.
  final double t,
) {
  static const _red = Color(0xFFFF5A48);
  static const _blue = Color(0xFF8FD0FF);
  static const _green = Color(0xFF7EE0A0);
  static const _tau = 2 * math.pi;

  /// How far it is from [begin] to [end].
  double _part(num begin, num end, [double Function(double) curve = _linear]) =>
      curve(((t - begin) / (end - begin)).clamp(0, 1).toDouble());

  /// Up and down again between [begin] and [end].
  double _wave(num begin, num end) {
    final part = _part(begin, end);
    return part <= 0 || part >= 1 ? 0 : math.sin(math.pi * part);
  }

  /// There from [a] to [b], and gone from [c] to [d].
  double _stay(num a, num b, num c, num d, [double Function(double)? curve]) =>
      _part(a, b, curve ?? _out) * (1 - _part(c, d));

  MomentStyle get _style => scene.style;
  int get _hit => scene.hit;

  void draw() {
    if (t < 0) return _rest();
    switch (scene.moment) {
      case .play:
        _play();
      case .effect:
        _effect();
      case .event:
        _event();
      case .knockOut when _style == .power:
        _powerKnockOut();
      case .knockOut:
        _inLayers((target, since, layer) {
          _leave(target, math.max(0, since), layer);
        });
      case .counter:
        _counter();
      case .block:
        _block();
      case .life:
        _life();
      case .energy:
        _energy();
    }
  }

  /// Before it begins: each card in its place, as it was. One that comes from
  /// somewhere else is not there yet.
  void _rest() {
    final own = switch (scene.moment) {
      .effect || .block || .energy => scene.card,
      _ => null,
    };
    for (final card in [
      ?own,
      for (final target in scene.targets) target.card,
    ]) {
      pen.card(card.before, card.at, width: card.width);
    }
  }

  Offset _between(Offset a, Offset b, double part) => Offset.lerp(a, b, part)!;
  double _mix(num a, num b, double part) => a + (b - a) * part;

  void _play() {
    final MomentScene(:card, :from) = scene;
    if (card == null) return;
    final (at, width) = (card.at, card.width);
    final start = from ?? (at: at, width: width);
    void show(Offset at, CardPose pose) =>
        pen.card(card.after, at, width: width, pose: pose);
    final small = start.width / width;
    switch (_style) {
      case .plain:
        final way = _part(0, 340, _inOut);
        show(_between(start.at, at, way), CardPose(size: _mix(small, 1, way)));
      case .quiet:
        final way = _part(0, 400, _out);
        show(
          _between(start.at, at, way),
          CardPose(
            size: _mix(small, 1, way) + 0.12 * math.sin(math.pi * way),
            lift: 12 * (1 - way),
            gleam: _part(330, 640),
            edge: _wave(300, 640) * 0.8,
          ),
        );
      case .slam:
        final up = _part(0, 250, _out);
        final down = _part(330, 430, _in);
        pen
          ..cracks(at, _part(430, 440) * (1 - _part(560, 760)))
          ..dust(at, _part(430, 850, _out));
        show(
          _between(_between(start.at, at - const Offset(0, 40), up), at, down),
          CardPose(
            size: _mix(_mix(small, 1.6, up), 1, down) + 0.04 * _wave(430, 520),
            turn: -0.13 * up * (1 - down),
            lift: 26 * up * (1 - down),
            press: 1 - 0.09 * _wave(430, 520),
          ),
        );
      case .comic:
        final way = _part(40, 200, _in);
        final gone = _part(680, 860);
        pen
          ..speedLines(at, 74, _stay(0, 80, 680, 900), t)
          ..burst(
            at,
            96,
            _part(200, 330, _back) * (1 - gone),
            InkColors.yellow,
          );
        show(
          _between(at - const Offset(0, 45), at, way),
          CardPose(
            size: _mix(2.8, 1 + 0.12 * (1 - gone), way),
            alpha: _part(20, 90),
            turn: 0.1 * (1 - way),
          ),
        );
        pen.letters(
          'BAM!',
          at + const Offset(44, -62),
          60,
          _part(220, 340, _back) * (1 - gone),
          turn: -0.14,
        );
      case .power:
        _powerPlay();
    }
  }

  /// Draws something for each target, [_Layer] by [_Layer], so that nothing of
  /// one covers the card or the words of another. Each begins a little later.
  /// The cards that [own] draws are above those of the targets.
  void _inLayers(
    void Function(MomentTarget target, double since, _Layer layer) draw, [
    VoidCallback? own,
  ]) {
    for (final layer in _Layer.values) {
      for (final (i, target) in scene.targets.indexed) {
        draw(target, t - i * MomentScene._between, layer);
      }
      if (layer == .card) own?.call();
    }
  }

  /// What [layer] has of a target [since] it was hit.
  void _struck(MomentTarget target, double since, _Layer layer) {
    final MomentTarget(:card, :goesTo, :label, :isGood) = target;
    final then = _Play(scene, pen, since);
    if (goesTo != null) {
      final wait = scene._wait;
      if (since >= wait) return then._leave(target, since - wait, layer);
      if (layer != .card) return;
      return pen.card(
        card.before,
        card.at,
        width: card.width,
        pose: CardPose(
          red: target.isKnockedOut ? 0.35 * then._wave(0, 260) : 0,
          turn: _style == .slam ? 0.12 * then._wave(0, 240) : 0,
        ),
      );
    }
    final size = _style == .comic
        ? then._part(0, 130, _back) * (1 - then._part(520, 700))
        : 0.0;
    switch (layer) {
      case .effect:
        if (label == null) return;
        pen.burst(card.at, 96, size, isGood ? _green : InkColors.yellow);
      case .card:
        final kick = _style == .slam ? then._wave(0, 240) : 0.0;
        pen.card(
          since < 0 ? card.before : card.after,
          card.at + Offset(0, scene._ahead * 15 * kick),
          width: card.width,
          pose: CardPose(
            turn: kick * 0.12,
            size: 1 + 0.08 * then._wave(0, 280),
            edge: _style == .quiet ? then._wave(0, 420) : 0,
            edgeColor: isGood ? _green : const Color(0xFFFFB3A8),
          ),
        );
      case .words:
        if (label == null || since < 0) return;
        if (_style == .comic) {
          pen.letters(label, card.at + const Offset(0, 4), 52, size);
        } else {
          pen.plate(
            label,
            card.at - Offset(0, 12 * then._part(0, 380, _out)),
            then._stay(0, 80, 260, 380),
            isGood ? const Color(0xFF1F7A3D) : const Color(0xFFB3201A),
          );
        }
    }
  }

  void _strikeAll([VoidCallback? own]) => _inLayers(
    (target, since, layer) => _struck(target, since - _hit, layer),
    own,
  );

  /// What [layer] has of a target that left its place [since] milliseconds ago.
  void _leave(MomentTarget target, double since, _Layer layer) {
    final MomentTarget(:card, :goesTo) = target;
    if (goesTo == null) return;
    final then = _Play(scene, pen, since);
    final small = goesTo.width / card.width;
    void show(Offset at, CardPose pose) =>
        pen.card(card.before, at, width: card.width, pose: pose);
    // In the trash, where the table shows it once this is over.
    void lands(double alpha) =>
        show(goesTo.at, CardPose(size: small, alpha: alpha));
    final style = target.isKnockedOut ? scene._last : MomentStyle.plain;
    if (layer == .effect) {
      if (style == .slam) {
        pen.burst(
          card.at,
          92,
          then._part(0, 70, _out) * (1 - then._part(110, 220)),
          InkColors.white,
        );
      } else if (style == .comic) {
        pen.speedLines(
          card.at,
          66,
          then._stay(0, 50, 820, 1050),
          since,
          color: InkColors.white,
          sheet: 0.92,
        );
      }
      return;
    }
    if (layer == .words) {
      if (style != .comic) return;
      return pen.letters(
        'K.O.!',
        card.at + const Offset(0, 78),
        84,
        then._part(200, 340, _back) * (1 - then._part(860, 1050)),
        color: InkColors.red,
      );
    }
    switch (style) {
      case .plain:
        final way = then._part(0, 340, _inOut);
        show(
          _between(card.at, goesTo.at, way),
          CardPose(size: _mix(1, small, way)),
        );
      case .quiet:
        lands(then._part(420, 700));
        final sinks = then._part(0, 600, _inOut);
        show(
          card.at + Offset(0, 10 * sinks),
          CardPose(
            size: 1 - 0.1 * sinks,
            gray: then._part(0, 250),
            alpha: 1 - then._part(220, 560),
          ),
        );
      case .slam:
        final way = then._part(90, 520);
        final high = math.sin(math.pi * way);
        if (way < 1) {
          show(
            _between(card.at, goesTo.at, _out(way)) -
                Offset(since < 90 ? -5 * math.sin(since * 0.2) : 0, 46 * high),
            CardPose(
              size: _mix(1, small, way) + 0.35 * high,
              turn: way * _tau,
              lift: 20 * high,
            ),
          );
        } else {
          show(
            goesTo.at,
            CardPose(size: small, press: 1 - 0.06 * then._wave(520, 640)),
          );
        }
        pen.dust(goesTo.at, then._part(520, 940, _out), 0.7 * small);
      case .comic:
        lands(then._part(850, 1050));
        if (since < 160) {
          show(card.at, CardPose(size: 1.08, white: since < 70 ? 0.9 : 0));
        } else {
          pen.halves(
            card.before,
            card.at,
            46 * then._part(160, 760, _out),
            width: card.width,
            pose: CardPose(
              size: 1.08,
              gray: 1,
              alpha: 1 - then._part(720, 950),
            ),
          );
        }
        // The cut goes through the card.
        pen.slash(card.at, -0.42, 170, then._part(60, 330));
      case .power:
        _powerLeave(target, since);
    }
  }

  void _effect() {
    final MomentScene(:card, :targets) = scene;
    // From the trash, or from a card that is gone.
    final source = card?.at ?? scene.from?.at;
    void own([CardPose pose = const CardPose(), Offset by = Offset.zero]) {
      if (card != null) {
        pen.card(card.after, card.at + by, width: card.width, pose: pose);
      }
    }

    if (source == null) return _strikeAll();
    // The second part of an effect whose name was there before.
    final isUnnamed = scene.word.isEmpty && _style == .comic;
    switch (isUnnamed ? MomentStyle.quiet : _style) {
      case .plain:
        _strikeAll(own);
      case .quiet:
        final up = _wave(0, 520);
        _strikeAll(() {
          _showGone(360, 520);
          own(CardPose(size: 1 + 0.05 * up, edge: up));
        });
        for (final (i, MomentTarget(card: target)) in targets.indexed) {
          final later = i * MomentScene._between;
          pen.spark(
            source,
            target.at,
            _part(90 + later, _hit + later, _inOut),
            MomentPen.gold,
          );
        }
      case .slam:
        for (final (i, MomentTarget(card: target)) in targets.indexed) {
          final later = i * MomentScene._between;
          pen.burst(
            target.at,
            92,
            _wave(_hit + later, _hit + 170 + later),
            InkColors.white,
          );
        }
        final jab =
            0.25 * _part(0, 110) -
            1.25 * _part(110, 200, _in) +
            _part(200, 480, _out);
        final up = _wave(60, 400);
        _strikeAll(() {
          _showGone(340, 480);
          own(
            CardPose(size: 1 + 0.1 * up, lift: 14 * up),
            Offset(0, -34 * jab * scene._ahead),
          );
        });
        for (final (i, MomentTarget(card: target)) in targets.indexed) {
          final later = i * MomentScene._between;
          pen.shock(source, target.at, _part(170 + later, _hit + 40 + later));
        }
      case .comic:
        final gone = _part(400, 500);
        pen.speedLines(source, 70, _stay(0, 70, 330, 500), t, sheet: 0.7);
        if (t >= 500) return _strikeAll(own);
        pen.burst(
          source,
          92,
          _part(30, 160, _back) * (1 - gone),
          InkColors.coral,
        );
        _strikeAll(() {
          _showGone(400, 500);
          own(CardPose(size: 1 + 0.12 * _stay(30, 160, 400, 500)));
        });
        pen.letters(
          scene.word,
          source + const Offset(0, 34),
          58,
          _part(110, 230, _back) * (1 - gone),
          color: InkColors.yellow,
        );
      case .power:
        _powerEffect(source);
    }
  }

  /// The card of an effect that is not in play any more: it comes up from where
  /// it lies, and goes back from [begin] to [end].
  void _showGone(num begin, num end) {
    final MomentScene(:gone, :from) = scene;
    if (gone == null || from == null) return;
    final up = _stay(0, 160, begin, end);
    pen.card(
      gone,
      from.at,
      pose: CardPose(
        size: _mix(from.width / MomentPen.cardWidth, 1.12, up),
        alpha: _stay(0, 40, _mix(begin, end, 0.6), end),
      ),
    );
  }

  void _event() {
    final MomentScene(:card, :from, :to, :boards) = scene;
    if (card == null) return _strikeAll();
    final middle = boards.center;
    final start = from ?? (at: middle, width: card.width);
    final end = to ?? (at: middle, width: card.width);
    void show(Offset at, double width, [CardPose pose = const CardPose()]) =>
        pen.card(card.after, at, width: width, pose: pose);
    final goal = scene.targets.firstOrNull?.card.at ?? end.at;
    switch (_style) {
      case .plain:
        break;
      case .quiet:
        final up = _part(0, 300, _out);
        final off = _part(640, _hit, _in);
        final at = _between(_between(start.at, middle, up), goal, off);
        pen.glow(at, 50, MomentPen.gold, off * (1 - _part(_hit, _hit + 120)));
        _strikeAll(() {
          show(end.at, end.width, CardPose(alpha: _part(800, 1000)));
          show(
            at,
            _mix(_mix(start.width, 140, up), 30, off),
            CardPose(
              lift: 12 * (1 - off) * up,
              gleam: _part(300, 600),
              white: off * 0.9,
              alpha: 1 - _part(_hit - 40, _hit + 60),
              edge: up * 0.7,
            ),
          );
        });
      case .slam:
        final down = _part(40, 200, _in);
        final off = _part(700, 960);
        pen.dust(middle, _part(200, 620, _out), 1.25);
        final high = math.sin(math.pi * off);
        _strikeAll(
          () => show(
            _between(
                  _between(middle - const Offset(0, 45), middle, down),
                  end.at,
                  _out(off),
                ) -
                Offset(0, 40 * high),
            _mix(_mix(240, 140, down), end.width, off),
            CardPose(
              alpha: _part(30, 90),
              turn: 0.09 * (1 - off) + off * _tau,
              lift: _mix(30, 3, down) * (1 - off) + 20 * high,
            ),
          ),
        );
      case .comic:
        show(end.at, end.width, CardPose(alpha: _part(850, 1000)));
        _strikeAll();
        final open = _part(0, 130, _out) * (1 - _part(760, 880, _in));
        if (open <= 0) return;
        pen.speedLines(middle, 60, open, t, color: InkColors.white);
        _panel(card.after, middle, open);
        pen.letters(
          scene.word,
          middle + const Offset(-62, 61),
          64,
          _part(120, 250, _back) * (1 - _part(740, 840)),
          color: InkColors.yellow,
        );
      case .power:
        _powerEvent();
    }
  }

  /// The picture of a card in a slanted panel across the boards.
  void _panel(CardDrawing drawing, Offset middle, double open) {
    final MomentPen(:canvas, :boards) = pen;
    final double half = math.min(boards.width / 2 + 10, 260);
    final (high, slant) = (76 * open, half * 0.16);
    final frame = Path()
      ..addPolygon([
        middle + Offset(-half, slant - high),
        middle + Offset(half, -slant - high),
        middle + Offset(half, -slant + high),
        middle + Offset(-half, slant + high),
      ], true);
    final width = half * 2.2;
    canvas
      ..save()
      ..clipRect(boards)
      ..save()
      ..clipPath(frame);
    // The upper half of a card has its picture.
    pen.card(
      drawing,
      middle + Offset(8 - 14 * _part(0, 900), width * 0.32),
      width: width,
    );
    canvas
      ..restore()
      ..drawPath(
        frame,
        Paint()
          ..color = InkColors.white
          ..style = .stroke
          ..strokeWidth = 5,
      )
      ..restore();
  }

  void _counter() {
    final MomentScene(:card, :from, :to, :targets) = scene;
    if (card == null || targets.isEmpty) return;
    final MomentCard(:at, :width, :before, :after) = targets.first.card;
    final label = targets.first.label;
    final start = from ?? (at: at, width: width);
    final end = to ?? start;
    final saved = t >= _hit;
    void own([CardPose pose = const CardPose(), Offset by = Offset.zero]) =>
        pen.card(saved ? after : before, at + by, width: width, pose: pose);
    void helper(Offset at, double wide, [CardPose pose = const CardPose()]) =>
        pen.card(card.after, at, width: wide, pose: pose);
    switch (_style) {
      case .plain:
        break;
      case .quiet:
        final up = _part(0, _hit, _out);
        final off = _part(560, 800, _inOut);
        helper(
          _between(
            _between(start.at, at + const Offset(34, 2), up),
            end.at,
            off,
          ),
          _mix(_mix(start.width, width, up), end.width, off),
          CardPose(turn: 0.16 * up * (1 - off)),
        );
        own(
          CardPose(
            edge: _wave(_hit - 60, 760),
            edgeColor: _green,
            gleam: _part(_hit, _hit + 320),
          ),
        );
      case .slam:
        final down = _part(60, _hit, _in);
        final off = _part(470, 760);
        final kick = _wave(_hit, _hit + 260);
        final high = math.sin(math.pi * off);
        own(
          CardPose(size: 1 + 0.18 * kick, turn: -0.09 * kick, lift: 12 * kick),
          Offset(-10 * kick, -8 * kick),
        );
        pen.dust(at, _part(_hit, _hit + 420, _out));
        helper(
          _between(
                _between(start.at, at + const Offset(26, 18), down),
                end.at,
                _out(off),
              ) -
              Offset(0, 30 * high),
          _mix(_mix(start.width * 1.4, width * 0.9, down), end.width, off),
          CardPose(
            turn: _mix(0.8, 0.22, down) + off * (_tau - 0.22),
            lift: 10 * (1 - down) + 14 * high,
          ),
        );
      case .comic:
        final gone = _part(780, 960);
        pen
          ..speedLines(
            at,
            78,
            _stay(60, 160, 760, 960),
            t,
            color: _green,
            sheet: 0.68,
          )
          ..burst(
            at,
            98,
            _part(_hit - 60, _hit + 80, _back) * (1 - gone),
            _green,
          );
        helper(end.at, end.width, CardPose(alpha: _part(800, 1000)));
        final up = _part(0, _hit - 40, _out);
        helper(
          _between(start.at, at + const Offset(48, 4), up),
          _mix(start.width, width, up),
          CardPose(turn: 0.2 * up, alpha: 1 - gone),
        );
        own(CardPose(size: 1 + 0.1 * _stay(_hit, _hit + 100, 760, 900)));
        if (label != null) {
          pen.letters(
            '$label!',
            at + const Offset(-6, -70),
            66,
            _part(_hit, _hit + 130, _back) * (1 - gone),
          );
        }
      case .power:
        _powerCounter();
    }
  }

  void _block() {
    final MomentScene(:card, :from) = scene;
    if (card == null) return;
    final MomentCard(at: home, :width) = card;
    // The card that it protects.
    final guarded = from?.at ?? home;
    void own([CardPose pose = const CardPose(), Offset? at]) =>
        pen.card(card.after, at ?? home, width: width, pose: pose);
    switch (_style) {
      case .plain:
        break;
      case .quiet:
        own(CardPose(edge: _wave(0, 520), edgeColor: _blue));
        pen.shield(home, 1.2, _wave(40, 520), _blue);
      case .slam:
        final jump = _part(0, _hit, _in);
        final off = _part(480, 740, _inOut);
        final front = guarded + Offset(0, 34 * scene._ahead);
        final kick = _wave(_hit, _hit + 200);
        final at = _between(_between(home, front, jump), home, off);
        final high = math.sin(math.pi * jump);
        pen.burst(
          front + Offset(0, 56 * scene._ahead),
          60,
          _wave(_hit, _hit + 190),
          InkColors.white,
        );
        own(
          CardPose(
            size: 1 + 0.22 * jump * (1 - off),
            turn: -0.1 * high,
            lift: 18 * jump * (1 - off),
          ),
          at - Offset(0, 40 * high + 7 * kick * scene._ahead),
        );
      case .comic:
        final gone = _part(720, 900);
        pen
          ..speedLines(home, 76, _stay(0, 80, 720, 950), t, color: _blue)
          ..burst(home, 94, _part(60, 190, _back) * (1 - gone), _blue);
        own(CardPose(size: 1 + 0.12 * _stay(60, 190, 720, 900)));
        pen.letters(
          'BLOCK!',
          home + const Offset(0, 44),
          68,
          _part(150, 280, _back) * (1 - gone),
        );
      case .power:
        _powerBlock();
    }
  }

  void _life() {
    final target = scene.targets.firstOrNull?.card;
    if (target == null) return;
    final MomentCard(:at, :width, :after) = target;
    void own([CardPose pose = const CardPose(), Offset by = Offset.zero]) =>
        pen.card(after, at + by, width: width, pose: pose);
    switch (_style) {
      case .plain:
        break;
      case .quiet:
        own(CardPose(red: 0.55 * _wave(0, 500)));
      case .slam:
        final kick = _wave(0, 260);
        pen.burst(
          at - Offset(0, 30 * scene._ahead),
          84,
          _wave(0, 200),
          InkColors.white,
        );
        own(
          CardPose(turn: 0.13 * kick, red: 0.55 * _wave(0, 300)),
          Offset(0, 16 * kick * scene._ahead),
        );
      case .comic:
        final gone = _part(700, 860);
        pen
          ..speedLines(at, 70, _stay(0, 50, 700, 900), t, color: _red)
          ..burst(at, 90, _part(0, 110, _back) * (1 - _part(330, 480)), _red);
        final hurt = 1 - _part(380, 480);
        own(
          CardPose(
            size: 1 + 0.1 * hurt,
            turn: -0.08 * hurt,
            white: t < 60 ? 0.9 : 0,
          ),
        );
        pen.letters(
          'HIT!',
          at + const Offset(14, 62),
          84,
          _part(50, 180, _back) * (1 - gone),
        );
      case .power:
        _powerLife();
    }
  }

  void _energy() {
    final MomentScene(:card, :from, :energy) = scene;
    if (card == null) return;
    final MomentCard(:at, :width, :before, :after) = card;
    final start = from?.at ?? at;
    final last = energy.length - 1;
    // From the first to the last, to both sides of the middle.
    double side(int i) => last == 0 ? 0 : 2 * i / last - 1;
    void one(int i, Offset at, [CardPose pose = const CardPose()]) =>
        pen.card(energy[i], at, width: width * 0.72, pose: pose);
    void own([CardPose pose = const CardPose()]) =>
        pen.card(t < _hit ? before : after, at, width: width, pose: pose);
    switch (_style) {
      case .plain:
        break;
      case .quiet:
        for (var i = 0; i <= last; i++) {
          final way = _part(i * 100, _hit + i * 100, _inOut);
          one(
            i,
            _between(start, at + Offset(14 * side(i), 30), way),
            CardPose(turn: 0.1 * side(i) * way, alpha: 1 - _part(500, 640)),
          );
        }
        own(CardPose(edge: _wave(280, 620), gleam: _part(320, 620)));
      case .slam:
        var pressed = 0.0;
        for (var i = 0; i <= last; i++) {
          pressed = math.max(
            pressed,
            _wave(_hit + i * 230, _hit + 100 + i * 230),
          );
        }
        own(CardPose(press: 1 - 0.06 * pressed, size: 1 + 0.03 * pressed));
        final off = scene._later(energy.length) + 330;
        for (var i = 0; i <= last; i++) {
          final way = _part(i * 230, _hit + i * 230, _in);
          final high = math.sin(math.pi * way);
          if (t < i * 230) continue;
          pen.dust(at, _part(_hit + i * 230, _hit + 420 + i * 230, _out), 0.8);
          one(
            i,
            _between(start, at + Offset(12 * side(i), 8), way) -
                Offset(0, 60 * high),
            CardPose(
              size: 1 + 0.5 * high,
              turn: 0.17 * side(i) * way,
              lift: 16 * high,
              alpha: 1 - _part(off, off + 120),
            ),
          );
        }
      case .comic:
        final gone = _part(680, 860);
        pen
          ..speedLines(at, 78, _stay(0, 90, 680, 900), t)
          ..burst(
            at,
            98,
            _part(180, 310, _back) * (1 - gone),
            InkColors.yellow,
          );
        final way = _part(0, 240, _in);
        for (var i = 0; i <= last; i++) {
          final aside = last == 0 ? 1.0 : side(i);
          one(
            i,
            _between(start, at + Offset(54 * aside, 8), way),
            CardPose(turn: 0.35 * aside * way, alpha: 1 - gone),
          );
        }
        own(CardPose(size: 1 + 0.12 * _stay(240, 330, 680, 860)));
        pen.letters(
          scene.word,
          at + const Offset(0, -64),
          68,
          _part(_hit, _hit + 130, _back) * (1 - gone),
        );
      case .power:
        _powerEnergy();
    }
  }
}
