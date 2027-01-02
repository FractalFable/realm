import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

import 'small_match.dart';

void main() {
  final match = SmallMatch([
    card('NEW', more: {'cost': 0}),
    card('ALSO', more: {'cost': 0}),
    card(
      'KO',
      effects: [
        {
          'kind': 'koTarget',
          'target': at('character'),
          'minTargets': 1,
          'maxTargets': 1,
        },
      ],
      more: {'cost': 0},
    ),
    card(
      'CALL',
      effects: [
        {'kind': 'playCard', 'target': at('hand'), 'maxTargets': 1},
      ],
    ),
    card(
      'TWO',
      effects: [
        {
          'kind': 'playCard',
          'target': at('hand'),
          'minTargets': 2,
          'maxTargets': 2,
        },
      ],
    ),
    for (final (id, count) in [('BOOST', 1), ('BOTH', 2)])
      card(
        id,
        effects: [
          {
            'kind': 'playCard',
            'target': at('hand'),
            'minTargets': count,
            'maxTargets': count,
          },
          {
            'kind': 'modifyPower',
            'target': at('leader'),
            'delta': 2000,
            'duration': 'thisTurn',
          },
          {'kind': 'draw', 'count': 1},
        ],
      ),
    card(
      'TOP',
      effects: [
        {
          'kind': 'revealTopLife',
          'filter': {'owner': 'self', 'zone': 'life'},
          'effects': [
            {
              'kind': 'mayDo',
              'effects': [
                {
                  'kind': 'playCard',
                  'target': at('life', 'self', {'chosen': true}),
                  'minTargets': 1,
                },
              ],
              'ifDone': [
                {
                  'kind': 'modifyPower',
                  'target': at('leader'),
                  'delta': 2000,
                  'duration': 'thisTurn',
                },
              ],
            },
          ],
        },
      ],
    ),
    card(
      'LAST',
      effects: [
        {'kind': 'playFromTrash', 'maxCost': 9},
      ],
      ability: {'trigger': 'onKO'},
    ),
    card(
      'LIFE',
      effects: [
        {
          'kind': 'playCard',
          'target': at('trash', 'self', {'onlySelf': true}),
          'minTargets': 1,
        },
      ],
      ability: {'trigger': 'lifeTrigger'},
    ),
  ]);

  /// The ID of the Character on each of the five spots.
  List<String?> spots(BoardView board) => [
    for (var i = 0; i < 5; i++) board.characterOn(i)?.instanceId,
  ];

  GameState playTo(GameState state, String id, int spot, {String? trash}) =>
      match.act(
        state,
        PlayCardAction(
          handInstanceId: 'h_$id',
          spot: spot,
          trashCharacterInstanceId: trash,
        ),
      );

  RuleErrorCode? refusal(GameState state, PlayCardAction action) =>
      match.engine.applyAction(state, .p1, action).errorOrNull?.code;

  test('a Character stays on its spot when another one leaves', () {
    var state = match.state(
      mine: ['PLAIN', 'KO', 'PLAIN'],
      hand: ['NEW', 'ALSO'],
    );
    expect(spots(state.p1), ['plain', 'ko', 'plain2', null, null]);
    state = match.choose(match.use(state, 'ko'), ['plain']);
    expect(spots(state.p1), [null, 'ko', 'plain2', null, null]);
    // The rules still see them in the order in which they were played.
    expect(idsOf(state.p1.characters), ['ko', 'plain2']);

    // Nobody chooses: the first free spot, and then the next one.
    state = match.play(state, 'new');
    expect(spots(state.p1), ['h_new', 'ko', 'plain2', null, null]);
    expect(idsOf(state.p1.characters), ['ko', 'plain2', 'h_new']);
    state = match.play(state, 'also');
    expect(spots(state.p1), ['h_new', 'ko', 'plain2', 'h_also', null]);
  });

  test('a player chooses any free spot', () {
    final state = match.state(mine: ['PLAIN'], hand: ['NEW', 'ALSO']);
    var next = playTo(state, 'new', 4);
    expect(spots(next.p1), ['plain', null, null, null, 'h_new']);
    next = playTo(next, 'also', 2);
    expect(spots(next.p1), ['plain', null, 'h_also', null, 'h_new']);
    for (final spot in [0, 5, -1]) {
      expect(
        refusal(state, PlayCardAction(handInstanceId: 'h_new', spot: spot)),
        RuleErrorCode.invalidTarget,
      );
    }
  });

  test('on a full board, a new Character takes the spot that gets free', () {
    final state = match.state(mine: List.filled(5, 'PLAIN'), hand: ['NEW']);
    final next = match.act(
      state,
      const PlayCardAction(
        handInstanceId: 'h_new',
        trashCharacterInstanceId: 'plain3',
      ),
    );
    final wanted = ['plain', 'plain2', 'h_new', 'plain4', 'plain5'];
    expect(spots(next.p1), wanted);
    expect(spots(playTo(state, 'new', 2, trash: 'plain3').p1), wanted);
    expect(
      refusal(
        state,
        const PlayCardAction(
          handInstanceId: 'h_new',
          trashCharacterInstanceId: 'plain3',
          spot: 1,
        ),
      ),
      RuleErrorCode.invalidTarget,
    );
  });

  test('an effect plays a Character to the first free spot', () {
    var state = match.state(mine: ['PLAIN'], hand: ['CALL', 'NEW']);
    state = playTo(state, 'call', 3);
    state = match.use(state, 'h_call');
    expect(spots(state.p1), ['plain', 'h_new', null, 'h_call', null]);
  });

  test('both players see the same spots, also through JSON', () {
    final state = playTo(
      match.state(mine: ['PLAIN'], hand: ['NEW'], theirs: ['PLAIN']),
      'new',
      3,
    );
    for (final viewer in [ViewerRole.p1, ViewerRole.p2]) {
      final seen = ProjectedGameState.fromJson(
        jsonDecode(jsonEncode(projectGameState(state, viewer).toJson()))
            as Map<String, Object?>,
      );
      expect(spots(seen.p1), ['plain', null, null, 'h_new', null]);
      expect(spots(seen.p2), ['plain2', null, null, null, null]);
    }
  });

  test('a board of an older server has its Characters in a row', () {
    final state = playTo(match.state(hand: ['NEW']), 'new', 3);
    final json = projectGameState(state, .p1).p1.toJson();
    for (final said in [
      null,
      <int>[],
      [-1],
      [0, 1],
    ]) {
      final board = ProjectedPlayerBoard.fromJson({
        ...json,
        'characterSpots': said,
      });
      expect(board.characterSpots, [0]);
    }
  });

  test('the chosen spot is part of a recorded action', () {
    const action = PlayCardAction(handInstanceId: 'h_new', spot: 3);
    final read = GameAction.fromJson(action.toJson());
    expect((read as PlayCardAction).spot, 3);
    const without = PlayCardAction(handInstanceId: 'h_new');
    expect(without.toJson().containsKey('spot'), isFalse);
  });

  group('a player is asked for the spot when an effect plays a Character', () {
    GameState choosing(GameState state, [Set<PlayerSeat> who = const {.p1}]) =>
        state.copyWith(choosers: who, choosersPlace: true, placesAtOnce: true);

    ChooseOptionPrompt asked(GameState state) =>
        state.pendingPrompt! as ChooseOptionPrompt;

    GameState answer(GameState state, int spot) {
      final spots = asked(state).spots!;
      return match.act(
        state,
        ChooseOptionAction(spots.indexOf(spot), spot: spot),
      );
    }

    /// `h_call` on the second spot has just played `h_new`.
    GameState called([Set<PlayerSeat> who = const {.p1}]) {
      final state = playTo(
        choosing(match.state(mine: ['PLAIN'], hand: ['CALL', 'NEW']), who),
        'call',
        1,
      );
      final used = match.use(state, 'h_call');
      return used.pendingPrompt is SelectTargetsPrompt
          ? match.choose(used, ['h_new'])
          : used;
    }

    test('from the hand, with where it is now as the last answer', () {
      final state = called();
      expect(asked(state).player, PlayerSeat.p1);
      expect(asked(state).targetId, 'h_new');
      expect(asked(state).spots, [3, 4, 2]);
      expect(asked(state).labels, ['Place 4', 'Place 5', 'Place 3']);
      expect(
        match.engine.legalActions(state, .p1).map((a) => a.toJson()['spot']),
        [3, 4, 2],
      );
      final moved = answer(state, 4);
      expect(spots(moved.p1), ['plain', 'h_call', null, null, 'h_new']);
      expect(moved.pendingPrompt, isNull);
      expect(idsOf(moved.p1.characters), ['plain', 'h_call', 'h_new']);
      expect(spots(answer(state, 2).p1), [
        'plain',
        'h_call',
        'h_new',
        null,
        null,
      ]);
      // An app that does not know spots only sends the index.
      final old = match.act(state, const ChooseOptionAction(0));
      expect(spots(old.p1), ['plain', 'h_call', null, 'h_new', null]);
      expect(
        match.engine
            .applyAction(state, .p1, const ChooseOptionAction(0, spot: 2))
            .isOk,
        isFalse,
      );
    });

    test('but no bot is', () {
      final state = called(const {});
      expect(state.pendingPrompt, isNull);
      expect(state.unplaced, isEmpty);
      expect(called(const {.p2}).pendingPrompt, isNull);
    });

    test('from a life trigger, in the turn of the opponent', () {
      var state = choosing(
        match.state(mine: ['PLAIN'], theirLife: ['LIFE', 'PLAIN']),
        {.p2},
      );
      state = match.letThrough(match.attack(state, 'p1_leader', 'p2_leader'));
      state = match.act(
        state,
        const ResolveLifeTriggerAction(activateTrigger: true),
      );
      expect(asked(state).player, PlayerSeat.p2);
      expect(asked(state).spots, [1, 2, 3, 4, 0]);
      state = answer(state, 3);
      expect(spots(state.p2), [null, null, null, 'l_life', null]);
      expect(state.battle, isNull);
      expect(state.waitsFor, PlayerSeat.p1);
    });

    test('from the trash, by a Character that is K.O.', () {
      var state = choosing(match.state(mine: ['LAST', 'KO'], trash: ['PLAIN']));
      state = match.choose(match.use(state, 'ko'), ['last']);
      if (state.pendingPrompt is SelectTargetsPrompt) {
        state = match.choose(state, ['t_plain']);
      }
      expect(asked(state).targetId, 't_plain');
      state = answer(state, 3);
      expect(spots(state.p1), [null, 'ko', null, 't_plain', null]);
    });

    test('for each of several, which can change places', () {
      var state = choosing(match.state(mine: ['TWO'], hand: ['NEW', 'ALSO']));
      state = match.use(state, 'two');
      if (state.pendingPrompt is SelectTargetsPrompt) {
        state = match.choose(state, ['h_new', 'h_also']);
      }
      expect(spots(state.p1), ['two', 'h_new', 'h_also', null, null]);
      expect(asked(state).targetId, 'h_new');
      state = answer(state, 2);
      expect(spots(state.p1), ['two', 'h_also', 'h_new', null, null]);
      expect(asked(state).targetId, 'h_also');
      // The first one has its place now.
      expect(asked(state).spots, [3, 4, 1]);
      state = answer(state, 1);
      expect(state.pendingPrompt, isNull);
    });

    int power(GameState state) =>
        state.effectivePower(.p1, state.p1.leader, match.catalog);

    /// Takes the only target of each question, until one about a spot.
    GameState toSpot(GameState state) {
      var next = state;
      while (!asksForSpot(next.pendingPrompt)) {
        next = switch (next.pendingPrompt) {
          final SelectTargetsPrompt asked => match.choose(
            next,
            asked.candidateInstanceIds.take(asked.maxTargets).toList(),
          ),
          ChooseOptionPrompt() => match.act(next, const ChooseOptionAction(0)),
          final other => fail('$other'),
        };
      }
      return next;
    }

    GameState toEnd(GameState state) => switch (state.pendingPrompt) {
      final SelectTargetsPrompt asked => toEnd(
        match.choose(state, [asked.candidateInstanceIds.first]),
      ),
      _ => state,
    };

    test('before the effect goes on', () {
      for (final source in ['BOOST', 'TOP']) {
        final start = choosing(
          match.state(mine: [source], hand: ['NEW'], life: ['ALSO', 'PLAIN']),
        );
        final state = toSpot(match.use(start, source.toLowerCase()));
        final played = source == 'TOP' ? 'l_also' : 'h_new';
        expect(asked(state).targetId, played);
        expect(power(state), power(start));
        expect(state.p1.deck, hasLength(start.p1.deck.length));
        final done = toEnd(answer(state, 3));
        expect(done.pendingPrompt, isNull);
        expect(done.p1.characterOn(3)!.instanceId, played);
        expect(power(done), power(start) + 2000);
        expect(
          start.p1.deck.length - done.p1.deck.length,
          source == 'TOP' ? 0 : 1,
        );
      }
    });

    test('of each that an effect plays, before it goes on', () {
      final start = choosing(
        match.state(mine: ['BOTH'], hand: ['NEW', 'ALSO']),
      );
      var state = toSpot(match.use(start, 'both'));
      expect(asked(state).targetId, 'h_new');
      expect(state.unplaced, ['h_also']);
      state = answer(state, 4);
      expect(asked(state).targetId, 'h_also');
      expect(power(state), power(start));
      state = toEnd(answer(state, 3));
      expect(state.pendingPrompt, isNull);
      expect(spots(state.p1), ['both', null, null, 'h_also', 'h_new']);
      expect(power(state), power(start) + 2000);
    });

    test('after all of it in a match from before that order', () {
      final start = choosing(match.state(mine: ['BOOST'], hand: ['NEW']))
          .copyWith(placesAtOnce: false);
      final state = toSpot(match.use(start, 'boost'));
      expect(power(state), power(start) + 2000);
      expect(answer(state, 3).pendingPrompt, isNull);
    });

    test('and the Life that the rest gives back comes in time', () {
      final rules = jsonDecode(builtInRulesJson) as Map<String, Object?>;
      final other = SmallMatch(
        [
          card(
            'LAST_LIFE',
            effects: [
              {
                'kind': 'revealTopLife',
                'filter': {'owner': 'self', 'zone': 'life'},
                'effects': [
                  {
                    'kind': 'playCard',
                    'target': at('life', 'self', {'chosen': true}),
                    'minTargets': 1,
                  },
                ],
              },
              {'kind': 'recoverLife', 'count': 1},
            ],
          ),
        ],
        rules: {
          ...rules,
          'life': {...rules['life']! as Map<String, Object?>, 'lose': 'atZero'},
        },
      );
      for (final who in [
        <PlayerSeat>{},
        {PlayerSeat.p1},
      ]) {
        var state = other.use(
          choosing(other.state(mine: ['LAST_LIFE'], life: ['PLAIN']), who),
          'last_life',
        );
        if (state.pendingPrompt is SelectTargetsPrompt) {
          state = other.choose(state, ['l_plain']);
        }
        if (who.isNotEmpty) {
          expect(asksForSpot(state.pendingPrompt), isTrue);
          expect(state.p1.life, isEmpty);
          state = other.act(state, const ChooseOptionAction(0));
        }
        expect(state.isGameOver, isFalse);
        expect(state.p1.life, hasLength(1));
      }
    });

    test('unless only one is free', () {
      final state = match.use(
        choosing(
          match.state(mine: ['PLAIN', 'PLAIN', 'PLAIN', 'CALL'], hand: ['NEW']),
        ),
        'call',
      );
      final done = state.pendingPrompt is SelectTargetsPrompt
          ? match.choose(state, ['h_new'])
          : state;
      expect(done.pendingPrompt, isNull);
      expect(done.p1.characters, hasLength(5));
    });

    test('who sees it, also through JSON', () {
      ProjectedPrompt? seen(ViewerRole viewer) => ProjectedGameState.fromJson(
        jsonDecode(jsonEncode(projectGameState(called(), viewer).toJson()))
            as Map<String, Object?>,
      ).pendingPrompt;
      final own = (seen(.p1)! as VisiblePrompt).prompt as ChooseOptionPrompt;
      expect(own.spots, [3, 4, 2]);
      expect(seen(.p2), isA<WaitingOnOpponentPrompt>());
    });

    test('and until then no table shows the Character', () {
      ProjectedPlayerBoard board(GameState state, ViewerRole viewer) =>
          ProjectedGameState.fromJson(
            jsonDecode(jsonEncode(projectGameState(state, viewer).toJson()))
                as Map<String, Object?>,
          ).p1;
      final asked = called();
      for (final viewer in ViewerRole.values) {
        final before = board(asked, viewer);
        expect(idsOf(before.characters), ['plain', 'h_call', 'h_new']);
        expect(idsOf(before.laidCharacters), ['plain', 'h_call']);
        expect(before.laidOn(2), isNull);
        final after = board(answer(asked, 4), viewer);
        expect(after.unplaced, isEmpty);
        expect(after.laidOn(4)!.instanceId, 'h_new');
      }

      // One of two waits longer, and stays away as long.
      var two = match.use(
        choosing(match.state(mine: ['TWO'], hand: ['NEW', 'ALSO'])),
        'two',
      );
      if (two.pendingPrompt is SelectTargetsPrompt) {
        two = match.choose(two, ['h_new', 'h_also']);
      }
      expect(board(two, .p2).unplaced, ['h_new', 'h_also']);
      two = answer(two, 2);
      expect(board(two, .p2).unplaced, ['h_also']);
      expect(board(two, .p2).laidOn(2)!.instanceId, 'h_new');
      expect(board(answer(two, 4), .p2).unplaced, isEmpty);
    });

    test('but another question about it does', () {
      final asked = called();
      GameState choosingOneOf(List<String> candidates) => asked.copyWith(
        unplaced: ['h_new'],
        pendingPrompt: SelectTargetsPrompt(
          player: .p1,
          sourceInstanceId: 'h_call',
          abilityId: 'a',
          candidateInstanceIds: candidates,
          minTargets: 1,
          maxTargets: 1,
          pendingEffect: const DrawCardsEffect(1),
        ),
      );
      List<String> unplaced(GameState state) =>
          projectGameState(state, .p1).p1.unplaced;
      expect(unplaced(choosingOneOf(['plain'])), ['h_new']);
      expect(unplaced(choosingOneOf(['plain', 'h_new'])), isEmpty);
      // Its buttons are on the card.
      List<String> withOption(String source) => unplaced(
        asked.copyWith(
          unplaced: ['h_new'],
          pendingPrompt: ChooseOptionPrompt(
            player: .p1,
            controller: .p1,
            sourceInstanceId: source,
            abilityId: 'a',
            labels: const ['One', 'Two'],
          ),
        ),
      );
      expect(withOption('h_call'), ['h_new']);
      expect(withOption('h_new'), isEmpty);
    });

    test('and so does the end of the match', () {
      final over = match.act(called(), const ConcedeAction());
      expect(over.isGameOver, isTrue);
      expect(projectGameState(over, .p2).p1.unplaced, isEmpty);
      expect(
        projectGameState(over.copyWith(unplaced: ['h_new']), .p2).p1.unplaced,
        isEmpty,
      );
    });

    test('but not in a match from before that question', () {
      final state = playTo(
        match
            .state(mine: ['PLAIN'], hand: ['CALL', 'NEW'])
            .copyWith(choosers: const {.p1}),
        'call',
        1,
      );
      final done = match.choose(match.use(state, 'h_call'), ['h_new']);
      expect(done.pendingPrompt, isNull);
      expect(spots(done.p1), ['plain', 'h_call', 'h_new', null, null]);

      const old = MatchTerms(choosers: {.p1});
      final asks = old.withChoosers(const {.p1}, place: true);
      for (final terms in [old, asks]) {
        final json = jsonDecode(jsonEncode(terms.toJson()));
        expect(MatchTerms.fromJson(json as Map<String, Object?>), terms);
        expect(terms.isFair, isTrue);
      }
      expect(old.toJson().keys, ['choosers', 'oneEnd', 'makesRoom']);
      expect(asks.placesAtOnce, isTrue);
      expect(
        MatchTerms.fromJson({
          'choosers': ['p1'],
          'choosersPlace': true,
        }).placesAtOnce,
        isFalse,
      );
      expect(asks, isNot(old));
    });

    test('and each answer replays as it was given', () {
      final state = called();
      for (final action in const [
        ChooseOptionAction(1),
        ChooseOptionAction(1, spot: 4),
        ConcedeAction(),
      ]) {
        final live = match.act(state, action);
        final again = match.engine
            .replayAction(state, .p1, action)
            .valueOrNull!;
        expect(matchChecksum(again), matchChecksum(live));
        expect(again.p1.characterSpots, live.p1.characterSpots);
      }
    });

    test('a bot in the place of a player keeps the spot', () {
      for (final difficulty in BotDifficulty.values) {
        final action = SoloBot(
          match.catalog,
          difficulty: difficulty,
        ).chooseAction(called(), .p1);
        expect((action as ChooseOptionAction).spot, 2, reason: '$difficulty');
      }
    });

    test('nobody gets advice about it', () {
      expect(MatchCoach(match.catalog).advise(called(), .p1), isNull);
    });
  });
}
