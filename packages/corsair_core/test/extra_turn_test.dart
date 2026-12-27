import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

const _own = {'owner': 'self', 'zone': 'character'};

Map<String, Object?> _card(
  String id, {
  List<Map<String, Object?>> abilities = const [],
  Map<String, Object?> more = const {},
}) => {
  'id': id,
  'name': id,
  'type': 'character',
  'colors': ['red'],
  'cost': 3,
  'power': 5000,
  'abilities': abilities,
  ...more,
};

Map<String, Object?> _drawsFor(Map<String, Object?>? watch) => {
  'id': 'a',
  'trigger': 'whenAttacking',
  'watch': ?watch,
  'effects': [
    {'kind': 'draw', 'count': 1},
  ],
};

final _catalog = CardCatalog.fromManifest(
  CardPackManifest.fromJson({
    'packId': 'test',
    'name': 'Test',
    'version': '1',
    'cards': [
      _card('LEAD', more: {'type': 'leader', 'life': 4, 'cost': null}),
      _card(
        'CAPTAIN',
        more: {'type': 'leader', 'life': 4, 'cost': null},
        abilities: [_drawsFor(_own)],
      ),
      _card('PLAIN'),
      _card(
        'RELIC',
        abilities: [
          {
            'id': 'a',
            'trigger': 'onAttacked',
            'watch': {'owner': 'self', 'zone': 'leader'},
            'oncePerTurn': true,
            'effects': [
              {'kind': 'extraTurn'},
              {'kind': 'draw', 'count': 1},
            ],
          },
        ],
      ),
      _card(
        'BANNER',
        abilities: [
          {
            'id': 'a',
            'trigger': 'activateMain',
            'effects': [
              for (final duration in [
                'thisTurn',
                'untilStartOfNextTurn',
                'untilEndOfOpponentTurn',
              ])
                {
                  'kind': 'modifyPower',
                  'target': {..._own, 'onlySelf': true},
                  'delta': switch (duration) {
                    'thisTurn' => 1000,
                    'untilStartOfNextTurn' => 2000,
                    _ => 4000,
                  },
                  'duration': duration,
                  'minTargets': 1,
                },
            ],
          },
        ],
      ),
      _card(
        'MUFFLER',
        abilities: [
          {
            'id': 'a',
            'trigger': 'continuous',
            'effects': [
              {
                'kind': 'grantKeyword',
                'keyword': 'silenced',
                'target': {..._own, 'excludeSelf': true},
              },
            ],
          },
        ],
      ),
      _card(
        'HOURGLASS',
        abilities: [
          {
            'id': 'a',
            'trigger': 'activateMain',
            'oncePerTurn': true,
            'effects': [
              {'kind': 'extraTurn'},
            ],
          },
        ],
      ),
      _card('ODD'),
      _card(
        'TIDE',
        abilities: [
          {
            'id': 'a',
            'trigger': 'activateMain',
            'effects': [
              {
                'kind': 'moveCards',
                'target': {
                  'owner': 'any',
                  'zone': 'character',
                  'excludeSelf': true,
                },
                'to': 'deckBottom',
                'allTargets': true,
              },
              {
                'kind': 'draw',
                'count': 1,
                'per': {'of': 'moved'},
              },
            ],
          },
          {
            'id': 'b',
            'trigger': 'activateMain',
            'effects': [
              {
                'kind': 'moveCards',
                'target': {'owner': 'self', 'zone': 'hand'},
                'to': 'deckBottom',
                'maxTargets': 2,
                'minTargets': 2,
              },
            ],
          },
        ],
      ),
      _card(
        'COMET',
        more: {'cost': 4},
        abilities: [
          {
            'id': 'a',
            'trigger': 'onPlay',
            'optional': true,
            'costs': [
              {'kind': 'returnEnergy', 'amount': 4, 'choice': true},
            ],
            'effects': [
              {
                'kind': 'moveCards',
                'target': {..._own, 'excludeSelf': true},
                'to': 'deckBottom',
                'allTargets': true,
              },
              {'kind': 'extraTurn'},
            ],
          },
        ],
      ),
      for (final (id, filter) in [
        ('OTHERS', {..._own, 'excludeSelf': true}),
        ('SELF', null),
      ])
        _card(id, abilities: [_drawsFor(filter)]),
    ],
  }),
);
CardCatalog _packWith(List<Map<String, Object?>> effects) =>
    CardCatalog.fromManifest(
      CardPackManifest.fromJson({
        'packId': 'one',
        'name': 'One',
        'version': '1',
        'cards': [
          _card(
            'ONLY',
            abilities: [
              {'id': 'a', 'trigger': 'activateMain', 'effects': effects},
            ],
          ),
        ],
      }),
    );
