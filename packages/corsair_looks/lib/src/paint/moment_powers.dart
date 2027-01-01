part of 'moment_scene.dart';

/// Every [CardMoment] in the style [MomentStyle.power].
extension on _Play {
  PowerTricks get _tricks => PowerTricks(pen, scene.power, t);

  /// The power comes to a card.
  void _burstAtTargets([int begin = 0]) {
    for (final (i, MomentTarget(:card)) in scene.targets.indexed) {
      final at = _hit + begin + i * MomentScene._between;
      _tricks.burst(
        card.at,
        _stay(at - 40, at + 90, at + 130, at + 360),
        width: card.width,
        isLarge: true,
      );
    }
  }

  void _boltsFrom(Offset source, num begin) {
    for (final (i, MomentTarget(:card)) in scene.targets.indexed) {
      final later = i * MomentScene._between;
      _tricks.bolt(
        source,
        card.at,
        _part(begin + later, _hit + later),
        1 - _part(_hit + later, _hit + 180 + later),
      );
    }
  }

  void _powerPlay() {
    final MomentScene(:card!) = scene;
    _tricks
      ..burst(
        card.at,
        _stay(60, 330, 560, 940),
        width: card.width,
        isLarge: true,
      )
      ..take(card.after, card.at, 1 - _part(80, 700), width: card.width);
  }

  void _powerLeave(MomentTarget target, double since) {
    final MomentTarget(:card, :goesTo!) = target;
    final then = _Play(scene, pen, since);
    pen.card(
      card.before,
      goesTo.at,
      width: goesTo.width,
      pose: CardPose(alpha: then._part(780, 1000)),
    );
    PowerTricks(
      pen,
      scene.power,
      t,
    ).take(card.before, card.at, then._part(0, 900), width: card.width);
  }

  void _powerKnockOut() {
    if (_hit > 0) _burstAtTargets();
    if (scene.from?.at case final source?) _boltsFrom(source, 0);
    for (final (i, target) in scene.targets.indexed) {
      final since = t - _hit - i * MomentScene._between;
      since < 0
          ? pen.card(
              target.card.before,
              target.card.at,
              width: target.card.width,
            )
          : _powerLeave(target, since);
    }
  }

  void _powerEffect(Offset source) {
    final MomentScene(:card) = scene;
    _tricks.burst(
      source,
      0.8 * _stay(0, 140, 240, 440),
      width: card?.width ?? MomentPen.cardWidth,
    );
    _burstAtTargets();
    _strikeAll(() {
      _showGone(300, 440);
      if (card != null) {
        pen.card(
          card.after,
          card.at,
          width: card.width,
          pose: CardPose(size: 1 + 0.05 * _wave(0, 420)),
        );
      }
      _boltsFrom(source, 130);
    });
  }

  void _powerEvent() {
    final MomentScene(:card!, :from, :to, :boards) = scene;
    final middle = boards.center;
    final start = from ?? (at: middle, width: card.width);
    _burstAtTargets();
    if (to != null) {
      pen.card(
        card.after,
        to.at,
        width: to.width,
        pose: CardPose(alpha: _part(820, 1000)),
      );
    }
    _strikeAll(() => _boltsFrom(middle, 520));
    final up = _part(0, 260, _out);
    final wide = _mix(start.width, 130, up);
    _tricks.burst(middle, 0.9 * _stay(220, 420, 560, 780), width: 130);
    if (t < 380) {
      pen.card(
        card.after,
        _between(start.at, middle, up),
        width: wide,
        pose: CardPose(lift: 10 * up),
      );
    } else {
      _tricks.take(card.after, middle, _part(380, 840), width: wide);
    }
  }

  void _powerCounter() {
    final MomentScene(:card!, :from, :to, :targets) = scene;
    final MomentCard(:at, :width, :before, :after) = targets.first.card;
    final label = targets.first.label;
    final start = from ?? (at: at, width: width);
    if (to != null) {
      pen.card(
        card.after,
        to.at,
        width: to.width,
        pose: CardPose(alpha: _part(720, 950)),
      );
    }
    _tricks.burst(
      at,
      _stay(_hit - 80, _hit + 120, 720, 950),
      width: width,
      isLarge: true,
    );
    pen.card(
      t < _hit ? before : after,
      at,
      width: width,
      pose: CardPose(size: 1 + 0.1 * _wave(_hit, _hit + 280)),
    );
    final up = _part(0, 220, _out);
    _tricks.take(
      card.after,
      _between(start.at, at + const Offset(30, 10), up),
      _part(180, 620),
      width: _mix(start.width, width, up),
    );
    if (label != null) {
      pen.plate(
        label,
        at - Offset(0, 14 * _part(_hit, _hit + 380, _out)),
        _stay(_hit, _hit + 80, 760, 920),
        const Color(0xFF1F7A3D),
      );
    }
  }

  void _powerBlock() {
    final MomentCard(:at, :width, :after) = scene.card!;
    _tricks.burst(at, _stay(0, 230, 650, 930), width: width, isLarge: true);
    pen
      ..card(
        after,
        at,
        width: width,
        pose: CardPose(size: 1 + 0.08 * _stay(0, 200, 600, 900)),
      )
      ..shield(at, 1.3, _stay(100, 260, 560, 800), scene.power.colors.$3);
  }

  void _powerLife() {
    final MomentCard(:at, :width, :after) = scene.targets.first.card;
    final since = t - _hit;
    final then = _Play(scene, pen, since);
    final kick = then._wave(0, 260) * 0.6;
    final source = scene.from?.at;
    if (source != null) _tricks.burst(source, 0.7 * _stay(0, 100, 130, 300));
    _burstAtTargets(30);
    pen.card(
      after,
      at + Offset(0, 16 * kick * scene._ahead),
      width: width,
      pose: CardPose(turn: 0.13 * kick, red: 0.55 * then._wave(0, 300)),
    );
    if (source != null) _boltsFrom(source, 0);
  }

  void _powerEnergy() {
    final MomentScene(:card!, :from, :energy) = scene;
    final MomentCard(:at, :width, :before, :after) = card;
    final start = from?.at ?? at;
    _tricks.burst(at, _stay(260, 480, 600, 900), width: width, isLarge: true);
    for (final (i, picture) in energy.indexed) {
      final way = _part(i * 100, _hit + i * 100, _inOut);
      pen.card(
        picture,
        _between(start, at, way),
        width: width * 0.72,
        pose: CardPose(
          turn: 0.1 * (i - 0.5) * way,
          alpha: 1 - _part(_hit + 60 + i * 100, _hit + 160 + i * 100),
        ),
      );
    }
    pen.card(
      t < _hit ? before : after,
      at,
      width: width,
      pose: CardPose(size: 1 + 0.08 * _wave(_hit, _hit + 280)),
    );
  }
}
