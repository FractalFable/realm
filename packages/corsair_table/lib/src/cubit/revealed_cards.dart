import 'package:corsair_core/corsair_core.dart';

/// Cards that the player in `seat` showed to both players at once. A card goes
/// `toHand` if it was looked for and taken.
typedef RevealedCards = ({PlayerSeat seat, List<String> cardIds, bool toHand});

/// What was revealed between [before] and [after], one after the other, without
/// what the viewer has in front of them anyway: a card that they have searched,
/// and those from which they choose now.
List<RevealedCards> cardsRevealedBetween(
  ProjectedGameState before,
  ProjectedGameState after,
) => [
  for (final entry in after.log.skip(before.log.length))
    if (entry.actor case final seat? when entry.revealedCardIds.isNotEmpty)
      if (!_inView(after, seat, entry).containsAll(entry.revealedCardIds))
        (
          seat: seat,
          cardIds: entry.revealedCardIds,
          toHand: entry.type == 'searchResolved',
        ),
];

Set<String> _inView(
  ProjectedGameState state,
  PlayerSeat seat,
  GameLogEntry entry,
) => {
  // Any other card can be a second copy of one in the hand.
  if (entry.type == 'searchResolved')
    for (final card
        in state.boardOf(seat).visibleHand ?? const <CardInstance>[])
      card.cardId,
  if (state.pendingPrompt
      case VisiblePrompt(
        prompt: SelectFromRevealedPrompt(:final player, :final revealedCards),
      )
      when player == seat)
    for (final card in revealedCards) card.cardId,
};

/// How long [count] revealed cards can be seen: enough to read them.
Duration revealTime(int count) =>
    Duration(milliseconds: (2200 + 400 * count).clamp(0, 5000));
