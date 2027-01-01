import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

import 'small_match.dart';

Map<String, Object?> _look([Map<String, Object?> more = const {}]) => {
  'kind': 'searchTopDeck',
  'lookCount': 4,
  'filter': at('deckTop'),
  ...more,
};

void main() {
  final match = SmallMatch([
    for (final id in ['A', 'B', 'C', 'D', 'E']) card(id),
    card('LOOK', effects: [_look(), ...drawOne]),
    card(
      'TWO',
      effects: [
        _look({'maxPicks': 2}),
      ],
    ),
    card(
      'CALL',
      effects: [
        _look({'to': 'play'}),
        ...drawOne,
      ],
    ),
    card(
      'DUMP',
      effects: [
        _look({'rest': 'trash'}),
      ],
    ),
    card(
      'WHOLE',
      effects: [
        {'kind': 'searchDeck', 'filter': at('deckTop')},
      ],
    ),
  ]);

  /// The ability of [source], with [deck] as the deck from the top.
  GameState used(
    String source, {
    List<String> deck = const ['A', 'B', 'C', 'D', 'E'],
    Set<PlayerSeat> choosers = const {.p1},
    bool order = true,
  }) {
    final state = match.state(mine: [source]);
    return match.use(
      state
          .withBoard(
            .p1,
            state.p1.copyWith(
              deck: [
                for (final (i, id) in deck.indexed)
                  CardInstance(instanceId: 'd$i$id', cardId: id),
              ],
            ),
          )
          .copyWith(choosers: choosers, choosersOrder: order),
      source.toLowerCase(),
    );
  }

  GameState pick(GameState state, String? id) =>
      match.act(state, SelectRevealedCardAction(chosenInstanceId: id));

  List<String> asked(GameState state) => switch (state.pendingPrompt) {
    ArrangeCardsPrompt(:final cards, atBottom: true, player: .p1) => idsOf(
      cards,
    ),
    final other => fail('$other does not ask for the order at the bottom'),
  };

  test('a player orders the cards that are left after a search', () {
    final state = pick(used('LOOK'), 'd1B');
    expect(asked(state), ['d0A', 'd2C', 'd3D']);
    expect(idsOf(state.p1.hand), ['d1B'], reason: 'It draws afterwards.');

    final done = match.act(
      state,
      const ArrangeCardsAction(top: ['d3D', 'd0A', 'd2C']),
    );
    expect(done.pendingPrompt, isNull);
    expect(idsOf(done.p1.hand), ['d1B', 'd4E']);
    expect(idsOf(done.p1.deck), ['d3D', 'd0A', 'd2C']);
  });

  test('also after taking none, and only they see the cards', () {
    final state = pick(used('LOOK'), null);
    expect(asked(state), ['d0A', 'd1B', 'd2C', 'd3D']);
    final seen = jsonEncode(projectGameState(state, .p2).toJson());
    for (final id in asked(state)) {
      expect(seen, isNot(contains(id)));
    }
  });

  test('once, after the last of several picks', () {
    final first = pick(used('TWO'), 'd0A');
    expect(first.pendingPrompt, isA<SelectFromRevealedPrompt>());
    expect(asked(pick(first, 'd2C')), ['d1B', 'd3D']);

    final atOnce = match.act(
      used('TWO'),
      SelectRevealedCardsAction(chosenInstanceIds: const ['d0A', 'd2C']),
    );
    expect(asked(atOnce), ['d1B', 'd3D']);
  });

  test('after the card that the search plays', () {
    final state = pick(used('CALL'), 'd2C');
    expect(idsOf(state.p1.characters), ['call', 'd2C']);
    expect(asked(state), ['d0A', 'd1B', 'd3D']);
    final done = match.act(
      state,
      const ArrangeCardsAction(top: ['d3D', 'd1B', 'd0A']),
    );
    expect(idsOf(done.p1.deck), ['d3D', 'd1B', 'd0A']);
    expect(idsOf(done.p1.hand), ['d4E']);
  });

  test('after the place of the card that the search plays', () {
    var state = pick(
      used('CALL').copyWith(choosersPlace: true, placesAtOnce: true),
      'd2C',
    );
    expect(state.pendingPrompt, isA<ChooseOptionPrompt>());
    state = match.option(state, 1);
    expect(state.p1.characterSpots, [0, 3]);
    expect(asked(state), ['d0A', 'd1B', 'd3D']);
    final done = match.act(
      state,
      const ArrangeCardsAction(top: ['d3D', 'd1B', 'd0A']),
    );
    expect(done.pendingPrompt, isNull);
    expect(idsOf(done.p1.deck), ['d3D', 'd1B', 'd0A']);
    expect(idsOf(done.p1.hand), ['d4E'], reason: 'It draws at the end.');
  });

  test('but not without a choice', () {
    for (final (source, deck) in const [
      ('LOOK', ['A', 'B']),
      ('LOOK', ['A', 'B', 'B', 'B']),
      ('DUMP', ['A', 'B', 'C', 'D', 'E']),
      ('WHOLE', ['A', 'B', 'C', 'D', 'E']),
    ]) {
      final state = pick(used(source, deck: deck), 'd0A');
      expect(state.pendingPrompt, isNull, reason: '$source $deck');
    }
  });

  test('a bot, or a match from before that question, keeps the order', () {
    for (final state in [
      used('LOOK', choosers: const {.p2}),
      used('LOOK', order: false),
    ]) {
      final done = pick(state, 'd1B');
      expect(done.pendingPrompt, isNull);
      expect(idsOf(done.p1.deck), ['d0A', 'd2C', 'd3D']);
    }
  });

  test('the terms of a match say whether it asks', () {
    const old = MatchTerms(choosers: {.p1}, choosersPlace: true);
    final asks = old.withChoosers(const {.p1}, place: true, order: true);
    for (final terms in [old, asks]) {
      final json = jsonDecode(jsonEncode(terms.toJson()));
      expect(MatchTerms.fromJson(json as Map<String, Object?>), terms);
      expect(terms.isFair, isTrue);
    }
    expect(old.toJson().keys, isNot(contains('choosersOrder')));
    expect(asks, isNot(old));
  });
}
