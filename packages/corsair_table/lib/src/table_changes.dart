import 'dart:math' as math;

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_looks/corsair_looks.dart';
import 'package:meta/meta.dart';

import 'cubit/revealed_cards.dart';
import 'cubit/table_state.dart';
import 'ui/life_moves.dart';

/// How long the words of a new turn are there.
const turnBannerTime = Duration(milliseconds: 1600);

/// How long a card that both players may see takes to its new place.
const shownCardTime = Duration(milliseconds: 1050);

/// How long the cards take that go from a trash back into a deck: both players
/// have to see which ones these are.
const returnedCardsTime = Duration(milliseconds: 1700);

/// Something that happened on the table, and that is worth showing.
@immutable
sealed class const TableEffect();

/// How a card moves.
enum CardMoveStyle {
  /// Straight to its new place.
  plain,

  /// Large in the middle for a moment, because it would be gone unread.
  shown,

  /// Side by side in the middle with the others that go the same way, and then
  /// face down.
  returned,

  /// Shaken, and then thrown off the board.
  knockedOut;

  /// How long it takes if it is large in the middle for a moment, or zero.
  Duration get largeTime => switch (this) {
    .shown => shownCardTime,
    .returned => returnedCardsTime,
    .plain || .knockedOut => .zero,
  };
}

/// A card went from one place to another.
final class const CardMoved({
  /// Whose card it is.
  required final PlayerSeat seat,
  required final TablePlace from,
  required final TablePlace to,

  /// The card, or `null` if only its back can be seen.
  required final CardInstance? card,
  final CardMoveStyle style = .plain,

  /// Whether it was face down before.
  final bool turnsUp = false,

  /// Whether it went from a deck to a hand.
  final bool isDrawn = false,
}) extends TableEffect;

/// Energy was attached to a card.
final class const EnergyAttached({
  required final PlayerSeat seat,
  required final TablePlace to,
}) extends TableEffect;

/// A player got Energy from its deck, or returned some to it.
final class const EnergyMoved({
  required final PlayerSeat seat,
  required final EnergyMove move,
}) extends TableEffect;

/// An attack ended at [target]: it [landed], or it was fended off.
final class const AttackEnded({
  /// Who was attacked.
  required final PlayerSeat seat,
  required final TablePlace target,
  required final bool landed,
}) extends TableEffect;

/// A player showed cards that the viewer would not see otherwise.
final class const CardsRevealed(
  final RevealedCards cards, {

  /// Whether the viewer has taken others of them, which go to the hand first.
  final bool isRest = false,

  /// Whether that was after the start of a new turn.
  final bool isInNewTurn = false,
}) extends TableEffect;

/// It is now the turn of [seat], which can be [another] one in a row.
final class const TurnPassed(
  final PlayerSeat seat, {
  final bool another = false,
}) extends TableEffect;

/// Whether [after] is the same match as [before], one step or more later.
bool goesOnFrom(TableActive before, TableActive after) {
  final from = before.projectedState;
  final to = after.projectedState;
  return from.matchId == to.matchId &&
      from.viewer == to.viewer &&
      before.mode == after.mode &&
      (after.mode == .replay
          // Not while somebody looks for a place in the replay.
          ? after.replayStep == (before.replayStep ?? 0) + 1
          : to.sequence > from.sequence);
}

/// Whether a turn starts between [before] and [after] that is shown from its
/// beginning. What was missed is over, and a fast replay has no time for it.
bool startsTurnBetween(TableActive before, TableActive after) =>
    goesOnFrom(before, after) &&
    after.projectedState.turnNumber > before.projectedState.turnNumber &&
    !after.projectedState.isGameOver &&
    !before.reconnecting &&
    !(after.replayPlaying && after.replaySpeed > 1);

/// Whether [table] is a match in which nobody has had a turn. The bot can have
/// chosen who begins before the table is seen, so the hands may be there.
bool isBeforeFirstTurn(TableActive table) =>
    table.mode != .replay &&
    switch (table.projectedState.phase) {
      .chooseTurnOrder || .mulligan => true,
      _ => false,
    };

/// Who put back an opening hand for a new one between [before] and [after].
Set<PlayerSeat> newHandsBetween(
  ProjectedGameState before,
  ProjectedGameState after,
) => {
  for (final entry in after.log.skip(before.log.length))
    // Only the words say it.
    if (entry.type == 'mulligan' && !entry.message.contains('kept the'))
      ?entry.actor,
};

/// How the hands came to a table that opens with them.
List<TableEffect> openingEffects(ProjectedGameState state) => [
  for (final seat in PlayerSeat.values) ..._handOf(state.boardOf(seat)),
];

