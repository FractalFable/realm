import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

import 'small_match.dart';

void main() {
  final match = SmallMatch([
    for (final (i, id) in const ['A', 'B', 'C'].indexed)
      card(id, more: {'cost': i + 1, 'power': 1000 * (i + 1)}),
    card(
      'LOOK',
      effects: [
        {'kind': 'arrangeTopDeck', 'count': 3},
      ],
    ),
    for (final (id, from) in [
      ('SINK', at('hand')),
      ('BULLY', at('hand', 'opponent')),
      ('HEAL', at('trash', 'any')),
    ])
      card(
        id,
        effects: [
          {
            'kind': 'moveCards',
            'target': from,
            'to': 'deckTopOrBottom',
            'maxTargets': 2,
            if (id == 'BULLY') 'chosenBy': 'opponent',
          },
          ...drawOne,
        ],
      ),
  ]);

  ArrangeCardsPrompt asked(GameState state) =>
      state.pendingPrompt! as ArrangeCardsPrompt;
  const top = ArrangeCardsAction(top: ['h_c', 'h_a']);
  const bottom = ArrangeCardsAction(top: [], bottom: ['h_c', 'h_a']);

  group('two cards of the hand', () {
    GameState chosen() => match.choose(
      match.use(match.state(mine: ['SINK'], hand: ['A', 'B', 'C']), 'sink'),
      ['h_a', 'h_c'],
    );

    test('are put in order together, once', () {
      expect(idsOf(asked(chosen()).cards), ['h_a', 'h_c']);
      expect(asked(chosen()).toBottom, isTrue);
      final done = match.act(chosen(), bottom);
      expect(done.pendingPrompt, isNull);
      expect(idsOf(done.p1.deck).skip(19), ['h_c', 'h_a']);
      expect(idsOf(done.p1.hand), ['h_b', 'p1_d0']);

      final drawn = match.act(chosen(), top);
      expect(idsOf(drawn.p1.hand), ['h_b', 'h_c']);
      expect(drawn.p1.deck.first.instanceId, 'h_a');
    });

    test('cannot go to both ends', () {
      final split = match.engine.applyAction(
        chosen(),
        .p1,
        const ArrangeCardsAction(top: ['h_a'], bottom: ['h_c']),
      );
      expect(split.errorOrNull?.code, RuleErrorCode.invalidPromptResponse);
    });

    test('stay a secret', () {
      for (final state in [chosen(), match.act(chosen(), bottom)]) {
        final seen = jsonEncode(projectGameState(state, .p2).toJson());
        for (final secret in ['h_a', 'h_c', 'A (A)', 'C (C)']) {
          expect(seen, isNot(contains(secret)));
        }
      }
    });
  });

  test('a single card only goes to one end', () {
    final state = match.choose(
      match.use(match.state(mine: ['SINK'], hand: ['A', 'B']), 'sink'),
      ['h_a'],
    );
    expect(state.pendingPrompt, isA<ChooseOptionPrompt>());
    expect(match.option(state, 1).p1.deck.last.instanceId, 'h_a');
  });

  test('the opponent arranges what they chose from their own hand', () {
    var state = match.use(
      match.state(mine: ['BULLY'], theirHand: ['A', 'B', 'C']),
      'bully',
    );
    state = match.choose(state, ['h_a', 'h_c']);
    expect(
      (asked(state).player, asked(state).owner),
      (PlayerSeat.p2, PlayerSeat.p2),
    );
    state = match.act(state, bottom);
    expect(idsOf(state.p2.deck).skip(20), ['h_c', 'h_a']);
    // The rest of the ability belongs to its own player.
    expect(state.p1.hand, hasLength(1));
    expect(state.p2.hand, hasLength(1));
  });

  test('each deck gets its own cards', () {
    final start = match.state(mine: ['HEAL'], trash: ['A']);
    final state = match.choose(
      match.use(
        start.withBoard(
          .p2,
          start.p2.copyWith(
            trash: [CardInstance(instanceId: 't_b', cardId: 'B')],
          ),
        ),
        'heal',
      ),
      ['t_b', 't_a'],
    );
    expect(asked(state).owner, PlayerSeat.p1);
    final next = match.act(
      state,
      const ArrangeCardsAction(top: [], bottom: ['t_a']),
    );
    expect(
      (asked(next).player, asked(next).owner),
      (PlayerSeat.p1, PlayerSeat.p2),
    );
    final done = match.act(next, const ArrangeCardsAction(top: ['t_b']));
    expect(done.p1.deck.last.instanceId, 't_a');
    expect(done.p2.deck.first.instanceId, 't_b');
    expect(done.pendingPrompt, isNull);
  });

  test('nobody may put a whole hand in order that they cannot see', () {
    SmallMatch playing(String to) => SmallMatch([
      card(
        'GRAB',
        effects: [
          {
            'kind': 'moveCards',
            'target': at('hand', 'opponent'),
            'to': to,
            'allTargets': true,
          },
        ],
      ),
    ]);
    expect(() => playing('deckTopOrBottom'), throwsFormatException);
    expect(playing('deckBottom').catalog['GRAB'], isNotNull);
  });

  group('cards from the top of the deck', () {
    final state = match.state(mine: ['LOOK']);
    GameState look({bool splits = false}) => match.use(
      state
          .withBoard(
            .p1,
            state.p1.copyWith(
              deck: [
                for (final id in ['A', 'C', 'B'])
                  CardInstance(instanceId: 'd$id', cardId: id),
                ...state.p1.deck,
              ],
            ),
          )
          .copyWith(splitsEnds: splits),
      'look',
    );
    const split = ArrangeCardsAction(top: ['dC'], bottom: ['dA', 'dB']);

    test('are only split in a match from before the rule', () {
      expect(
        match.engine.applyAction(look(), .p1, split).errorOrNull,
        isNotNull,
      );
      final done = match.act(look(splits: true), split);
      expect(done.p1.deck.first.instanceId, 'dC');
      expect(idsOf(done.p1.deck).skip(21), ['dA', 'dB']);
    });

    test('nobody is offered a split, and every order on top is there', () {
      for (final splits in [false, true]) {
        final legal = match.engine
            .legalActions(look(splits: splits), .p1)
            .cast<ArrangeCardsAction>();
        expect(
          {for (final a in legal) a.top.join()},
          {'', 'dAdBdC', 'dAdCdB', 'dBdAdC', 'dBdCdA', 'dCdAdB', 'dCdBdA'},
        );
        expect(legal, hasLength(7));
        expect(legal.every((a) => a.top.isEmpty || a.bottom.isEmpty), isTrue);
      }
    });

    for (final difficulty in BotDifficulty.values) {
      test('${difficulty.name} bots put all at one end', () {
        final action = SoloBot(
          match.catalog,
          difficulty: difficulty,
        ).chooseAction(look(), .p1);
        final done = match.engine.applyAction(look(), .p1, action);
        expect(done.errorOrNull, isNull, reason: '$action');
      });
    }
  });

  test('matches from before say nothing about it, and may split', () {
    final record = ReplayRecord(
      matchId: 'm',
      packVersion: '1',
      seed: 1,
      p1Deck: DeckList(name: 'D', leaderId: 'LEAD', mainDeck: const []),
      p2Deck: DeckList(name: 'D', leaderId: 'LEAD', mainDeck: const []),
      actions: const [],
    );
    final json = (jsonDecode(jsonEncode(record.toJson())) as Map)
        .cast<String, Object?>();
    expect(ReplayRecord.fromJson(json).terms, MatchTerms.standard);
    final old = ReplayRecord.fromJson({...json}..remove('terms'));
    expect(old.terms, const MatchTerms(splitsEnds: true, skipsWhenFull: true));
    expect(old.terms.isFair, isTrue);
    final again = (jsonDecode(jsonEncode(old.toJson())) as Map)
        .cast<String, Object?>();
    expect(ReplayRecord.fromJson(again).terms.splitsEnds, isTrue);
    expect(MatchTerms.fromJson(const {'freeDecks': true}).splitsEnds, isTrue);
    expect(old.terms.withChoosers(const {.p1}).splitsEnds, isFalse);
  });
}
