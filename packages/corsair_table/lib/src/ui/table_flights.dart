part of 'table_effects.dart';

/// A card on its way from one place to another.
class const _Flight({
  required final CardMoved move,

  /// Whether the card belongs to the side at the bottom of the table.
  required final bool isMine,
  required final Rect from,
  required final Rect to,

  /// Where both boards are: a card that is shown stops in their middle.
  required final Rect boards,
  required final Duration delay,
  required final CardDefinition? definition,
  required final GameWords words,
  required final ValueChanged<Widget> onDone,
  required final ValueChanged<Widget> onStart,

  /// Where [to] is at the moment, if it moves while the card flies.
  final ValueGetter<Rect?>? toNow,

  /// Which of how many cards it is that are shown side by side.
  final (int index, int count) inRow = (0, 1),

  /// Whether it tumbles on its way.
  final bool isThrown = false,
  super.key,
}) extends StatelessWidget {
  static const shownTime = shownCardTime;
  static const plainTime = Duration(milliseconds: 340);

  /// How long it flies.
  Duration get duration => switch (move.style) {
    .plain => isThrown ? const Duration(milliseconds: 640) : plainTime,
    .shown => shownTime,
    .returned => returnedCardsTime,
    .knockedOut => const Duration(milliseconds: 520),
  };

  /// The width of a card that is as large as it can be in [place].
  static double _widthIn(Rect place) =>
      math.max(18, math.min(place.width, place.height / BoardCardTile.ratio));

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final large = math.min(
      220,
      math.min(screen.width * 0.42, screen.height * 0.5 / BoardCardTile.ratio),
    );
    final (index, count) = inRow;
    // So that even many fit beside each other, where each covers some of the
    // one before it.
    final room = boards.width * 0.86;
    final inRowWidth = (room / (1 + (count - 1) * 0.8))
        .clamp(large * 0.55, large)
        .toDouble();
    final step = count == 1
        ? 0.0
        : math.min(inRowWidth * 1.06, (room - inRowWidth) / (count - 1));
    final start = _widthIn(from);
    final end = _widthIn(to);
    final tileWidth = switch (move.style) {
      .shown => large.toDouble(),
      .returned => inRowWidth,
      _ => math.max(start, end),
    };
    final card = move.card;
    final face = definition == null || card == null
        ? null
        : BoardCardTile(
            definition: definition!,
            words: words,
            instance: card,
            width: tileWidth,
          );
    final back = CardBackTile(
      isMine: isMine,
      width: tileWidth,
      height: BoardCardTile.heightFor(tileWidth),
    );
    final danger = context.colors.danger;
    return _Once(
      delay: delay,
      onStart: () => onStart(this),
      duration: duration,
      onDone: () => onDone(this),
      builder: (context, t) {
        final to = toNow?.call() ?? this.to;
        final double width;
        final Offset center;
        var opacity = 1.0;
        var red = 0.0;
        // From -1, its back, to 1, its face.
        var turn = 1.0;
        switch (move.style) {
          case .plain:
            final p = Curves.easeInOutCubic.transform(t);
            width = start + (end - start) * p;
            center = Offset.lerp(from.center, to.center, p)!;
            if (move.turnsUp) turn = _part(t, 0.15, 0.75) * 2 - 1;
          case .shown:
            final up = _part(t, 0, 0.25, Curves.easeOutCubic);
            final off = _part(t, 0.78, 1, Curves.easeInCubic);
            width = start + (large - start) * up - (large - end) * off;
            center = Offset.lerp(
              Offset.lerp(from.center, boards.center, up),
              to.center,
              off,
            )!;
            if (move.turnsUp) turn = _part(t, 0.02, 0.18) * 2 - 1;
          case .returned:
            final up = _part(t, 0, 0.2, Curves.easeOutCubic);
            final off = _part(t, 0.8, 1, Curves.easeInCubic);
            width =
                start + (inRowWidth - start) * up - (inRowWidth - end) * off;
            center = Offset.lerp(
              Offset.lerp(
                from.center,
                boards.center.translate((index - (count - 1) / 2) * step, 0),
                up,
              ),
              to.center,
              off,
            )!;
            turn = 1 - _part(t, 0.76, 0.9) * 2;
          case .knockedOut:
            final off = _part(t, 0.5, 1, Curves.easeInCubic);
            final shake = 1 - _part(t, 0, 0.5);
            width = start + (end - start) * off;
            center =
                Offset.lerp(from.center, to.center, off)! +
                Offset(math.sin(t * math.pi * 12) * 7 * shake, 0);
            red = 0.5 * (1 - off);
            opacity = 1 - 0.4 * off;
        }
        if (move.card == null) turn = -1;
        final visible = turn >= 0 ? face ?? back : back;
        return Stack(
          children: [
            Positioned.fromRect(
              rect: Rect.fromCenter(
                center: center,
                width: width,
                height: width * BoardCardTile.ratio,
              ),
              child: Opacity(
                opacity: opacity,
                child: FittedBox(
                  child: Transform(
                    alignment: .center,
                    transform: isThrown
                        ? (Matrix4.rotationZ(
                            2 * math.pi * Curves.easeOut.transform(t),
                          )..scaleByDouble(math.max(0.05, turn.abs()), 1, 1, 1))
                        : Matrix4.diagonal3Values(
                            math.max(0.05, turn.abs()),
                            1,
                            1,
                          ),
                    child: DecoratedBox(
                      position: .foreground,
                      decoration: BoxDecoration(
                        color: danger.withValues(alpha: red),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: visible,
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class const _FlyingEnergy({
  required final Offset from,
  required final Offset to,
  required final Duration delay,
  required final ValueChanged<Widget> onDone,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => _Once(
    delay: delay,
    duration: const Duration(milliseconds: 420),
    onDone: () => onDone(this),
    builder: (context, t) {
      final p = _part(t, 0, 0.75, Curves.easeInOutCubic);
      final size = 26 + 30 * _part(t, 0.75, 1);
      return Stack(
        children: [
          Positioned.fromRect(
            rect: Rect.fromCenter(
              center: Offset.lerp(from, to, p)!,
              width: size,
              height: size,
            ),
            child: Opacity(
              opacity: 1 - _part(t, 0.75, 1),
              child: EnergyToken(active: true, size: size),
            ),
          ),
        ],
      );
    },
  );
}

/// Energy that comes out of its deck or goes back, as the player chose to see it.
class const _EnergyShow({
  required final PlayerSeat seat,
  required final EnergyMove move,
  required final EnergyMovePlaces places,

  /// The player can use some of it while this is shown.
  required final ValueGetter<ProjectedPlayerBoard> boardNow,
  required final String deckLabel,
  required final Duration delay,
  required final ValueChanged<Widget> onDone,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final PlayerLook(energyMoves: style, energyGiving: look) = LookScope.of(
      context,
    );
    return _Once(
      delay: delay,
      duration: EnergyMovePainter.timeOf(style),
      onDone: () => onDone(this),
      builder: (context, t) {
        final board = boardNow();
        final attached = cardInPlay(board)
            .fold(0, (sum, card) => sum + card.attachedEnergy);
        return Positioned.fill(
          child: CustomPaint(
            painter: EnergyMovePainter(
              style: style,
              move: move,
              active: board.activeEnergy,
              total: board.activeEnergy + board.restedEnergy + attached,
              places: places,
              look: look,
              deckLabel: deckLabel,
              progress: t,
            ),
          ),
        );
      },
    );
  }
}

/// A ring that bursts where an attack landed, or a shield where it did not.
class const _Blow({
  required final Rect place,
  required final bool landed,
  required final ValueChanged<Widget> onDone,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final color = landed ? colors.danger : colors.leaf;
    return _Once(
      duration: const Duration(milliseconds: 480),
      onDone: () => onDone(this),
      builder: (context, t) {
        final p = Curves.easeOutCubic.transform(t);
        final size = place.shortestSide * (landed ? 0.4 + p : 0.8);
        return Stack(
          children: [
            Positioned.fromRect(
              rect: Rect.fromCenter(
                center: place.center,
                width: size,
                height: size,
              ),
              child: Opacity(
                opacity: 1 - _part(t, 0.4, 1),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: .circle,
                    color: color.withValues(alpha: 0.25),
                    border: Border.all(
                      color: color,
                      width: landed ? 10 * (1 - p) + 2 : 3,
                    ),
                  ),
                  child: Icon(
                    landed ? RealmIcons.sword : RealmIcons.shieldCheck,
                    size: place.shortestSide * 0.4,
                    color: color,
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