Iterable<CardMoved> _handOf(ProjectedPlayerBoard board) =>
    switch (board.visibleHand) {
      final hand? => hand.map((card) => _drawn(board.seat, card)),
      null => Iterable.generate(
        board.handCount,
        (_) => _drawn(board.seat, null),
      ),
    };

CardMoved _drawn(PlayerSeat seat, CardInstance? card) => CardMoved(
  seat: seat,
  from: .deck(seat),
  to: card == null ? .hand(seat) : .card(card.instanceId),
  card: card,
  turnsUp: card != null,
  isDrawn: true,
);

/// What happened between [before] and [after], in the order to show it. The
/// viewer has decided nothing in a match that [isWatched].
///
/// A card that an effect plays leaves where it was before its player is asked
/// where it goes, and moves only after the answer. Until then, [origins] keeps
/// where it was. Without them, such a card comes from the middle.
List<TableEffect> tableEffectsBetween(
  ProjectedGameState before,
  ProjectedGameState after, {
  bool isWatched = false,
  Map<String, TablePlace>? origins,
}) {
  final reveals = cardsRevealedBetween(before, after, isWatched: isWatched);
  final inNewTurn = after.log
      .skip(before.log.length)
      .skipWhile((entry) => entry.type != 'turnStarted');
  // They go to the trash from the middle, after they have been read.
  final read = {
    for (final cards in reveals) ...[?cards.lifeCardId, ...cards.trashedIds],
  };
  bool isRead(TableEffect effect) =>
      effect is CardMoved &&
      effect.to == TablePlace.trash(effect.seat) &&
      read.contains(effect.card?.instanceId);
  return [
    ?_blowBetween(before, after),
    for (final seat in PlayerSeat.values)
      ?_energyBetween(before.boardOf(seat), after.boardOf(seat)),
    for (final seat in PlayerSeat.values)
      if (newHandsBetween(before, after).contains(seat))
        ..._handOf(after.boardOf(seat))
      else
        ..._movesOf(
          before.boardOf(seat),
          after.boardOf(seat),
          lives: LifeMoves(before: before, after: after, seat: seat),
          backToHand: _fromTrashToHiddenHand(before, after, seat),
          origins: origins,
        ).where((effect) => !isRead(effect)),
    for (final cards in reveals)
      CardsRevealed(
        cards,
        isRest: isRestOfSearch(before, cards),
        isInNewTurn: inNewTurn.any(
          (entry) => identical(entry.revealedCardIds, cards.cardIds),
        ),
      ),
    if (!after.isGameOver)
      if (before.activePlayer != after.activePlayer)
        TurnPassed(after.activePlayer)
      else if (before.nextTurnOf == after.activePlayer &&
          before.turnNumber < after.turnNumber)
        TurnPassed(after.activePlayer, another: true),
  ];
}

/// How long it takes until everything that was revealed between [before] and
/// [after] has been read. See [tableEffectsBetween] for [isWatched].
Duration timeToRead(
  ProjectedGameState before,
  ProjectedGameState after, {
  bool isWatched = false,
}) {
  final effects = tableEffectsBetween(before, after, isWatched: isWatched);
  final reveals = effects.whereType<CardsRevealed>();
  return reveals.isEmpty
      ? .zero
      : reveals.fold(
          beforeReveals(effects),
          (sum, reveal) => sum + revealTime(reveal.cards),
        );
}

/// The same for two states of a table.
Duration readingTime(TableActive before, TableActive after) => timeToRead(
  before.projectedState,
  after.projectedState,
  isWatched: after.mode == .replay,
);

/// The names of the cards that were played between [before] and [after] and
/// whose abilities leave something out, or of the Leaders with that if there was
/// no [before].
Set<String> unfinishedPlayed(
  ProjectedGameState? before,
  ProjectedGameState after,
  CardCatalog catalog,
) {
  final unfinished = catalog.manifest.cards.where((card) => card.isUnfinished);
  if (before == null) {
    final leaders = {
      for (final seat in PlayerSeat.values) after.boardOf(seat).leader.cardId,
    };
    return {
      for (final card in unfinished)
        if (leaders.contains(card.id)) card.nameWithId,
    };
  }
  const played = {
    'cardPlayed', 'counterEventPlayed', 'lifeTriggerActivated', //
  };
  // Each names one card. That is all the opponent may know of one that has gone
  // back to a hand or a deck since.
  final texts = [
    for (final entry in after.log)
      if (entry.sequence > before.sequence && played.contains(entry.type))
        entry.message,
  ];
  return {
    for (final card in unfinished)
      if (texts.any((text) => text.contains(card.nameWithId))) card.nameWithId,
  };
}

