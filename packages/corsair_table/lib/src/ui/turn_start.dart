part of 'table_effects.dart';

/// Shows how a turn starts in the order of the rules: whose it is, then the
/// cards get ready, one is drawn, and the Energy comes. Until all of that was
/// seen, the table shows what comes later as it was.
class _TurnStart._({
  required final PlayerSeat seat,

  /// The cards that the turn makes ready, as they were.
  required final Map<String, CardInstance> _cards,
  required final _EnergySeen _before,
  required final _EnergySeen _ready,
}) {
  /// How the turn starts that is new in [after], or `null` if none is.
  static _TurnStart? between(TableActive before, TableActive after) {
    if (!startsTurnBetween(before, after)) return null;
    final was = before.projectedState;
    final now = after.projectedState;
    final seat = now.activePlayer;
    final old = was.boardOf(seat);
    final board = now.boardOf(seat);
    final energy = _energyOf(old);
    final isReady = {for (final card in cardInPlay(board)) card.instanceId};
    return _TurnStart._(
      seat: seat,
      cards: {
        for (final card in cardInPlay(old))
          if (isReady.contains(card.instanceId) &&
              (card.rested || card.attachedEnergy > 0))
            card.instanceId: card,
      },
      before: energy,
      ready: (
        active: math.max(energy.active, energy.total - board.restedEnergy),
        total: energy.total,
      ),
    );
  }

  /// How long the cards take to get up.
  static const readyTime = Duration(milliseconds: 300);

  bool _isReady = false;
  bool _hasEnergy = false;

  /// Whether anything is seen when the cards get ready.
  bool get getsReady => _cards.isNotEmpty || _before != _ready;

  /// [card] as the table shows it now.
  CardInstance seen(CardInstance card) {
    final old = _isReady ? null : _cards[card.instanceId];
    return old == null
        ? card
        : card.copyWith(rested: old.rested, attachedEnergy: old.attachedEnergy);
  }

  /// The Energy of [board] as the table shows it now.
  _EnergySeen energyOf(ProjectedPlayerBoard board) =>
      _hasEnergy || board.seat != seat
      ? _energyOf(board)
      : _isReady
      ? _ready
      : _before;
}

/// How much Energy the table shows for a player.
typedef _EnergySeen = ({int active, int total});

_EnergySeen _energyOf(ProjectedPlayerBoard board) => (
  active: board.activeEnergy,
  total:
      board.activeEnergy +
      board.restedEnergy +
      cardInPlay(board).fold(0, (sum, card) => sum + card.attachedEnergy),
);

/// [card] as the table shows it, which is how it was while a turn starts.
CardInstance cardSeen(BuildContext context, CardInstance card) =>
    _EffectScope.startOf(context)?.seen(card) ?? card;

/// How much Energy of [board] the table shows.
({int active, int total}) energySeen(
  BuildContext context,
  ProjectedPlayerBoard board,
) => _EffectScope.startOf(context)?.energyOf(board) ?? _energyOf(board);

/// Nothing to see: tells when [delay] is over.
class const _Cue({
  required final Duration delay,
  required final ValueChanged<Widget> onDone,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => _Once(
    duration: delay,
    onDone: () => onDone(this),
    builder: (_, _) => const SizedBox.shrink(),
  );
}

extension on _TableEffectsState {
  /// When each part of [start] begins, after what came before the turn, which is
  /// over at [ends] or begins at [delay].
  ({
    Duration banner,
    Duration ready,
    Duration draw,
    Duration energy,
    Duration end,
  })
  _timesOf(
    _TurnStart start,
    List<TableEffect> effects,
    Duration ends, {
    required Duration delay,
    required Duration firstDraw,
  }) {
    final draws = effects.where(
      (effect) =>
          effect is CardMoved && effect.isDrawn && effect.seat == start.seat,
    );
    final others = effects.whereType<CardMoved>().where(
      (move) => !(move.isDrawn && move.seat == start.seat),
    );
    var banner = ends;
    if (others.isNotEmpty) {
      final last =
          delay +
          firstDraw +
          const Duration(milliseconds: 90) * (others.length - 1) +
          (others.any((move) => move.style == .shown)
              ? shownCardTime
              : _Flight.plainTime);
      if (last > banner) banner = last;
    }
    // A new hand is no part of the turn.
    final isDealt = firstDraw > .zero;
    final hasBanner = effects.any((effect) => effect is TurnPassed);
    final ready = banner + (hasBanner ? _TurnBanner.fades : .zero);
    final draw = isDealt
        ? firstDraw
        : ready + (start.getsReady ? _TurnStart.readyTime : .zero);
    final drawn = draws.isEmpty
        ? draw
        : draw +
              const Duration(milliseconds: 90) * (draws.length - 1) +
              _Flight.plainTime;
    final energy = drawn > ready ? drawn : ready;
    final gains = effects.any(
      (effect) => effect is EnergyMoved && effect.seat == start.seat,
    );
    return (
      banner: banner,
      ready: ready,
      draw: draw,
      energy: energy,
      end:
          energy +
          (gains
              ? EnergyMovePainter.timeOf(LookScope.of(context).energyMoves)
              : .zero),
    );
  }
}

/// Whose turn starts, in large letters on a dark band across both boards, through
/// which the cards can only just be seen. The band opens while the letters land
/// from close up. They stay for a moment, and fade away towards the player.
class const _TurnBanner({
  required final String text,
  required final bool own,

  /// Where both boards are.
  required final Rect boards,
  required final ValueChanged<Widget> onDone,
  final Duration delay = Duration.zero,
  super.key,
}) extends StatelessWidget {
  static const time = turnBannerTime;

  /// When it starts to fade away.
  static final Duration fades = time * _fadesAt;
  static const _fadesAt = 0.72;

  @override
  Widget build(BuildContext context) {
    final size = math
        .min(boards.width * 0.17, boards.height * 0.3)
        .clamp(44, 150)
        .toDouble();
    final color = own ? BannerColors.own : BannerColors.other;
    final edge = BannerEdge(color: color, height: math.max(2, size * 0.025));
    final band = SizedBox(
      key: const ValueKey('corsair_turn_band'),
      height: size * 1.6,
      child: ColoredBox(
        color: BannerColors.sheet,
        child: Column(
          mainAxisAlignment: .spaceBetween,
          crossAxisAlignment: .stretch,
          children: [edge, edge],
        ),
      ),
    );
    final letters = BannerLetters(text: text, color: color, size: size);
    return _Once(
      delay: delay,
      duration: time,
      onDone: () => onDone(this),
      builder: (context, t) => Positioned.fromRect(
        rect: boards,
        child: Opacity(
          opacity: _part(t, 0, 0.14) - _part(t, _fadesAt, 1),
          child: Stack(
            fit: .expand,
            children: [
              Center(
                child: Transform.scale(
                  scaleY: _part(t, 0, 0.16, Curves.easeOutCubic),
                  child: band,
                ),
              ),
              Transform.scale(
                scale:
                    1.7 -
                    0.7 * _part(t, 0, 0.2, Curves.easeOutCubic) +
                    0.15 * _part(t, _fadesAt, 1, Curves.easeIn),
                child: Center(
                  child: FittedBox(
                    fit: .scaleDown,
                    child: Padding(
                      // Room for the outline, also of a long name.
                      padding: EdgeInsets.symmetric(horizontal: size * 0.35),
                      child: letters,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
