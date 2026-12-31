import 'dart:math';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_looks/corsair_looks.dart';
import 'package:corsair_table/src/table_changes.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final catalog = buildStarterCatalog();

  /// Where each card of [seat] really is. While its owner decides on its
  /// Trigger, a Life card has not left yet.
  Map<String, String> placesIn(GameState state, PlayerSeat seat) {
    final board = state.boardOf(seat);
    final prompt = state.pendingPrompt;
    return {
      if (prompt case LifeTriggerPrompt(:final player, :final lifeCard)
          when player == seat)
        lifeCard.instanceId: 'life',
      // Those that a player looks through are of the deck, or still in the
      // trash.
      if (prompt
          case SelectFromRevealedPrompt(:final player, :final revealedCards)
          when player == seat)
        for (final card in revealedCards) card.instanceId: 'deck',
      for (final (place, cards) in [
        ('deck', board.deck),
        ('hand', board.hand),
        ('trash', board.trash),
        ('life', board.life),
        ('card', [...board.characters, ?board.stage]),
      ])
        for (final card in cards) card.instanceId: place,
    };
  }

  /// What a card of [seat] did that left Life or came to it, as [viewer] sees
  /// it in the effects of the table, with the card if it can be seen.
  List<(String, String?)> shownTo(
    PlayerSeat viewer,
    PlayerSeat seat,
    GameState before,
    GameState after,
  ) {
    final was = placesIn(before, seat);
    final now = placesIn(after, seat);
    String placeOf(TablePlace place, Map<String, String> places) =>
        switch (place.id.split(':')) {
          ['card', final id] => places[id] ?? 'nowhere',
          final parts => parts.first,
        };
    return [
      for (final effect in tableEffectsBetween(
        projectGameState(before, .values.byName(viewer.name)),
        projectGameState(after, .values.byName(viewer.name)),
      ))
        if (effect case CardMoved(:final from, :final to, :final card)
            when effect.seat == seat)
          ('${placeOf(from, was)}>${placeOf(to, now)}', card?.instanceId)
        // The Trigger of the opponent is shown large on its way to the trash.
        else if (effect
            case CardsRevealed(
              cards: (
                seat: final owner,
                lifeCardId: final id?,
                cardIds: _,
                reason: _,
                trashedIds: _,
              ),
            )
            when owner == seat && now[id] == 'trash')
          ('life>trash', id),
    ].where((move) => move.$1.contains('life')).toList();
  }

  Map<String, String> trueMoves(
    PlayerSeat seat,
    GameState before,
    GameState after,
  ) {
    final was = placesIn(before, seat);
    final now = placesIn(after, seat);
    return {
      for (final MapEntry(key: id, value: from) in was.entries)
        if (now[id] case final to?
            when to != from && (from == 'life' || to == 'life'))
          id: '$from>$to',
    };
  }

  test('both players see each card leave Life, and come to it, as it did', () {
    final engine = GameEngine(catalog);
    final random = Random(7);
    final bot = SoloBot(catalog);
    final decks = [
      for (final color in CardColor.values) buildStarterDeck(color),
    ];
    final seen = <String, int>{};
    for (var match = 0; match < 40; match++) {
      var state = engine
          .createMatch(
            matchId: 'm',
            p1Deck: decks[match % decks.length],
            p2Deck: decks[random.nextInt(decks.length)],
            seed: match,
          )
          .valueOrNull!;
      for (var step = 0; step < 600 && !state.isGameOver; step++) {
        final actor =
            state.pendingPrompt?.player ??
            state.battle?.defenderSeat ??
            state.activePlayer;
        final legal = engine.legalActions(state, actor);
        final action = random.nextInt(4) == 0
            ? legal[random.nextInt(legal.length)]
            : bot.chooseAction(state, actor);
        final next = engine.applyAction(state, actor, action).valueOrNull;
        if (next == null) continue;
        // Life is dealt from the deck, all at once.
        if (state.phase != .mulligan && state.phase != .chooseTurnOrder) {
          for (final seat in PlayerSeat.values) {
            final moves = trueMoves(seat, state, next);
            for (final move in moves.values) {
              seen[move] = (seen[move] ?? 0) + 1;
            }
            for (final viewer in PlayerSeat.values) {
              final shown = shownTo(viewer, seat, state, next);
              final reason =
                  '${viewer.name} sees ${seat.name} in match $match after '
                  '${next.log.skip(state.log.length).map((e) => e.message)}';
              expect(
                [for (final (move, _) in shown) move]..sort(),
                moves.values.toList()..sort(),
                reason: reason,
              );
              for (final (move, id) in shown) {
                if (id != null) expect(moves[id], move, reason: reason);
              }
            }
          }
        }
        state = next;
      }
    }
    expect(seen.keys, containsAll(['life>hand', 'life>trash', 'deck>life']));
  });
}
