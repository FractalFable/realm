import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

const _draw = [
  {'kind': 'draw', 'count': 1},
];

Map<String, Object?> _at(
  String zone, [
  String owner = 'self',
  Map<String, Object?> more = const {},
]) => {'owner': owner, 'zone': zone, ...more};

/// A Character called [id] that does [effects] when its player likes, unless
/// told otherwise by [ability].
Map<String, Object?> _card(
  String id, {
  List<Map<String, Object?>>? effects,
  Map<String, Object?> ability = const {},
  Map<String, Object?> more = const {},
}) => {
  'id': id,
  'name': id,
  'type': 'character',
  'colors': ['red'],
  'cost': 3,
  'power': 5000,
  if (effects != null)
    'abilities': [
      {
        'id': 'a',
        'trigger': 'activateMain',
        if (!ability.containsKey('trigger')) 'oncePerTurn': true,
        'effects': effects,
        ...ability,
      },
    ],
  ...more,
};

Map<String, Object?> _leader(String id, [List<Object?> effects = const []]) =>
    _card(
      id,
      effects: effects.isEmpty ? _draw : effects.cast(),
      ability: {if (effects.isNotEmpty) 'trigger': 'continuous'},
      more: {'type': 'leader', 'life': 4, 'cost': null},
    );

final _pack = CardPackManifest.parse(
  jsonEncode({
    'packId': 'test',
    'name': 'Test',
    'version': '1',
    'cards': [
      _leader('LEAD'),
      _leader('RADIANT', [
        {'kind': 'faceUpLife', 'to': 'deckBottom'},
      ]),
      _leader('CRESTED', [
        {'kind': 'faceUpLife', 'to': 'deckTop'},
      ]),
      _card(
        'REMORSEFUL',
        effects: _draw,
        ability: {
          'conditions': [
            {'kind': 'handTrashedThisTurn'},
          ],
        },
        more: {'type': 'leader', 'life': 4, 'cost': null},
      ),
      _card(
        'BARGAIN',
        effects: [
          {
            'kind': 'modifyCost',
            'target': _at('hand', 'self', {'onlySelf': true}),
            'delta': -1,
          },
        ],
        ability: {
          'trigger': 'continuous',
          'conditions': [
            {'kind': 'handTrashedThisTurn'},
          ],
        },
      ),
      _card(
        'GATHERER',
        effects: [
          {
            'kind': 'attachEnergy',
            'target': _at('character', 'self', {
              'names': ['CHARGED', 'LOADED'],
            }),
            'from': 'attachedEnergy',
            'count': 2,
            'minTargets': 1,
          },
        ],
      ),
      _card(
        'SETTLER',
        effects: [
          {
            'kind': 'searchDeck',
            'filter': _at('deckTop', 'self', {
              'cardTypes': ['stage'],
            }),
            'to': 'play',
          },
        ],
        ability: {'trigger': 'onGameStart'},
        more: {'type': 'leader', 'life': 4, 'cost': null},
      ),
      _card(
        'HARBOR',
        effects: [
          ..._draw,
          {'kind': 'recoverLife', 'count': 1},
        ],
        ability: {'trigger': 'onPlay'},
        more: {'type': 'stage', 'power': null},
      ),
      _card('PLAIN'),
      _card(
        'FILLER',
        effects: [
          {'kind': 'anyNumberInDeck'},
        ],
        ability: {'trigger': 'continuous'},
      ),
      _card('ORACLE', effects: _draw),
      _card(
        'SEEKER',
        effects: [
          {
            'kind': 'searchDeck',
            'filter': _at('deckTop', 'self', {
              'names': ['ORACLE'],
            }),
            'maxPicks': 2,
          },
        ],
      ),
      _card(
        'READER',
        effects: [
          {'kind': 'addEnergy', 'count': 1},
        ],
        ability: {'trigger': 'onDraw', 'by': 'ownEffect'},
      ),
      _card(
        'CHARGED',
        effects: _draw,
        ability: {'trigger': 'onEnergyAttached'},
      ),
      _card(
        'LOADED',
        effects: _draw,
        ability: {'trigger': 'onEnergyAttached', 'energyRequired': 2},
      ),
      _card(
        'SIPHON',
        effects: [
          {
            'kind': 'attachEnergy',
            'target': _at('character'),
            'from': 'attachedEnergy',
            'count': 2,
          },
        ],
      ),
      _card(
        'CHARGER',
        effects: [
          {
            'kind': 'attachRestedEnergy',
            'target': _at('character'),
            'count': 1,
          },
        ],
      ),
      _card(
        'WASTREL',
        effects: _draw,
        ability: {
          'costs': [
            {'kind': 'trashFromHand', 'count': 1},
          ],
        },
      ),
      _card(
        'MOURNER',
        effects: _draw,
        ability: {
          'conditions': [
            {'kind': 'handTrashedThisTurn'},
          ],
        },
      ),
      _card(
        'DIGGER',
        effects: _draw,
        ability: {
          'costs': [
            {'kind': 'takeLife', 'count': 2},
          ],
        },
      ),
      _card(
        'HEIR',
        effects: [
          {'kind': 'addEnergy', 'count': 1},
        ],
        ability: {'trigger': 'onLifeLost', 'to': 'hand', 'watch': _at('life')},
      ),
      _card(
        'ENVOY',
        effects: _draw,
        ability: {
          'costs': [
            {
              'kind': 'restCards',
              'count': 1,
              'target': _at('field', 'self', {
                'cardTypes': ['leader', 'stage'],
                'mustBeActive': true,
              }),
            },
            {
              'kind': 'moveCards',
              'count': 1,
              'target': _at('character', 'self', {'excludeSelf': true}),
              'to': 'hand',
            },
          ],
        },
      ),
      _card('SURPRISE', effects: _draw, ability: {'trigger': 'lifeTrigger'}),
    ],
  }),
);
final _catalog = CardCatalog.fromManifest(_pack);
final _engine = GameEngine(_catalog);

