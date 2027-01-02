import 'package:corsair_core/corsair_core.dart';

/// Why a player shows cards to both players.
enum RevealReason {
  /// An effect only wants them to be seen.
  shown,

  /// It was looked for and taken into the hand.
  taken,

  /// Its trigger is used.
  trigger,

  /// They went from the deck to the trash.
  trashed,

  /// They went from the hand to the trash, and chance picked them.
  trashedAtRandom;

  /// Whether they end in the trash.
  bool get isTrashed => this == .trashed || this == .trashedAtRandom;
}

/// Cards that the player in `seat` showed to both players at once, or whose deck
/// or hand lost them to the trash. `lifeCardId` is the one that was a Life card until
/// its trigger was used, and `trashedIds` are the copies that went to the trash.
typedef RevealedCards = ({
  PlayerSeat seat,
  List<String> cardIds,
  RevealReason reason,
  String? lifeCardId,
  List<String> trashedIds,
});

/// What was revealed between [before] and [after], one after the other, without
/// what the viewer has in front of them anyway: a card that they have searched,
/// those from which they choose now, and a Life card whose trigger they have
/// just decided to use. Who only watches has [isWatched] a match, and has not
/// been asked about that one. What goes to the trash is always shown, also the
/// rest of a search to who made it.
List<RevealedCards> cardsRevealedBetween(
  ProjectedGameState before,
  ProjectedGameState after, {
  bool isWatched = false,
}) => [
  for (final entry in after.log.skip(before.log.length))
    if (entry.actor case final seat? when entry.revealedCardIds.isNotEmpty)
      if (_trashing.contains(entry.type))
        (
          // An effect of the other player can do it.
          seat: _ownerOf(after, entry) ?? seat,
          cardIds: entry.revealedCardIds,
          reason: entry.type == 'cardsWentAtRandom'
              ? .trashedAtRandom
              : .trashed,
          lifeCardId: null,
          trashedIds: entry.targetInstanceIds,
        )
      else if (!_inView(
            after,
            seat,
            entry,
          ).containsAll(entry.revealedCardIds) &&
          (isWatched || !_hasDecided(before, seat, entry)))
        (
          seat: seat,
          cardIds: entry.revealedCardIds,
          reason: switch (entry.type) {
            'searchResolved' => .taken,
            'lifeTriggerActivated' => .trigger,
            _ => .shown,
          },
          lifeCardId: entry.type == 'lifeTriggerActivated'
              ? entry.sourceInstanceId
              : null,
          trashedIds: const [],
        ),
];

/// The entries that have revealed cards only if a deck or, by chance, a hand
/// lost them to the trash.
const _trashing = {'cardsMoved', 'cardsWent', 'cardsWentAtRandom'};

/// In whose trash the cards of [entry] are.
PlayerSeat? _ownerOf(ProjectedGameState state, GameLogEntry entry) => PlayerSeat
    .values
    .where(
      (seat) => state
          .boardOf(seat)
          .trash
          .any((card) => entry.targetInstanceIds.contains(card.instanceId)),
    )
    .firstOrNull;

/// Whether the viewer has just chosen among [cards], which go to the trash.
bool isRestOfSearch(ProjectedGameState before, RevealedCards cards) =>
    cards.trashedIds.isNotEmpty &&
    switch (before.pendingPrompt) {
      VisiblePrompt(prompt: SelectFromRevealedPrompt(:final revealedCards)) => {
        for (final card in revealedCards) card.instanceId,
      }.containsAll(cards.trashedIds),
      _ => false,
    };

/// Whether the viewer was asked about the trigger that [entry] is about.
bool _hasDecided(
  ProjectedGameState before,
  PlayerSeat seat,
  GameLogEntry entry,
) => switch (before.pendingPrompt) {
  VisiblePrompt(prompt: LifeTriggerPrompt(:final player, :final lifeCard)) =>
    player == seat && lifeCard.instanceId == entry.sourceInstanceId,
  _ => false,
};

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
  // A trigger can ask about a second copy of its own card.
  if (entry.type != 'lifeTriggerActivated')
    if (state.pendingPrompt
        case VisiblePrompt(
          prompt: SelectFromRevealedPrompt(:final player, :final revealedCards),
        )
        when player == seat)
      for (final card in revealedCards) card.cardId,
};

/// How long [cards] can be seen: enough to read them, and what a trigger does.
Duration revealTime(RevealedCards cards) => cards.reason == .trigger
    ? const Duration(milliseconds: 3200)
    : Duration(
        milliseconds: (2200 + 400 * cards.cardIds.length).clamp(0, 5000),
      );