AttackEnded? _blowBetween(ProjectedGameState before, ProjectedGameState after) {
  final battle = before.battle;
  if (battle == null) return null;
  final target = battle.targetInstanceId;
  final seat = battle.defenderSeat;
  final landed =
      after.findInPlay(target) == null ||
      after.boardOf(seat).life.length < before.boardOf(seat).life.length ||
      after.winner == seat.opponent;
  // A Life card can ask its owner something before the battle is over. By then
  // the blow has been seen.
  final fendedOff = after.battle == null && before.pendingPrompt == null;
  return landed || fendedOff
      ? AttackEnded(seat: seat, target: .card(target), landed: landed)
      : null;
}

EnergyMoved? _energyBetween(
  ProjectedPlayerBoard before,
  ProjectedPlayerBoard after,
) {
  final gained = before.energyDeck - after.energyDeck;
  if (gained == 0) return null;
  final active = after.activeEnergy - before.activeEnergy;
  final rested = after.restedEnergy - before.restedEnergy;
  return EnergyMoved(
    seat: after.seat,
    move: EnergyMove(
      isGain: gained > 0,
      amount: gained.abs(),
      isRested: gained > 0
          ? rested > 0 && active <= 0
          : rested < 0 && active >= 0,
      left: after.energyDeck,
    ),
  );
}

List<CardInstance> cardInPlay(ProjectedPlayerBoard board) => [
  board.leader,
  ?board.stage,
  ...board.laidCharacters,
];

/// The cards of [seat] that went from its trash to a hand that the viewer does
/// not see. Only the words of the log say that they are not in the deck.
Set<String> _fromTrashToHiddenHand(
  ProjectedGameState before,
  ProjectedGameState after,
  PlayerSeat seat,
) {
  if (after.boardOf(seat).visibleHand != null) return const {};
  final told = {
    for (final entry in after.log.skip(before.log.length))
      if (entry.type == 'cardsWent' && entry.message.endsWith("'s hand."))
        ...entry.targetInstanceIds,
  };
  return {
    for (final card in before.boardOf(seat).trash)
      if (told.contains(card.instanceId)) card.instanceId,
  };
}

