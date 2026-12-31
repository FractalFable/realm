import 'package:corsair_core/corsair_core.dart';

/// How many copies of each card of [deck] the player in [seat] still has in the
/// deck or face down as Life in [state], by the number of the card.
///
/// Which of the two is hidden, so this only counts them together, from what the
/// player can see.
Map<String, int> cardsLeft(
  DeckList deck,
  ProjectedGameState state,
  PlayerSeat seat,
) {
  final left = <String, int>{};
  for (final DeckEntry(:cardId, :count) in deck.mainDeck) {
    left[cardId] = (left[cardId] ?? 0) + count;
  }
  // A card can be on the other side of the table, and it is named after its
  // owner.
  final seen = {
    for (final board in [state.p1, state.p2]) ...{
      for (final card in [
        ...board.characters,
        ?board.stage,
        ...board.trash,
        ...?board.visibleHand,
      ])
        card.instanceId: card.cardId,
      for (final slot in board.life) slot.instanceId: ?slot.cardId,
    },
    // These are nowhere until the player has chosen.
    if (state.pendingPrompt case VisiblePrompt(:final prompt))
      for (final card in switch (prompt) {
        SelectFromRevealedPrompt(:final revealedCards) => revealedCards,
        LifeTriggerPrompt(:final lifeCard) => [lifeCard],
        _ => const <CardInstance>[],
      })
        card.instanceId: card.cardId,
  };
  for (final MapEntry(key: instanceId, value: cardId) in seen.entries) {
    if (!instanceId.startsWith('${seat.name}_')) continue;
    if (left[cardId] case final count? when count > 0) left[cardId] = count - 1;
  }
  return left;
}
