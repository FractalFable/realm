import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

const _draw = [
  {'kind': 'draw', 'count': 1},
];
const _restSelf = [
  {'kind': 'restSelf'},
];

Map<String, Object?> _at(String zone, [String owner = 'self']) => {
  'owner': owner,
  'zone': zone,
};

Map<String, Object?> _move(
  Map<String, Object?> from,
  String to, [
  Map<String, Object?> more = const {},
]) => {'kind': 'moveCards', 'target': from, 'to': to, ...more};

const _one = {'minTargets': 1};
const _two = {'minTargets': 2, 'maxTargets': 2};

/// A Character called [id] that does [effects] for [costs].
Map<String, Object?> _card(
  String id, {
  List<Map<String, Object?>> costs = _restSelf,
  List<Map<String, Object?>> effects = _draw,
}) => {
  'id': id,
  'name': id,
  'type': 'character',
  'colors': ['red'],
  'cost': 4,
  'power': 5000,
  'abilities': [
    {'id': 'a', 'trigger': 'activateMain', 'costs': costs, 'effects': effects},
  ],
};

final _catalog = CardCatalog.fromManifest(
  CardPackManifest.fromJson({
    'packId': 'test',
    'name': 'Test',
    'version': '1',
    'cards': [
      {
        ..._card('LEAD'),
        'type': 'leader',
        'life': 4,
        'cost': null,
        'abilities': <Object?>[],
      },
      {..._card('PLAIN'), 'abilities': <Object?>[]},
      {..._card('LOOT'), 'abilities': <Object?>[]},
      // Costs.
      _card(
        'TAKER',
        costs: [
          {'kind': 'takeLife', 'count': 1, 'orBottom': true},
        ],
      ),
      _card(
        'BURNER',
        costs: [
          {'kind': 'trashLife', 'count': 2},
        ],
      ),
      _card(
        'FLIPPER',
        costs: [
          {'kind': 'turnLife', 'count': 2, 'faceUp': true},
        ],
      ),
      _card('MILLER', costs: [_move(_at('deckTop'), 'trash', _pay2)]),
      // Moves.
      _card(
        'JAILER',
        effects: [
          _move(_at('character', 'any'), 'lifeTopOrBottom', {'faceUp': true}),
        ],
      ),
      _card('HIDER', effects: [_move(_at('hand'), 'lifeTop')]),
      _card('SORTER', effects: [_move(_at('hand'), 'deckTopOrBottom', _two)]),
      _card('HEALER', effects: [_move(_at('life'), 'hand')]),
      _card(
        'BULLY',
        effects: [
          _move(_at('hand', 'opponent'), 'trash', {
            ..._one,
            'chosenBy': 'opponent',
          }),
          ..._draw,
        ],
      ),
      _card(
        'GRINDER',
        effects: [_move(_at('deckTop', 'opponent'), 'trash', _two)],
      ),
      _card(
        'HUSHER',
        effects: [
          {'kind': 'turnLife', 'all': true, 'faceUp': false},
        ],
      ),
      _card(
        'WARDEN',
        effects: [
          _move(_at('character', 'opponent'), 'lifeTopOrBottom', {
            'maxTargets': 2,
            'faceUp': true,
          }),
        ],
      ),
      {
        ..._card('CLINGER'),
        'abilities': [
          {
            'id': 'a',
            'trigger': 'insteadOfLeaving',
            'by': 'opponentEffect',
            'optional': true,
            'costs': [
              {
                'kind': 'moveCards',
                'target': {..._at('character'), 'excludeSelf': true},
                'to': 'trash',
                'count': 1,
              },
            ],
            'effects': <Object?>[],
          },
        ],
      },
      _card(
        'DIVER',
        effects: [
          _move(_at('deckTop'), 'lifeTop', _two),
          _move(_at('trash', 'opponent'), 'deckTopOrBottom', {
            ..._one,
            'chosenBy': 'opponent',
          }),
        ],
      ),
      // Choices.
      _card(
        'TURNER',
        effects: [
          {
            'kind': 'mayDo',
            'effects': [
              {'kind': 'turnLife', 'count': 1, 'faceUp': true},
            ],
            'ifDone': _draw,
          },
        ],
      ),
      _card(
        'DEALER',
        effects: [
          {
            'kind': 'chooseOne',
            'chosenBy': 'opponent',
            'options': [
              {'label': 'They draw', 'effects': _draw},
              {
                'label': 'You lose Life',
                'effects': [
                  {
                    'kind': 'trashTopLife',
                    'targetOwner': 'opponent',
                    'count': 1,
                  },
                ],
              },
            ],
          },
          {'kind': 'setEnergyActive', 'count': 1},
        ],
      ),
      _card(
        'TRADER',
        effects: [
          {
            'kind': 'mayDo',
            'effects': [
              {'kind': 'drawThenTrash', 'drawCount': 0, 'trashCount': 2},
            ],
            'ifDone': [
              {'kind': 'koAll', 'target': _at('character', 'opponent')},
            ],
          },
          ..._draw,
        ],
      ),
    ],
  }),
);
const _pay2 = {'count': 2};
final _engine = GameEngine(_catalog);