final _engine = GameEngine(_catalog);

GameState _state(
  List<String> cards, {
  List<String> theirs = const [],
  String leader = 'LEAD',
}) {
  PlayerBoardState board(PlayerSeat seat) => PlayerBoardState(
    seat: seat,
    leader: CardInstance(instanceId: '${seat.name}_leader', cardId: leader),
    characters: [
      for (final (i, id) in (seat == .p1 ? cards : theirs).indexed)
        CardInstance(instanceId: '${seat.name}_$i', cardId: id, turnPlayed: 1),
    ],
    hand: const [],
    activeEnergy: 4,
    restedEnergy: 0,
    energyDeck: 6,
    deck: [
      for (var i = 0; i < 10; i++)
        CardInstance(instanceId: '${seat.name}_d$i', cardId: 'PLAIN'),
    ],
    life: [
      for (var i = 0; i < 4; i++)
        CardInstance(instanceId: '${seat.name}_l$i', cardId: 'PLAIN'),
    ],
    trash: const [],
  );
  return GameState(
    matchId: 'm',
    turnNumber: 5,
    firstPlayer: .p1,
    activePlayer: .p1,
    phase: .main,
    p1: board(.p1),
    p2: board(.p2),
    rngState: 1,
    sequence: 1,
  );
}

GameState _do(GameState state, PlayerSeat seat, GameAction action) {
  final result = _engine.applyAction(state, seat, action);
  expect(result.errorOrNull, isNull, reason: '$action');
  return result.valueOrNull!;
}

GameState _end(GameState state) =>
    _do(state, state.activePlayer, const EndMainPhaseAction());

GameState _attack(GameState state, String attacker) => _do(
  state,
  .p1,
  DeclareAttackAction(
    attackerInstanceId: attacker,
    targetInstanceId: 'p2_leader',
  ),
);