Iterable<TableEffect> _movesOf(
  ProjectedPlayerBoard before,
  ProjectedPlayerBoard after, {
  required LifeMoves lives,
  required Set<String> backToHand,
  required Map<String, TablePlace>? origins,
}) sync* {
  final seat = after.seat;
  final wasInPlay = {
    for (final card in cardInPlay(before)) card.instanceId: card,
  };
  final wasInHand = {
    for (final card in before.visibleHand ?? const <CardInstance>[])
      card.instanceId,
  };
  final wasTrash = {for (final card in before.trash) card.instanceId};
  // Cards that left a hidden hand.
  var played = 0;
  TablePlace origin(String id) {
    if (before.unplaced.contains(id)) {
      return origins?[id] ?? const .middle();
    }
    if (wasInPlay.containsKey(id) || wasInHand.contains(id)) return .card(id);
    if (wasTrash.contains(id)) return .trash(seat);
    if (lives.take(id)) return .life(seat);
    if (before.visibleHand == null &&
        (before.deckCount == after.deckCount ||
            before.handCount - after.handCount > played)) {
      played++;
      return .hand(seat);
    }
    return .deck(seat);
  }

  final binned = [
    for (final card in after.trash)
      if (!wasTrash.contains(card.instanceId)) card,
  ];
  final fromHand = <CardInstance>[];
  for (final card in binned) {
    final id = card.instanceId;
    final from = origin(id);
    if (wasInPlay.containsKey(id)) {
      yield CardMoved(
        seat: seat,
        from: from,
        to: .trash(seat),
        card: wasInPlay[id],
        style: .knockedOut,
      );
    } else if (wasInHand.contains(id) || from == TablePlace.hand(seat)) {
      fromHand.add(card);
    } else {
      yield CardMoved(
        seat: seat,
        from: from,
        to: .trash(seat),
        card: card,
        turnsUp: true,
      );
    }
  }
  for (final card in fromHand) {
    final id = card.instanceId;
    yield CardMoved(
      seat: seat,
      from: wasInHand.contains(id) ? .card(id) : .hand(seat),
      to: .trash(seat),
      card: card,
      // Several at once were discarded. One was used, and does something.
      style: fromHand.length == 1 ? .shown : .plain,
      turnsUp: !wasInHand.contains(id),
    );
  }

  // Taken back from play, to where it cannot be seen any more.
  final seen = {
    for (final card in [
      ...after.trash,
      ...cardInPlay(after),
      ...after.characters,
      ...?after.visibleHand,
    ])
      card.instanceId,
  };
  var toDeck = 0;
  for (final MapEntry(key: id, value: card) in wasInPlay.entries) {
    if (seen.contains(id)) continue;
    final to = lives.put(id)
        ? TablePlace.life(seat)
        : after.visibleHand == null && after.handCount > before.handCount
        ? TablePlace.hand(seat)
        : TablePlace.deck(seat);
    if (to == TablePlace.deck(seat)) toDeck++;
    yield CardMoved(seat: seat, from: .card(id), to: to, card: card);
  }

  for (final card in [...?before.visibleHand, ...before.trash]) {
    final id = card.instanceId;
    if (seen.contains(id)) continue;
    final to = lives.put(id)
        ? TablePlace.life(seat)
        : backToHand.contains(id)
        ? TablePlace.hand(seat)
        : TablePlace.deck(seat);
    if (to == TablePlace.deck(seat)) toDeck++;
    final isOwn = wasInHand.contains(id);
    yield CardMoved(
      seat: seat,
      from: isOwn ? .card(id) : .trash(seat),
      to: to,
      card: card,
      style: !isOwn && to == TablePlace.deck(seat) ? .returned : .plain,
    );
  }

  for (final id in after.unplaced) {
    // It has left where it was, and is seen to move once it has a place.
    if (before.unplaced.contains(id)) continue;
    final from = origin(id);
    origins?[id] = from;
  }
  for (final card in cardInPlay(after)) {
    final id = card.instanceId;
    final earlier = wasInPlay[id];
    if (earlier == null || before.unplaced.contains(id)) {
      final from = origin(id);
      yield CardMoved(
        seat: seat,
        from: from,
        to: .card(id),
        card: card,
        turnsUp:
            from == TablePlace.deck(seat) ||
            from == TablePlace.life(seat) ||
            from == TablePlace.hand(seat),
      );
    } else if (card.attachedEnergy > earlier.attachedEnergy) {
      yield EnergyAttached(seat: seat, to: .card(id));
    }
  }

  if (after.visibleHand case final hand?) {
    final added = [
      for (final card in hand)
        if (!wasInHand.contains(card.instanceId)) card,
    ];
    final origins = {
      for (final id in lives.lifeFirst([
        for (final card in added)
          if (!wasInPlay.containsKey(card.instanceId) &&
              !wasTrash.contains(card.instanceId))
            card.instanceId,
      ]))
        id: origin(id),
    };
    for (final card in added) {
      final from = origins[card.instanceId] ?? origin(card.instanceId);
      yield from == TablePlace.deck(seat)
          ? _drawn(seat, card)
          : CardMoved(
              seat: seat,
              from: from,
              to: .card(card.instanceId),
              card: card,
              turnsUp: true,
            );
    }
  } else {
    // Of a hidden hand, only how many cards it has got can be seen.
    final gained =
        after.handCount - before.handCount + played - backToHand.length;
    final taken = lives.takeHidden(gained);
    final drawn = before.deckCount - after.deckCount + toDeck;
    for (var i = 0; i < math.min(gained, taken + drawn); i++) {
      yield i < taken
          ? CardMoved(
              seat: seat,
              from: .life(seat),
              to: .hand(seat),
              card: null,
            )
          : _drawn(seat, null);
    }
    for (var i = gained; i < 0; i++) {
      final isToLife = lives.put();
      if (!isToLife && after.deckCount - before.deckCount <= toDeck) break;
      if (!isToLife) toDeck++;
      yield CardMoved(
        seat: seat,
        from: .hand(seat),
        to: isToLife ? .life(seat) : .deck(seat),
        card: null,
      );
    }
  }

  // Between two piles, no card is seen.
  for (
    var i = lives.takeHidden(after.deckCount - before.deckCount - toDeck);
    i > 0;
    i--
  ) {
    yield CardMoved(seat: seat, from: .life(seat), to: .deck(seat), card: null);
  }
  while (lives.put()) {
    yield CardMoved(seat: seat, from: .deck(seat), to: .life(seat), card: null);
  }
}

/// How long revealed cards wait for what else is large in the middle.
Duration beforeReveals(List<TableEffect> effects) =>
    effects.any((effect) => effect is TurnPassed)
    ? turnBannerTime
    : timeOfLargest(effects);

/// How long the one of [effects] takes that is large in the middle for the
/// longest time.
Duration timeOfLargest(Iterable<TableEffect> effects) => effects
    .whereType<CardMoved>()
    .map((move) => move.style.largeTime)
    .fold(.zero, (most, time) => time > most ? time : most);