CardInstance _own(String id) =>
    CardInstance(instanceId: id.toLowerCase(), cardId: id, turnPlayed: 1);

/// [card] is in play for the first player, whose turn it is.
GameState _state(
  String card, {
  List<String> hand = const [],
  List<String> theirHand = const [],
  int life = 4,
  int faceUp = 0,
  int deck = 10,
  List<String> theirs = const [],
  List<String> theirTrash = const [],
}) {
  PlayerBoardState board(PlayerSeat seat) => PlayerBoardState(
    seat: seat,
    leader: CardInstance(instanceId: '${seat.name}_leader', cardId: 'LEAD'),
    characters: [
      if (seat == .p1)
        _own(card)
      else
        CardInstance(instanceId: 'rival', cardId: 'PLAIN'),
      if (seat == .p2)
        for (final id in theirs) _own(id),
    ],
    hand: [for (final id in seat == .p1 ? hand : theirHand) _own(id)],
    activeEnergy: 5,
    restedEnergy: 1,
    energyDeck: 4,
    deck: [
      for (var i = 0; i < deck; i++)
        CardInstance(instanceId: '${seat.name}_d$i', cardId: 'PLAIN'),
    ],
    life: [
      for (var i = 0; i < life; i++)
        CardInstance(
          instanceId: '${seat.name}_l$i',
          cardId: 'PLAIN',
          faceUp: i < faceUp,
        ),
    ],
    trash: [
      if (seat == .p2)
        for (final id in theirTrash) _own(id),
    ],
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
  final seat = state.pendingPrompt?.player ?? PlayerSeat.p1;
  final result = _engine.applyAction(state, seat, action);
  expect(result.errorOrNull, isNull, reason: '$action');
  return result.valueOrNull!;
}

ActivateAbilityAction _using(String id) =>
    ActivateAbilityAction(sourceInstanceId: id.toLowerCase(), abilityId: 'a');

/// The state after the card in play has used its ability.
GameState _use(GameState state) =>
    _do(state, _using(state.p1.characters.first.cardId));

GameState _choose(GameState state, List<String> ids) =>
    _do(state, SelectTargetsAction(targetInstanceIds: ids));

ChooseOptionPrompt _choice(GameState state) =>
    state.pendingPrompt! as ChooseOptionPrompt;

GameState _pick(GameState state, String label) {
  final labels = _choice(state).labels;
  expect(labels, contains(label));
  return _do(state, ChooseOptionAction(labels.indexOf(label)));
}

bool _possible(GameState state) =>
    _engine.applyAction(state, .p1, _using(state.p1.characters.first.cardId))
        is EngineOk;

List<String> _ids(List<CardInstance> cards) => [
  for (final card in cards) card.instanceId,
];

void main() {
  group('costs', () {
    test('a Life card can come from the top or the bottom', () {
      final asked = _use(_state('TAKER'));
      final top = _pick(asked, 'Top of Life');
      expect(_ids(top.p1.hand), ['p1_l0', 'p1_d0']);
      final bottom = _pick(asked, 'Bottom of Life');
      expect(_ids(bottom.p1.hand), ['p1_l3', 'p1_d0']);
      expect(_ids(bottom.p1.life), ['p1_l0', 'p1_l1', 'p1_l2']);
    });

    test('the last Life card needs no question', () {
      final done = _use(_state('TAKER', life: 1));
      expect(done.pendingPrompt, isNull);
      expect(done.p1.life, isEmpty);
      expect(_possible(_state('TAKER', life: 0)), isFalse);
    });

    test('Life cards go to the trash face down', () {
      final done = _use(_state('BURNER', faceUp: 1));
      expect(_ids(done.p1.trash), ['p1_l0', 'p1_l1']);
      expect(done.p1.trash.any((card) => card.faceUp), isFalse);
      expect(_possible(_state('BURNER', life: 1)), isFalse);
    });

    test('Life cards are turned only if all lie the other way', () {
      final done = _use(_state('FLIPPER'));
      expect(done.p1.lifeFaceUp, [true, true, false, false]);
      expect(_possible(_state('FLIPPER', faceUp: 1)), isFalse);
      expect(_possible(_state('FLIPPER', life: 1)), isFalse);
      // Both players see the cards that lie face up, and only those.
      final seen = projectGameState(done, .p2).p1.life;
      expect(
        [for (final slot in seen) slot.cardId],
        ['PLAIN', 'PLAIN', null, null],
      );
    });

    test('the next cards of the deck can pay', () {
      final done = _use(_state('MILLER'));
      expect(_ids(done.p1.trash), ['p1_d0', 'p1_d1']);
      expect(_ids(done.p1.hand), ['p1_d2']);
      expect(_possible(_state('MILLER', deck: 1)), isFalse);
    });
  });

  group('moves', () {
    test('a Character goes to the Life of its owner, on either end', () {
      final asked = _choose(_use(_state('JAILER')), ['rival']);
      final done = _pick(asked, 'PLAIN: Bottom of Life');
      expect(_ids(done.p2.life).last, 'rival');
      expect(done.p2.lifeFaceUp, [false, false, false, false, true]);
      expect(done.p2.characters, isEmpty);
      final empty = _choose(_use(_state('JAILER', life: 0)), ['rival']);
      expect(empty.pendingPrompt, isNull);
      expect(_ids(empty.p2.life), ['rival']);
    });

    test('a hand card that goes to Life face down stays a secret', () {
      final state = _state('HIDER', hand: ['LOOT', 'PLAIN']);
      final done = _choose(_use(state), ['loot']);
      expect(done.p1.life.first.instanceId, 'loot');
      final seen = jsonEncode(projectGameState(done, .p2).toJson());
      expect(seen.toLowerCase(), isNot(contains('loot')));
    });

    test('each of several cards can go to either end', () {
      final state = _state('SORTER', hand: ['LOOT', 'PLAIN', 'TAKER']);
      var next = _choose(_use(state), ['loot', 'taker']);
      next = _pick(next, 'LOOT: Top of the Deck');
      // The opponent does not learn what goes there.
      expect(
        projectGameState(next, .p2).pendingPrompt,
        isA<WaitingOnOpponentPrompt>(),
      );
      next = _pick(next, 'TAKER: Bottom of the Deck');
      expect(next.p1.deck.first.instanceId, 'loot');
      expect(next.p1.deck.last.instanceId, 'taker');
      expect(_ids(next.p1.hand), ['plain']);
    });

    test('a pile asks first if its player may say no', () {
      final asked = _use(_state('HEALER'));
      expect(_choice(asked).labels, ['Yes', 'No']);
      expect(_ids(_pick(asked, 'Yes').p1.hand), ['p1_l0']);
      expect(_pick(asked, 'No').p1.life, hasLength(4));
    });

    test('the opponent chooses from their own hand', () {
      final state = _state('BULLY', theirHand: ['LOOT', 'PLAIN']);
      final asked = _use(state);
      expect(asked.pendingPrompt!.player, PlayerSeat.p2);
      expect(
        projectGameState(asked, .p1).pendingPrompt,
        isA<WaitingOnOpponentPrompt>(),
      );
      final again = ProjectedGameState.fromJson(
        projectGameState(asked, .p2).toJson(),
      ).pendingPrompt;
      expect(
        ((again! as VisiblePrompt).prompt as SelectTargetsPrompt).controller,
        PlayerSeat.p1,
      );
      final done = _choose(asked, ['loot']);
      expect(_ids(done.p2.trash), ['loot']);
      // The rest of the ability belongs to its own player.
      expect(done.p1.hand, hasLength(1));
      expect(done.p2.hand, hasLength(1));
    });

    test('as many cards as there are leave a deck', () {
      expect(_use(_state('GRINDER')).p2.trash, hasLength(2));
      final done = _use(_state('GRINDER', deck: 1));
      expect(done.p2.trash, hasLength(1));
      expect(done.winner, PlayerSeat.p1);
    });

    test('a card that left to save another one is not moved again', () {
      final state = _state('WARDEN', theirs: ['CLINGER']);
      var next = _choose(_use(state), ['clinger', 'rival']);
      next = _pick(next, 'CLINGER: Top of Life');
      next = _do(next, const ConfirmAbilityAction(use: true));
      expect(next.pendingPrompt, isNull);
      expect(_ids(next.p2.characters), ['clinger']);
      expect(_ids(next.p2.trash), ['rival']);
      expect(next.p2.life, hasLength(4));
    });

    test('the top card of a pile stays on top', () {
      final state = _state('DIVER', theirTrash: ['LOOT']);
      final asked = _use(state);
      expect(_ids(asked.p1.life).take(3), ['p1_d0', 'p1_d1', 'p1_l0']);
      // Who chooses the card also chooses where it goes.
      final placed = _choice(asked);
      expect(
        (placed.player, placed.controller),
        (PlayerSeat.p2, PlayerSeat.p1),
      );
      final done = _pick(asked, 'LOOT: Top of the Deck');
      expect(done.p2.deck.first.instanceId, 'loot');
    });

    test('a face-up Life card lies face down again once it is lost', () {
      var next = _do(
        _state('PLAIN', faceUp: 1),
        const DeclareAttackAction(
          attackerInstanceId: 'p1_leader',
          targetInstanceId: 'p2_leader',
        ),
      );
      while (next.battle != null && next.pendingPrompt == null) {
        next = _engine
            .applyAction(next, .p2, _engine.legalActions(next, .p2).last)
            .valueOrNull!;
      }
      if (next.pendingPrompt is LifeTriggerPrompt) {
        next = _do(
          next,
          const ResolveLifeTriggerAction(activateTrigger: false),
        );
      }
      expect(next.p2.life, hasLength(3));
      expect(next.p2.hand.single.instanceId, 'p2_l0');
      expect(next.p2.hand.single.faceUp, isFalse);
    });

    test('all Life cards turn face down', () {
      final done = _use(_state('HUSHER', faceUp: 3));
      expect(done.p1.lifeFaceUp, everyElement(isFalse));
    });
  });

  group('choices', () {
    test('the opponent picks, and the ability goes on for its player', () {
      final asked = _use(_state('DEALER'));
      expect(asked.pendingPrompt!.player, PlayerSeat.p2);
      expect(_engine.legalActions(asked, .p2), hasLength(2));
      final prompt = ProjectedGameState.fromJson(
        projectGameState(asked, .p2).toJson(),
      ).pendingPrompt;
      expect(((prompt! as VisiblePrompt).prompt as ChooseOptionPrompt).labels, [
        'They draw',
        'You lose Life',
      ]);
      final drawn = _pick(asked, 'They draw');
      expect(drawn.p1.hand, hasLength(1));
      expect(drawn.p1.restedEnergy, 0);
      expect(_pick(asked, 'You lose Life').p2.life, hasLength(3));
      final wrong = _engine.applyAction(
        asked,
        .p2,
        const ChooseOptionAction(2),
      );
      expect(wrong.errorOrNull, isNotNull);
    });

    test('what follows "if you do" needs all that comes before it', () {
      final asked = _use(_state('TRADER', hand: ['LOOT', 'PLAIN']));
      final yes = _choose(_pick(asked, 'Yes'), ['loot', 'plain']);
      expect(yes.p2.characters, isEmpty);
      expect(yes.p1.hand, hasLength(1));
      final no = _pick(asked, 'No');
      expect(no.p2.characters, hasLength(1));
      expect(no.p1.hand, hasLength(3));

      final short = _use(_state('TRADER', hand: ['LOOT']));
      expect(short.pendingPrompt, isNull);
      expect(short.p2.characters, hasLength(1));
      expect(short.p1.hand, hasLength(2));
    });

    test('Life that already lies that way cannot be turned for it', () {
      final asked = _use(_state('TURNER'));
      final done = _pick(asked, 'Yes');
      expect(done.p1.lifeFaceUp.first, isTrue);
      expect(done.p1.hand, hasLength(1));
      for (final state in [
        _state('TURNER', faceUp: 1),
        _state('TURNER', life: 0),
      ]) {
        final skipped = _use(state);
        expect(skipped.pendingPrompt, isNull);
        expect(skipped.p1.hand, isEmpty);
      }
    });

    test('the solo opponent answers every question', () {
      final bot = SoloBot(_catalog);
      final offer = _use(_state('DEALER'));
      final answer = bot.chooseAction(offer, .p2);
      expect(answer, isA<ChooseOptionAction>());
      for (final card in ['JAILER', 'SORTER', 'TRADER', 'TAKER', 'HEALER']) {
        var state = _use(_state(card, hand: ['LOOT', 'PLAIN']));
        while (state.pendingPrompt != null) {
          final player = state.pendingPrompt!.player;
          state = _do(state, bot.chooseAction(state, player));
        }
      }
    });
  });

  test('abilities keep these parts in JSON', () {
    for (final card in _catalog.search()) {
      final json = jsonDecode(jsonEncode(card.toJson()));
      expect(
        jsonEncode(
          CardDefinition.fromJson((json as Map).cast<String, Object?>()),
        ),
        jsonEncode(card),
      );
    }
    final action = GameAction.fromJson(const ChooseOptionAction(1).toJson());
    expect((action as ChooseOptionAction).index, 1);
  });

  test('parts that make no sense are refused', () {
    for (final effect in <Map<String, Object?>>[
      _move(_at('hand'), 'trash', {'faceUp': true}),
      _move(_at('hand'), 'trash', {'orBottom': true}),
      _move(_at('hand'), 'trash', {'chosenBy': 'opponent'}),
      _move({..._at('life'), 'maxCost': 3}, 'hand'),
      _move(_at('deckTop'), 'trash', {'minTargets': 1, 'maxTargets': 2}),
      _move(_at('trash'), 'hand', {'chosenId': 'x'}),
      {'kind': 'turnLife', 'count': 0, 'faceUp': true},
      {'kind': 'turnLife', 'count': 1},
      {'kind': 'mayDo', 'effects': <Object?>[]},
      {
        'kind': 'mayDo',
        'effects': [_move(_at('hand'), 'trash')],
        'ifDone': _draw,
      },
      {
        'kind': 'mayDo',
        'effects': [
          _move(_at('hand'), 'trash', _one),
          _move(_at('hand'), 'deckTop', _one),
        ],
        'ifDone': _draw,
      },
      {
        'kind': 'mayDo',
        'effects': [
          {'kind': 'setEnergyActive', 'count': 1},
        ],
        'ifDone': _draw,
      },
      {
        'kind': 'chooseOne',
        'options': [
          {'label': 'A', 'effects': _draw},
        ],
      },
      {
        'kind': 'chooseOne',
        'options': [
          {'label': 'A', 'effects': _draw},
          {'label': 'A', 'effects': _draw},
        ],
      },
    ]) {
      expect(
        () => CardDefinition.fromJson(_card('BAD', effects: [effect])),
        throwsArgumentError,
        reason: '$effect',
      );
    }
    expect(
      () => CardDefinition.fromJson(
        _card(
          'BAD',
          costs: [
            {'kind': 'takeLife', 'count': 1},
            {'kind': 'turnLife', 'count': 2, 'faceUp': true},
          ],
        ),
      ),
      throwsArgumentError,
    );
  });
}