void main() {
  test("once per turn means again in the opponent's turn", () {
    var state = _do(
      _state(['HOURGLASS']),
      .p1,
      const ActivateAbilityAction(sourceInstanceId: 'p1_0', abilityId: 'a'),
    );
    Set<String> used() => state.p1.characters.single.usedOncePerTurnAbilityIds;
    expect(used(), {'a'});
    state = _end(state.copyWith(clearNextTurnOf: true));
    expect(state.activePlayer, PlayerSeat.p2);
    expect(used(), isEmpty);
  });

  group('an extra turn', () {
    test('starts after this one like any other, and only once', () {
      final used = _do(
        _state(['HOURGLASS', 'PLAIN']),
        .p1,
        const ActivateAbilityAction(sourceInstanceId: 'p1_0', abilityId: 'a'),
      );
      expect(used.activePlayer, PlayerSeat.p1);
      expect(used.nextTurnOf, PlayerSeat.p1);
      expect(used.log.last.message, contains('takes another turn'));
      for (final seat in PlayerSeat.values) {
        final view = projectGameState(used, seat == .p1 ? .p1 : .p2);
        expect(
          ProjectedGameState.fromJson(view.toJson()).nextTurnOf,
          PlayerSeat.p1,
        );
      }
      final tired = _attack(used, 'p1_1');
      final extra = _end(_do(tired, .p2, const PassCounterStepAction()));

      expect(extra.activePlayer, PlayerSeat.p1);
      expect(extra.turnNumber, 6);
      expect(extra.p1.hand, hasLength(1), reason: 'the draw of a turn');
      expect(extra.p1.activeEnergy, 6);
      expect(extra.p1.characters.last.rested, isFalse);
      expect(extra.p2.hand, hasLength(1), reason: 'only the lost Life card');

      expect(projectGameState(extra, .p1).nextTurnOf, isNull);

      final after = _end(extra);
      expect(after.activePlayer, PlayerSeat.p2);
      expect(after.turnNumber, 7);
      expect(_end(after).activePlayer, PlayerSeat.p1);
    });

    test('is not lost to one that the opponent gets', () {
      final used = _do(
        _state(['HOURGLASS', 'PLAIN'], theirs: ['RELIC']),
        .p1,
        const ActivateAbilityAction(sourceInstanceId: 'p1_0', abilityId: 'a'),
      );
      var next = _attack(used, 'p1_1');
      expect(next.p2.hand, hasLength(1), reason: 'the RELIC did something');
      next = _end(_do(next, .p2, const PassCounterStepAction()));
      expect(next.activePlayer, PlayerSeat.p1);

      // It is another turn, so what works once per turn works again.
      expect(_attack(next, 'p1_1').p2.hand, hasLength(3));
      expect(_end(next).activePlayer, PlayerSeat.p2);
    });

    test('changes nothing in a turn of the opponent', () {
      var next = _attack(_state(['PLAIN'], theirs: ['RELIC']), 'p1_0');
      expect(next.nextTurnOf, isNull);
      next = _end(_do(next, .p2, const PassCounterStepAction()));
      expect(next.activePlayer, PlayerSeat.p2);
      expect(_end(next).activePlayer, PlayerSeat.p1);
    });

    test('ends what lasts until the next turn of its player', () {
      GameState use(GameState state, String id) => _do(
        state,
        .p1,
        ActivateAbilityAction(sourceInstanceId: id, abilityId: 'a'),
      );
      int powerIn(GameState state) =>
          state.effectivePower(.p1, state.p1.characters.last, _catalog);
      var next = use(use(_state(['HOURGLASS', 'BANNER']), 'p1_0'), 'p1_1');
      expect(powerIn(next), 12000);
      next = _end(next);
      expect(powerIn(next), 9000);
      next = _end(next);
      expect(powerIn(next), 9000, reason: 'the turn of the opponent');
      expect(powerIn(_end(next)), 5000);
    });

    test('the effect survives JSON', () {
      const effect = ExtraTurnEffect();
      expect(EffectStep.fromJson(effect.toJson()), isA<ExtraTurnEffect>());
    });
  });

  group('the bot takes an extra turn at a high price', () {
    GameState asked(List<String> cards, {int life = 4, int theirLife = 4}) {
      final state = _state(cards);
      final board = state.p1.copyWith(
        hand: [CardInstance(instanceId: 'comet', cardId: 'COMET')],
        life: state.p1.life.take(life).toList(),
      );
      return _do(
        state
            .withBoard(.p1, board)
            .withBoard(
              .p2,
              state.p2.copyWith(life: state.p2.life.take(theirLife).toList()),
            ),
        .p1,
        const PlayCardAction(handInstanceId: 'comet'),
      );
    }

    for (final difficulty in [BotDifficulty.standard, BotDifficulty.tactical]) {
      bool uses(GameState state) => (SoloBot(
        _catalog,
        difficulty: difficulty,
      ).chooseAction(state, .p1) as ConfirmAbilityAction).use;

      test('only when it is worth it (${difficulty.name})', () {
        expect(uses(asked(['PLAIN', 'PLAIN'])), isFalse);
        expect(uses(asked([])), isTrue, reason: 'nothing to lose');
        expect(uses(asked(['PLAIN', 'PLAIN'], theirLife: 1)), isTrue);
        expect(uses(asked(['PLAIN', 'PLAIN'], life: 0)), isTrue);
      });
    }
  });

  group('cards that go to the bottom of a deck all at once', () {
    GameState use(GameState state, [String ability = 'a']) => _do(
      state,
      .p1,
      ActivateAbilityAction(sourceInstanceId: 'p1_0', abilityId: ability),
    );
    List<String> bottomOf(PlayerBoardState board, int count) => [
      for (final card in board.deck.skip(board.deck.length - count))
        card.instanceId,
    ];

    test('are ordered by their owners before the effect goes on', () {
      var next = use(
        _state(['TIDE', 'PLAIN', 'ODD', 'SELF'], theirs: ['PLAIN', 'ODD']),
      );
      expect(next.p1.characters, hasLength(1));
      expect(next.p2.characters, isEmpty);
      expect(next.p1.hand, isEmpty);
      final prompt = next.pendingPrompt! as ArrangeCardsPrompt;
      expect(prompt.player, PlayerSeat.p1);
      expect(prompt.atBottom, isTrue);
      expect(
        [for (final c in prompt.cards) c.instanceId],
        ['p1_1', 'p1_2', 'p1_3'],
      );

      // The opponent waits, and the prompt survives the way to a client.
      expect(
        projectGameState(next, .p2).pendingPrompt,
        isA<WaitingOnOpponentPrompt>(),
      );
      final sent = ProjectedGameState.fromJson(
        projectGameState(next, .p1).toJson(),
      ).pendingPrompt;
      expect(
        ((sent! as VisiblePrompt).prompt as ArrangeCardsPrompt).atBottom,
        isTrue,
      );
      expect(
        _engine
            .applyAction(
              next,
              .p1,
              const ArrangeCardsAction(top: ['p1_1'], bottom: ['p1_2', 'p1_3']),
            )
            .errorOrNull,
        isNotNull,
      );

      next = _do(
        next,
        .p1,
        const ArrangeCardsAction(top: ['p1_3', 'p1_1', 'p1_2']),
      );
      expect(bottomOf(next.p1, 3), ['p1_3', 'p1_1', 'p1_2']);
      expect(next.p1.deck.first.instanceId, 'p1_d0');
      expect(next.pendingPrompt!.player, PlayerSeat.p2);

      next = _do(next, .p2, const ArrangeCardsAction(top: ['p2_1', 'p2_0']));
      expect(bottomOf(next.p2, 2), ['p2_1', 'p2_0']);
      expect(next.pendingPrompt, isNull);
      // It is still the ability of the first player, about all moved cards.
      expect(next.p1.hand, hasLength(5));
      expect(next.p2.hand, isEmpty);
    });

    test('are only put in order by the engine, not by a card', () {
      const step = ArrangeCardsEffect(count: 2, atBottom: true);
      final decoded = EffectStep.fromJson(step.toJson());
      expect((decoded as ArrangeCardsEffect).atBottom, isTrue);
      expect(
        () => _packWith([step.toJson()]),
        throwsA(predicate((e) => '$e'.contains('atBottom'))),
      );
    });

    test('need no order if there is one, or if they are the same', () {
      for (final others in [
        ['ODD'],
        ['PLAIN', 'PLAIN'],
      ]) {
        final next = use(_state(['TIDE', ...others]));
        expect(next.pendingPrompt, isNull);
        expect(next.p1.hand, hasLength(others.length));
      }
    });

    test('are ordered, too, if there are just enough of them', () {
      final state = _state(['TIDE']);
      GameState withHand(List<String> cards) => state.withBoard(
        .p1,
        state.p1.copyWith(
          hand: [
            for (final (i, id) in cards.indexed)
              CardInstance(instanceId: 'h$i', cardId: id),
          ],
        ),
      );
      final next = use(withHand(['PLAIN', 'ODD']), 'b');
      expect(next.pendingPrompt, isA<ArrangeCardsPrompt>());

      // Otherwise the order is that in which they were chosen.
      final chosen = _do(
        use(withHand(['PLAIN', 'ODD', 'SELF']), 'b'),
        .p1,
        SelectTargetsAction(targetInstanceIds: ['h2', 'h0']),
      );
      expect(chosen.pendingPrompt, isNull);
      expect(bottomOf(chosen.p1, 2), ['h2', 'h0']);
    });
  });

  group('an ability for attacks', () {
    test('is about its own card unless it says which others', () {
      final state = _state(['SELF', 'PLAIN'], theirs: ['OTHERS']);
      expect(_attack(state, 'p1_0').p1.hand, hasLength(1));
      expect(_attack(state, 'p1_1').p1.hand, isEmpty);
      expect(_attack(state, 'p1_1').p2.hand, isEmpty);
    });

    test('can watch the other attackers of its player', () {
      final state = _state(['OTHERS', 'PLAIN']);
      expect(_attack(state, 'p1_1').p1.hand, hasLength(1));
      expect(_attack(state, 'p1_0').p1.hand, isEmpty);
      expect(_attack(state, 'p1_leader').p1.hand, isEmpty);
    });

    test('can be on a Leader, and does nothing while silenced', () {
      final led = _state(['PLAIN'], leader: 'CAPTAIN');
      expect(_attack(led, 'p1_0').p1.hand, hasLength(1));
      expect(_attack(led, 'p1_leader').p1.hand, isEmpty);

      final quiet = _state(['OTHERS', 'PLAIN', 'MUFFLER']);
      expect(_attack(quiet, 'p1_1').p1.hand, isEmpty);
    });
  });

  test(
    'continuous abilities are worked out anew for each state and catalog',
    () {
      bool isSilenced(GameState state, CardCatalog catalog) =>
          state.hasKeyword(state.p1.characters.first, .silenced, catalog);
      final state = _state(['PLAIN', 'MUFFLER']);
      expect(isSilenced(state, _catalog), isTrue);
      final alone = state.withBoard(
        .p1,
        state.p1.copyWith(characters: [state.p1.characters.first]),
      );
      expect(isSilenced(alone, _catalog), isFalse);

      final plain = CardCatalog.fromManifest(
        CardPackManifest.fromJson({
          'packId': 'plain',
          'name': 'Plain',
          'version': '1',
          'cards': [
            _card('LEAD', more: {'type': 'leader', 'life': 4, 'cost': null}),
            _card('PLAIN'),
            _card('MUFFLER'),
          ],
        }),
      );
      expect(isSilenced(state, plain), isFalse);
      expect(isSilenced(state, _catalog), isTrue);
    },
  );
}
