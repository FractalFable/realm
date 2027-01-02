part of 'table_effects.dart';

/// Something large in the middle that has to be read, so that the next one waits
/// until it is over.
abstract class const _ToRead({super.key}) extends StatelessWidget;

/// Cards that a player reveals, or a deck or hand loses to the trash, large in the middle
/// of both boards for as long as it takes to read them, with whose they are.
class const _Reveal({
  required final List<CardDefinition> cards,
  required final GameWords words,

  /// Who reveals them, or [namelessPlayer].
  required final String by,

  /// Whether they go from the deck of [by] to the trash, face up one after the
  /// other.
  required final bool isTrashed,

  /// Whether they go there from the hand instead, and chance picked them.
  required final bool isAtRandom,

  /// See [_Once.leaves].
  required final Listenable? leaves,

  /// Whether they belong to the side at the bottom of the table.
  required final bool isMine,

  /// Where both boards are.
  required final Rect boards,

  /// From where they come and where they go, if they were taken from a deck.
  required final Rect? from,
  required final Rect? to,
  required final Duration time,
  required final Duration delay,
  required final ValueChanged<Widget> onStart,
  required final ValueChanged<Widget> onDone,
  super.key,
}) extends _ToRead {
  static const _gap = 12.0;

  String get _text {
    if (isTrashed) {
      final whose = by == namelessPlayer ? 'your' : "$by's";
      final from = '$whose ${isAtRandom ? 'hand' : 'deck'}';
      final chance = isAtRandom ? ' at random' : '';
      final trash = words.trash == 'Trash' ? 'trash' : words.trash;
      return switch (cards) {
        [final card] =>
          '${card.nameWithId} goes from $from to the $trash$chance',
        _ => '${cards.length} cards go from $from to the $trash$chance',
      };
    }
    final verb = by == namelessPlayer ? 'reveal' : 'reveals';
    return switch (cards) {
      [final card] => '$by $verb ${card.nameWithId}',
      _ => '$by $verb ${cards.length} cards',
    };
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isStill = MediaQuery.disableAnimationsOf(context);
    final caption = DecoratedBox(
      decoration: BoxDecoration(
        color: BannerColors.dark.withValues(alpha: 0.88),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: colors.ember, width: 2),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Text(
          _text,
          key: const ValueKey('corsair_reveal_text'),
          maxLines: 1,
          style: context.texts.title.copyWith(color: BannerColors.other),
        ),
      ),
    );
    final room = Size(
      boards.width * 0.94,
      math.max(60, boards.height * 0.94 - 80),
    );
    final width = cardWidthFor(
      cards.length,
      room,
      most: 300,
      least: 24,
      gap: _gap,
    );
    // How much of the whole time a part of so many milliseconds is.
    double share(int milliseconds) => milliseconds / time.inMilliseconds;
    return _Once(
      delay: delay,
      duration: time,
      isToRead: true,
      leaves: leaves,
      onStart: () => onStart(this),
      onDone: () => onDone(this),
      builder: (context, t) {
        final up = isStill
            ? (t > 0 ? 1.0 : 0.0)
            : _part(t, 0, share(320), Curves.easeOutCubic);
        final off = isStill
            ? 0.0
            : _part(
                t,
                1 - share(_Once.leaveTime.inMilliseconds),
                1,
                Curves.easeInCubic,
              );
        // From -1, its back, to 1, its face.
        double turnOf(int index) {
          if (from == null || isStill) return 1;
          final start = isTrashed
              ? 260 + math.min(110, 900 ~/ cards.length) * index
              : 60;
          return _part(t, share(start), share(start + 240)) * 2 - 1;
        }

        Offset away(Rect? place) =>
            place == null ? Offset.zero : place.center - boards.center;
        return Positioned.fromRect(
          rect: boards,
          child: Opacity(
            opacity: from == null || isStill
                ? up * (1 - off)
                : (t > 0 ? 1 - (to == null ? off : 0.4 * off) : 0),
            child: Column(
              mainAxisAlignment: .center,
              children: [
                Transform.translate(
                  offset: away(from) * (1 - up) + away(to) * off,
                  child: Transform.scale(
                    scale: 0.3 + 0.7 * up * (1 - off),
                    child: SizedBox(
                      width: room.width,
                      child: Wrap(
                        alignment: .center,
                        spacing: _gap,
                        runSpacing: _gap,
                        children: [
                          for (final (index, card) in cards.indexed)
                            Transform.scale(
                              scaleX: math.max(0.05, turnOf(index).abs()),
                              child: turnOf(index) < 0
                                  ? CardBackTile(
                                      isMine: isMine,
                                      width: width,
                                      height: BoardCardTile.heightFor(width),
                                    )
                                  : BoardCardTile(
                                      definition: card,
                                      words: words,
                                      width: width,
                                    ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: _gap),
                Opacity(
                  opacity: up * (1 - off),
                  // Smaller rather than cut, or the number is gone.
                  child: FittedBox(fit: .scaleDown, child: caption),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
