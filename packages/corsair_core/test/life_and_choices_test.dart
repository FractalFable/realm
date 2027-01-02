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
      {
        ..._card('GEM'),
        'abilities': <Object?>[],
        'counter': 2000,
        'keywords': ['rush'],
      },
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
      // Looking at cards.
      _card(
        'SCOUT',
        effects: [
          {'kind': 'arrangeTopDeck', 'count': 3},
          ..._draw,
        ],
      ),
      _card(
        'SEER',
        effects: [
          {'kind': 'arrangeTopLife', 'owner': 'any', 'count': 1},
          ..._draw,
        ],
      ),
      _card(
        'SPY',
        effects: [
          {'kind': 'arrangeLife', 'owner': 'opponent'},
        ],
      ),
      _card(
        'GAMBLER',
        effects: [
          {
            'kind': 'revealTopDeck',
            'filter': {
              ..._at('deckTop'),
              'names': ['LOOT'],
            },
            'effects': [
              {'kind': 'setEnergyActive', 'count': 1},
            ],
            'to': 'deckBottom',
          },
        ],
      ),
      _card(
        'PROPHET',
        effects: [
          {
            'kind': 'revealTopDeck',
            'filter': _at('deckTop'),
            'effects': [
              {'kind': 'arrangeTopDeck', 'count': 2},
            ],
            'to': 'hand',
          },
        ],
      ),
      _card(
        'DRAWER',
        effects: [
          {
            'kind': 'revealTopDeck',
            'filter': _at('deckTop'),
            'effects': _draw,
            'to': 'deckBottom',
          },
        ],
      ),
      _card(
        'CAPTAIN',
        effects: [
          {
            'kind': 'searchTopDeck',
            'lookCount': 4,
            'maxPicks': 2,
            'filter': _at('deckTop'),
            'to': 'play',
            'rest': 'deckTopOrBottom',
          },
        ],
      ),
      _card(
        'RECRUITER',
        effects: [
          {
            'kind': 'searchTopDeck',
            'lookCount': 3,
            'filter': {
              ..._at('deckTop'),
              'names': ['LOOT'],
            },
            'to': 'play',
            'rested': true,
            'rest': 'deckTopOrBottom',
            'reveal': true,
          },
          ..._draw,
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
  List<String> onDeck = const [],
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
      for (final id in onDeck)
        CardInstance(
          instanceId: '${seat.name}_${id.toLowerCase()}',
          cardId: id,
        ),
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

    test('both players are shown what a deck loses to the trash', () {
      for (final (id, seat) in [
        ('MILLER', PlayerSeat.p1),
        ('GRINDER', PlayerSeat.p2),
      ]) {
        final done = _use(_state(id));
        for (final viewer in ViewerRole.values) {
          final shown = projectGameState(
            done,
            viewer,
          ).log.singleWhere((entry) => entry.revealedCardIds.isNotEmpty);
          expect(shown.revealedCardIds, ['PLAIN', 'PLAIN']);
          expect(
            shown.targetInstanceIds,
            _ids(done.boardOf(seat).trash),
            reason: id,
          );
        }
      }
      // Life cards have their own way to be seen.
      expect(
        _use(_state('BURNER')).log.expand((entry) => entry.revealedCardIds),
        isEmpty,
      );
    });
  });

  group('moves', () {
    test('a Character goes to the Life of its owner, on either end', () {
      final asked = _choose(_use(_state('JAILER')), ['rival']);
      final done = _pick(asked, 'Bottom of Life');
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

    test('before the rule, each of several cards could go to either end', () {
      final state = _state(
        'SORTER',
        hand: ['LOOT', 'PLAIN', 'TAKER'],
      ).copyWith(splitsEnds: true);
      var next = _choose(_use(state), ['loot', 'taker']);
      // The answers do not name the card, but the question and the log do.
      expect(_choice(next).labels, ['Top of the Deck', 'Bottom of the Deck']);
      final sent = ProjectedGameState.fromJson(
        projectGameState(next, .p1).toJson(),
      ).pendingPrompt;
      expect(
        ((sent! as VisiblePrompt).prompt as ChooseOptionPrompt).targetId,
        'loot',
      );
      next = _pick(next, 'Top of the Deck');
      // The opponent does not learn what goes there.
      expect(
        projectGameState(next, .p2).pendingPrompt,
        isA<WaitingOnOpponentPrompt>(),
      );
      expect(_choice(next).targetId, 'taker');
      expect(
        jsonEncode(projectGameState(next, .p1).toJson()),
        contains(r'chose \"Top of the Deck\" for LOOT (LOOT).'),
      );
      expect(
        jsonEncode(projectGameState(next, .p2).toJson()).toLowerCase(),
        isNot(contains('loot')),
      );
      next = _pick(next, 'Bottom of the Deck');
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
      next = _pick(next, 'Top of Life');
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
      final done = _pick(asked, 'Top of the Deck');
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

  group('looking at cards', () {
    test('cards go back on top or to the bottom in any order', () {
      final asked = _use(_state('SCOUT'));
      expect(asked.p1.deck, hasLength(10));
      expect(
        projectGameState(asked, .p2).pendingPrompt,
        isA<WaitingOnOpponentPrompt>(),
      );
      final seen = ProjectedGameState.fromJson(
        projectGameState(asked, .p1).toJson(),
      ).pendingPrompt;
      final prompt = (seen! as VisiblePrompt).prompt as ArrangeCardsPrompt;
      expect(_ids(prompt.cards), ['p1_d0', 'p1_d1', 'p1_d2']);
      expect(
        (prompt.owner, prompt.life, prompt.toBottom),
        (PlayerSeat.p1, false, true),
      );

      final done = _do(
        asked,
        const ArrangeCardsAction(top: ['p1_d2', 'p1_d0', 'p1_d1']),
      );
      expect(_ids(done.p1.hand), ['p1_d2']);
      expect(_ids(done.p1.deck).take(3), ['p1_d0', 'p1_d1', 'p1_d3']);

      for (final wrong in const [
        ArrangeCardsAction(top: ['p1_d0', 'p1_d1']),
        ArrangeCardsAction(top: ['p1_d0', 'p1_d1', 'p1_d3']),
        // Some on top and some at the bottom.
        ArrangeCardsAction(top: ['p1_d2', 'p1_d0'], bottom: ['p1_d1']),
        ArrangeCardsAction(top: ['p1_d0', 'p1_d1'], bottom: ['p1_d1']),
      ]) {
        final result = _engine.applyAction(asked, .p1, wrong);
        expect(result.errorOrNull?.code, RuleErrorCode.invalidPromptResponse);
      }
    });

    test('the player says whose Life they look at', () {
      final asked = _use(_state('SEER', faceUp: 1));
      expect(_choice(asked).labels, ['Your Life', "Opponent's Life", 'None']);
      final done = _do(
        _pick(asked, "Opponent's Life"),
        const ArrangeCardsAction(top: [], bottom: ['p2_l0']),
      );
      expect(done.p2.life.last.instanceId, 'p2_l0');
      expect(done.p2.lifeFaceUp, [false, false, false, true]);
      expect(_pick(asked, 'None').p1.hand, hasLength(1));
      // Without any Life, the rest still happens.
      expect(_use(_state('SEER', life: 0)).p1.hand, hasLength(1));
    });

    test('the coach says only what happens to the cards', () {
      String told(GameState state, ArrangeCardsAction action) =>
          moveInWords(_catalog, state, action, seenBy: .p1);
      const down = ArrangeCardsAction(top: [], bottom: ['p1_l0']);
      final several = _pick(_use(_state('SEER')), 'Your Life');
      expect(told(several, down), 'put at the bottom: PLAIN (PLAIN)');
      expect(
        told(several, const ArrangeCardsAction(top: ['p1_l0'])),
        'put on top: PLAIN (PLAIN)',
      );
      final only = _pick(_use(_state('SEER', life: 1)), 'Your Life');
      expect(told(only, down), 'leave PLAIN (PLAIN) where it is');
      final whole = _use(_state('SCOUT', onDeck: ['GEM'], deck: 1));
      expect(
        told(
          whole,
          const ArrangeCardsAction(top: [], bottom: ['p1_gem', 'p1_d0']),
        ),
        'leave GEM (GEM), PLAIN (PLAIN) where they are',
      );
      expect(
        told(
          whole,
          const ArrangeCardsAction(top: ['p1_d0'], bottom: ['p1_gem']),
        ),
        'put in order, from the top: PLAIN (PLAIN), GEM (GEM)',
      );
      expect(
        told(
          _use(_state('SCOUT', onDeck: ['GEM'])),
          const ArrangeCardsAction(
            top: [],
            bottom: ['p1_d1', 'p1_gem', 'p1_d0'],
          ),
        ),
        'put at the bottom: PLAIN (PLAIN), GEM (GEM), PLAIN (PLAIN)',
      );
    });

    test('a whole pile only changes its order', () {
      final asked = _use(_state('SPY', life: 2));
      final wrong = _engine.applyAction(
        asked,
        .p1,
        const ArrangeCardsAction(top: ['p2_l0'], bottom: ['p2_l1']),
      );
      expect(wrong.errorOrNull, isNotNull);
      final done = _do(
        asked,
        const ArrangeCardsAction(top: ['p2_l1', 'p2_l0']),
      );
      expect(_ids(done.p2.life), ['p2_l1', 'p2_l0']);
    });

    test('the top card is shown, and does its work only if it fits', () {
      final fits = _use(_state('GAMBLER', onDeck: ['LOOT']));
      expect(fits.p1.restedEnergy, 0);
      expect(fits.p1.deck.last.instanceId, 'p1_loot');
      expect(fits.log.any((e) => e.message.contains('revealed LOOT')), isTrue);
      final not = _use(_state('GAMBLER'));
      expect(not.p1.restedEnergy, 1);
      expect(not.p1.deck.first.instanceId, 'p1_d0');
      expect(not.log.any((e) => e.message.contains('revealed PLAIN')), isTrue);
      expect(_use(_state('GAMBLER', deck: 0)).p1.restedEnergy, 1);
    });

    test('a found card comes into play rested, and the rest is arranged', () {
      var next = _use(_state('RECRUITER', onDeck: ['LOOT']));
      expect(
        next.log.any(
          (e) => e.message.contains('revealed LOOT (LOOT), PLAIN (PLAIN), '),
        ),
        isTrue,
      );
      next = _do(
        next,
        const SelectRevealedCardAction(chosenInstanceId: 'p1_loot'),
      );
      final played = next.p1.characters.last;
      expect((played.instanceId, played.rested), ('p1_loot', true));
      next = _do(next, const ArrangeCardsAction(top: ['p1_d1', 'p1_d0']));
      expect(_ids(next.p1.hand), ['p1_d1']);
      expect(next.p1.deck.first.instanceId, 'p1_d0');
    });

    test('a shown card is still moved after another question', () {
      final asked = _use(_state('PROPHET'));
      final done = _do(
        asked,
        const ArrangeCardsAction(top: ['p1_d1', 'p1_d0']),
      );
      expect(_ids(done.p1.hand), ['p1_d0']);
      expect(done.p1.deck.first.instanceId, 'p1_d1');
    });

    test('a shown card that was drawn stays in hand', () {
      final done = _use(_state('DRAWER'));
      expect(_ids(done.p1.hand), ['p1_d0']);
      expect(done.p1.deck.last.instanceId, 'p1_d9');
    });

    test('the rest is arranged after all cards that come into play', () {
      var next = _use(_state('CAPTAIN'));
      next = _do(
        next,
        const SelectRevealedCardAction(chosenInstanceId: 'p1_d1'),
      );
      expect(next.pendingPrompt, isA<SelectFromRevealedPrompt>());
      List<String> toArrange(GameState state) =>
          _ids((state.pendingPrompt! as ArrangeCardsPrompt).cards);
      final one = _do(next, const SelectRevealedCardAction());
      expect(_ids(one.p1.characters), ['captain', 'p1_d1']);
      expect(toArrange(one), ['p1_d0', 'p1_d2', 'p1_d3']);
      final two = _do(
        next,
        const SelectRevealedCardAction(chosenInstanceId: 'p1_d3'),
      );
      expect(_ids(two.p1.characters), containsAll(['p1_d1', 'p1_d3']));
      expect(toArrange(two), ['p1_d0', 'p1_d2']);
    });

    test('making room comes before the rest is arranged', () {
      final state = _state('CAPTAIN');
      final full = state.p1.copyWith(
        characters: [
          ...state.p1.characters,
          for (var i = 0; i < 4; i++)
            CardInstance(instanceId: 'full$i', cardId: 'PLAIN'),
        ],
      );
      var next = _do(
        _use(state.withBoard(.p1, full)),
        const SelectRevealedCardAction(chosenInstanceId: 'p1_d0'),
      );
      if (next.pendingPrompt is SelectFromRevealedPrompt) {
        next = _do(next, const SelectRevealedCardAction());
      }
      expect(next.pendingPrompt, isA<SelectTargetsPrompt>());
      next = _choose(next, ['full0']);
      expect(_ids(next.p1.characters), contains('p1_d0'));
      expect(next.pendingPrompt, isA<ArrangeCardsPrompt>());
      expect(next.p1.deck, hasLength(9));
    });

    test('the solo opponent keeps good cards for itself', () {
      final bot = SoloBot(_catalog);
      GameState play(GameState asked) {
        var state = asked;
        while (state.pendingPrompt != null) {
          state = _do(state, bot.chooseAction(state, .p1));
        }
        return state;
      }

      final scouted = play(_use(_state('SCOUT', onDeck: ['PLAIN', 'GEM'])));
      expect(scouted.p1.hand.single.cardId, 'GEM');
      final state = _state('SPY', life: 2);
      final theirs = state.p2.copyWith(
        life: [
          CardInstance(instanceId: 'gem', cardId: 'GEM'),
          CardInstance(instanceId: 'plain', cardId: 'PLAIN'),
        ],
      );
      final spied = play(_use(state.withBoard(.p2, theirs)));
      expect(_ids(spied.p2.life), ['plain', 'gem']);
      play(_use(_state('SEER')));
      play(_use(_state('RECRUITER', onDeck: ['LOOT'])));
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
    const arranged = ArrangeCardsAction(top: ['a'], bottom: ['b']);
    expect(GameAction.fromJson(arranged.toJson()).toJson(), arranged.toJson());
  });

  test('parts that make no sense are refused', () {
    for (final effect in <Map<String, Object?>>[
      _move(_at('hand'), 'trash', {'faceUp': true}),
      _move(_at('hand'), 'trash', {'orBottom': true}),
      _move(_at('trash'), 'trash', {'chosenBy': 'opponent'}),
      _move({..._at('life'), 'maxCost': 3}, 'hand'),
      _move(_at('deckTop'), 'trash', {'minTargets': 1, 'maxTargets': 2}),
      _move(_at('trash'), 'hand', {'chosenId': 'x'}),
      {'kind': 'turnLife', 'count': 0, 'faceUp': true},
      {'kind': 'turnLife', 'count': 1},
      {'kind': 'mayDo', 'effects': <Object?>[]},
      {'kind': 'arrangeTopDeck', 'count': 0},
      {'kind': 'arrangeTopDeck', 'count': 1, 'owner': 'opponent'},
      {
        'kind': 'revealTopDeck',
        'filter': _at('deckTop'),
        'to': 'deckTopOrBottom',
      },
      {
        'kind': 'searchTopDeck',
        'lookCount': 3,
        'filter': _at('deckTop'),
        'rested': true,
      },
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