CardInstance _own(String id) =>
    CardInstance(instanceId: id.toLowerCase(), cardId: id, turnPlayed: 1);

/// [mine] are in play for the first player, whose turn it is. Those in [hand]
/// are in that player's hand, and both have [cards] more.
GameState _state(
  List<String> mine, {
  List<String> theirs = const [],
  List<String> hand = const [],
  int cards = 0,
  String leader = 'LEAD',
}) {
  PlayerBoardState board(PlayerSeat seat) => PlayerBoardState(
    seat: seat,
    leader: CardInstance(
      instanceId: '${seat.name}_leader',
      cardId: seat == .p1 ? leader : 'LEAD',
    ),
    characters: [for (final id in seat == .p1 ? mine : theirs) _own(id)],
    hand: [
      if (seat == .p1)
        for (final id in hand)
          CardInstance(instanceId: 'h_${id.toLowerCase()}', cardId: id),
      for (var i = 0; i < cards; i++)
        CardInstance(instanceId: '${seat.name}_h$i', cardId: 'PLAIN'),
    ],
    activeEnergy: 3,
    restedEnergy: 2,
    energyDeck: 5,
    deck: [
      for (var i = 0; i < 20; i++)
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

GameState _do(GameState state, GameAction action) {
  final seat =
      state.pendingPrompt?.player ??
      state.battle?.defenderSeat ??
      state.activePlayer;
  final result = _engine.applyAction(state, seat, action);
  expect(result.errorOrNull, isNull, reason: '$action');
  return result.valueOrNull!;
}

GameState _use(GameState state, String id) =>
    _do(state, ActivateAbilityAction(sourceInstanceId: id, abilityId: 'a'));

bool _canUse(GameState state, String id) => _engine
    .legalActions(state, state.activePlayer)
    .any((a) => a is ActivateAbilityAction && a.sourceInstanceId == id);

GameState _choose(GameState state, List<String> ids) =>
    _do(state, SelectTargetsAction(targetInstanceIds: ids));

GameState _lit(GameState state, PlayerSeat seat, {String? top}) {
  final board = state.boardOf(seat);
  return state.withBoard(
    seat,
    board.copyWith(
      life: [
        CardInstance(
          instanceId: '${seat.name}_l0',
          cardId: top ?? 'PLAIN',
          faceUp: true,
        ),
        ...board.life.skip(1),
      ],
    ),
  );
}

void main() {
  group('before the first cards are drawn', () {
    GameState started(Set<PlayerSeat> settlers, {int seed = 3}) {
      DeckList deck(PlayerSeat seat) => DeckList(
        name: 'D',
        leaderId: settlers.contains(seat) ? 'SETTLER' : 'LEAD',
        mainDeck: const [
          DeckEntry(cardId: 'HARBOR', count: 4),
          DeckEntry(cardId: 'FILLER', count: 46),
        ],
      );
      final state = _engine
          .createMatch(
            matchId: 'm',
            p1Deck: deck(.p1),
            p2Deck: deck(.p2),
            seed: seed,
          )
          .valueOrNull!;
      final decider = (state.pendingPrompt! as ChooseTurnOrderPrompt).player;
      return _do(state, ChooseTurnOrderAction(goFirst: decider == .p1));
    }

    test('a Leader can bring a card into play', () {
      final asked = started({.p1});
      final prompt = asked.pendingPrompt! as SelectFromRevealedPrompt;
      expect(prompt.player, PlayerSeat.p1);
      expect(prompt.revealedCards, hasLength(50));
      expect(prompt.eligibleInstanceIds, hasLength(4));
      expect(asked.p1.hand, isEmpty);
      final seen = projectGameState(asked, .p2).toJson();
      expect(
        jsonEncode(seen['pendingPrompt']),
        isNot(contains(prompt.eligibleInstanceIds.first)),
      );
      final next = _do(
        asked,
        SelectRevealedCardAction(
          chosenInstanceId: prompt.eligibleInstanceIds.first,
        ),
      );
      expect(next.p1.stage?.cardId, 'HARBOR');
      expect(next.pendingPrompt, isA<MulliganPrompt>());
      // Its own ability has drawn one before that.
      expect(next.p1.hand, hasLength(6));
      expect(next.p2.hand, hasLength(5));
      expect(next.p1.deck, hasLength(42));
      expect(next.p1.life, hasLength(1));
      expect(
        [for (final card in next.p1.deck) card.instanceId],
        isNot([
          for (final card in prompt.revealedCards)
            if (next.p1.deck.contains(card)) card.instanceId,
        ]),
      );
      var turn = next;
      for (final player in [PlayerSeat.p1, PlayerSeat.p2]) {
        expect((turn.pendingPrompt! as MulliganPrompt).player, player);
        turn = _do(turn, const MulliganAction(keepHand: true));
      }
      expect(turn.turnNumber, 1);
      expect(turn.p1.life, hasLength(5));
      expect(turn.p2.life, hasLength(4));
    });

    test('or not, and both can, the first player first', () {
      var next = started({.p1, .p2});
      expect(next.pendingPrompt!.player, PlayerSeat.p1);
      next = _do(next, const SelectRevealedCardAction());
      expect(next.pendingPrompt, isA<SelectFromRevealedPrompt>());
      expect(next.pendingPrompt!.player, PlayerSeat.p2);
      next = _do(next, const SelectRevealedCardAction());
      expect(next.pendingPrompt, isA<MulliganPrompt>());
      expect(next.p1.stage, isNull);
      expect(next.p1.hand, hasLength(5));
      expect(next.p2.hand, hasLength(5));
    });

    test('nothing happens without such a Leader', () {
      final next = started(const {});
      expect(next.pendingPrompt, isA<MulliganPrompt>());
      expect(next.p1.hand, hasLength(5));
    });

    test('the solo opponent goes through it', () {
      for (final difficulty in BotDifficulty.values) {
        final bot = SoloBot(_catalog, difficulty: difficulty);
        var state = started({.p1, .p2}, seed: 11);
        for (var i = 0; i < 12; i++) {
          final seat = PlayerSeat.values.firstWhere(
            (seat) => _engine.legalActions(state, seat).isNotEmpty,
          );
          state = _do(state, bot.chooseAction(state, seat));
        }
        expect(state.p1.stage?.cardId, 'HARBOR');
        expect(state.turnNumber, greaterThan(0));
      }
    });
  });

  test('the whole deck is searched and then shuffled', () {
    var state = _state(['SEEKER']);
    state = state.withBoard(
      .p1,
      state.p1.copyWith(
        deck: [
          ...state.p1.deck,
          for (final id in ['o1', 'o2', 'o3'])
            CardInstance(instanceId: id, cardId: 'ORACLE'),
        ],
      ),
    );
    var next = _use(state, 'seeker');
    final prompt = next.pendingPrompt! as SelectFromRevealedPrompt;
    expect(prompt.eligibleInstanceIds, ['o1', 'o2', 'o3']);
    next = _do(next, const SelectRevealedCardAction(chosenInstanceId: 'o3'));
    expect(next.pendingPrompt, isNotNull);
    next = _do(next, const SelectRevealedCardAction(chosenInstanceId: 'o1'));
    expect(next.pendingPrompt, isNull);
    expect([for (final c in next.p1.hand) c.instanceId], ['o3', 'o1']);
    final left = [for (final c in next.p1.deck) c.instanceId];
    final before = [
      for (final c in state.p1.deck)
        if (c.instanceId != 'o1' && c.instanceId != 'o3') c.instanceId,
    ];
    expect(left, unorderedEquals(before));
    expect(left, isNot(before));
    expect(next.rngState, isNot(state.rngState));
  });

  test('a card can react when its player draws by an effect', () {
    final state = _state(['READER', 'ORACLE']);
    final next = _use(state, 'oracle');
    expect(next.p1.energyDeck, 4);
    // Not in the phase in which everybody draws.
    var turn = _do(state, const EndMainPhaseAction());
    turn = _do(turn, const EndMainPhaseAction());
    expect(turn.activePlayer, PlayerSeat.p1);
    expect(turn.p1.hand, hasLength(1));
    expect(turn.p1.energyDeck, 3);
  });

  test('a card can react when it gets Energy', () {
    final state = _state(['CHARGED', 'PLAIN', 'CHARGER']);
    GameState attach(String id) =>
        _do(state, AttachEnergyAction(targetInstanceId: id));
    expect(attach('charged').p1.hand, hasLength(1));
    expect(attach('plain').p1.hand, isEmpty);
    final next = _choose(_use(state, 'charger'), ['charged']);
    expect(next.p1.hand, hasLength(1));
    // Once for all that one effect brings, even if it comes card by card.
    final spread = _state(['CHARGED', 'PLAIN', 'GATHERER']);
    var moved = spread.withBoard(
      .p1,
      spread.p1.copyWith(
        restedEnergy: 0,
        leader: spread.p1.leader.copyWith(attachedEnergy: 2),
      ),
    );
    moved = _use(moved, 'gatherer');
    expect(moved.pendingPrompt, isNull);
    expect(moved.findInPlay('charged')!.$2.attachedEnergy, 2);
    expect(moved.p1.hand, hasLength(1));
    // It sees all of it, or what the player gave before stopping.
    final asked = _use(
      _state(['LOADED', 'CHARGER', 'GATHERER']).withBoard(
        .p1,
        moved.p1.copyWith(
          hand: const [],
          leader: moved.p1.leader.copyWith(attachedEnergy: 1),
          characters: [
            _own('LOADED'),
            _own('CHARGER').copyWith(attachedEnergy: 1),
            _own('GATHERER'),
          ],
        ),
      ),
      'gatherer',
    );
    final siphon = _state(['CHARGED', 'PLAIN', 'SIPHON']);
    final open = _choose(
      _use(
        siphon.withBoard(
          .p1,
          siphon.p1.copyWith(
            restedEnergy: 0,
            leader: siphon.p1.leader.copyWith(attachedEnergy: 1),
            characters: [
              for (final c in siphon.p1.characters)
                c.copyWith(attachedEnergy: c.cardId == 'PLAIN' ? 2 : 0),
            ],
          ),
        ),
        'siphon',
      ),
      ['charged'],
    );
    expect(_choose(open, []).p1.hand, isEmpty);
    final one = _choose(open, ['plain']);
    expect(one.p1.hand, isEmpty);
    expect(_choose(one, []).p1.hand, hasLength(1));
    expect(_choose(one, ['plain']).p1.hand, hasLength(1));
    expect(asked.pendingPrompt, isNull);
    expect(asked.findInPlay('loaded')!.$2.attachedEnergy, 2);
    expect(asked.p1.hand, hasLength(1));
  });

  test('a card can ask if a hand was trashed in this turn', () {
    final state = _state(['WASTREL', 'MOURNER'], cards: 2);
    expect(_canUse(state, 'mourner'), isFalse);
    var next = _choose(_use(state, 'wastrel'), ['p1_h0']);
    expect(next.handsTrashed, {PlayerSeat.p1});
    expect(_canUse(next, 'mourner'), isTrue);
    final leader = _state(['WASTREL'], cards: 2, leader: 'REMORSEFUL');
    expect(_canUse(leader, 'p1_leader'), isFalse);
    expect(
      _canUse(_choose(_use(leader, 'wastrel'), ['p1_h0']), 'p1_leader'),
      isTrue,
    );
    final holding = _state(['WASTREL'], hand: ['BARGAIN'], cards: 1);
    int cost(GameState state) =>
        state.effectiveCost(state.p1.hand.first, _catalog);
    final paid = _choose(_use(holding, 'wastrel'), ['p1_h0']);
    expect(cost(holding) - cost(paid), 1);
    final seen = ProjectedGameState.fromJson(
      (jsonDecode(jsonEncode(projectGameState(next, .p1).toJson())) as Map)
          .cast<String, Object?>(),
    );
    expect(seen.handsTrashed, {PlayerSeat.p1});
    next = _do(next, const EndMainPhaseAction());
    expect(next.handsTrashed, isEmpty);
  });

  group('face-up Life can go to another place than the hand', () {
    GameState hit(GameState state) {
      var next = _do(
        state.copyWith(activePlayer: .p2),
        const DeclareAttackAction(
          attackerInstanceId: 'plain',
          targetInstanceId: 'p1_leader',
        ),
      );
      while (next.battle != null && next.pendingPrompt == null) {
        next = _do(next, const PassCounterStepAction());
      }
      return next;
    }

    GameState against({String leader = 'RADIANT', String? top}) => _lit(
      _state([], theirs: ['PLAIN'], leader: leader),
      .p1,
      top: top,
    );

    test('after an attack', () {
      final next = hit(against());
      expect(next.p1.life, hasLength(3));
      expect(next.p1.hand, isEmpty);
      expect(next.p1.deck.last.instanceId, 'p1_l0');
      expect(next.p1.deck.last.faceUp, isFalse);
      expect(hit(against(leader: 'LEAD')).p1.hand.single.faceUp, isFalse);
    });

    test('but its life trigger can be used first', () {
      final asked = hit(against(top: 'SURPRISE'));
      final used = _do(
        asked,
        const ResolveLifeTriggerAction(activateTrigger: true),
      );
      expect(used.p1.trash.single.instanceId, 'p1_l0');
      expect(used.p1.trash.single.faceUp, isFalse);
      expect(used.p1.hand, hasLength(1));
      final kept = _do(
        asked,
        const ResolveLifeTriggerAction(activateTrigger: false),
      );
      expect(kept.p1.hand, isEmpty);
      expect(kept.p1.deck.last.instanceId, 'p1_l0');
      expect(kept.p1.deck.last.faceUp, isFalse);
    });

    test('when it pays for something', () {
      final state = _lit(_state(['DIGGER'], leader: 'RADIANT'), .p1);
      final next = _use(state, 'digger');
      expect([for (final c in next.p1.hand) c.instanceId], ['p1_l1', 'p1_d0']);
      expect(next.p1.deck.last.instanceId, 'p1_l0');
      final crested = _lit(_state(['DIGGER'], leader: 'CRESTED'), .p1);
      final both = crested.withBoard(
        .p1,
        crested.p1.copyWith(
          life: [for (final c in crested.p1.life) c.copyWith(faceUp: true)],
        ),
      );
      final kept = _use(both, 'digger');
      // They stay in order, and the ability has drawn the upper one.
      expect(kept.p1.hand.single.instanceId, 'p1_l0');
      expect(kept.p1.deck.first.instanceId, 'p1_l1');
    });
  });

  test('a card can react to Life that comes to the hand', () {
    GameState attacked({String leader = 'LEAD', String? top}) {
      var next = _do(
        _lit(
          _state(['HEIR'], theirs: ['PLAIN'], leader: leader),
          .p1,
          top: top,
        ).copyWith(activePlayer: .p2),
        const DeclareAttackAction(
          attackerInstanceId: 'plain',
          targetInstanceId: 'p1_leader',
        ),
      );
      while (next.battle != null && next.pendingPrompt == null) {
        next = _do(next, const PassCounterStepAction());
      }
      return next;
    }

    expect(attacked().p1.energyDeck, 4);
    expect(attacked(leader: 'RADIANT').p1.energyDeck, 5);
    final asked = attacked(top: 'SURPRISE');
    expect(asked.p1.energyDeck, 5);
    GameState answer({required bool use}) =>
        _do(asked, ResolveLifeTriggerAction(activateTrigger: use));
    expect(answer(use: true).p1.energyDeck, 5);
    expect(answer(use: false).p1.energyDeck, 4);
    // Once for both cards.
    final paid = _use(_state(['HEIR', 'DIGGER']), 'digger');
    expect(paid.p1.energyDeck, 4);
  });

  test('two costs can be paid in play if they never want the same card', () {
    final state = _state(['ENVOY', 'PLAIN', 'ORACLE']);
    var next = _use(state, 'envoy');
    next = _choose(next, ['oracle']);
    expect(next.p1.leader.rested, isTrue);
    expect(next.p1.hand, hasLength(2));
    expect(_canUse(_state(['ENVOY']), 'envoy'), isFalse);
  });

  test('abilities keep these parts in JSON', () {
    for (final card in _catalog.search()) {
      final json = jsonDecode(jsonEncode(card.toJson())) as Map;
      expect(
        jsonEncode(CardDefinition.fromJson(json.cast<String, Object?>())),
        jsonEncode(card),
      );
    }
  });

  test('parts that make no sense are refused', () {
    void refuses(
      List<Map<String, Object?>> effects, {
      Map<String, Object?> ability = const {},
      Map<String, Object?> more = const {},
    }) => expect(
      () => CardDefinition.fromJson(
        _card('BAD', effects: effects, ability: ability, more: more),
      ),
      throwsArgumentError,
      reason: '$effects $ability',
    );
    const leader = {'type': 'leader', 'life': 4, 'cost': null};
    final search = {'kind': 'searchDeck', 'filter': _at('deckTop')};
    refuses([
      {...search, 'rest': 'trash'},
    ]);
    refuses(
      [
        {...search, 'to': 'play'},
      ],
      ability: {'trigger': 'onGameStart'},
    );
    refuses(_draw, ability: {'trigger': 'onGameStart'}, more: leader);
    refuses([search], ability: {'trigger': 'onGameStart'}, more: leader);
    refuses(
      [
        {...search, 'to': 'play', 'ifNone': _draw},
      ],
      ability: {'trigger': 'onGameStart'},
      more: leader,
    );
    refuses(
      [
        {...search, 'kind': 'searchTopDeck', 'lookCount': 5, 'to': 'play'},
      ],
      ability: {'trigger': 'onGameStart'},
      more: leader,
    );
    refuses(
      [
        {'kind': 'faceUpLife', 'to': 'lifeTop'},
      ],
      ability: {'trigger': 'continuous'},
      more: leader,
    );
    refuses(
      [
        {'kind': 'faceUpLife', 'to': 'trash'},
      ],
      ability: {'trigger': 'continuous'},
    );
    refuses(_draw, ability: {'trigger': 'onRested', 'to': 'hand'});
    refuses(_draw, ability: {'trigger': 'onDraw', 'watch': _at('character')});
  });
}
