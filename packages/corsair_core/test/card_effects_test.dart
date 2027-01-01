import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

/// A card as a pack writes it.
CardDefinition _card(
  String id, {
  String type = 'character',
  int cost = 2,
  List<String> traits = const [],
  List<String> colors = const ['red'],
  List<Map<String, Object?>> abilities = const [],
}) => CardDefinition.fromJson({
  'id': id,
  'name': id,
  'type': type,
  'colors': colors,
  if (type == 'leader') 'life': 4 else 'cost': cost,
  if (type != 'event' && type != 'stage') 'power': 4000,
  'traits': traits,
  'abilities': abilities,
});

Map<String, Object?> _ability(
  List<Map<String, Object?>> effects, {
  String id = 'a',
  String trigger = 'onPlay',
  List<Map<String, Object?>> costs = const [],
  bool optional = false,
}) => {
  'id': id,
  'trigger': trigger,
  'costs': costs,
  'effects': effects,
  'optional': optional,
};

Map<String, Object?> _at(
  String zone, {
  String owner = 'self',
  Map<String, Object?> more = const {},
}) => {'owner': owner, 'zone': zone, ...more};

final _cards = [
  _card('LEAD', type: 'leader'),
  _card('PLAIN'),
  _card('BIG', cost: 7, traits: const ['Deep Harbor']),
  _card('DOCK', type: 'stage'),
  _card('TRICK', type: 'event'),
  _card(
    'GREETER',
    abilities: [
      _ability(const [
        {'kind': 'draw', 'count': 1},
      ]),
    ],
  ),
  _card(
    'TRADER',
    cost: 0,
    abilities: [
      _ability(
        const [
          {'kind': 'draw', 'count': 2},
        ],
        costs: [
          {
            'kind': 'trashFromHand',
            'count': 1,
            'filter': _at('hand', more: const {'traitContains': 'Harbor'}),
          },
        ],
        optional: true,
      ),
    ],
  ),
  _card(
    'CALLER',
    cost: 0,
    abilities: [
      _ability([
        {
          'kind': 'playCard',
          'target': _at('hand', more: const {'orZone': 'trash', 'maxCost': 7}),
          'rested': true,
          'maxTargets': 2,
        },
        const {'kind': 'setEnergyActive', 'count': 1},
      ]),
    ],
  ),
  _card(
    'SENDER',
    cost: 0,
    abilities: [
      _ability([
        {
          'kind': 'moveCards',
          'target': _at('field', owner: 'opponent'),
          'to': 'deckBottom',
        },
      ]),
    ],
  ),
  _card(
    'TIDE',
    type: 'event',
    cost: 0,
    abilities: [
      _ability([
        {
          'kind': 'conditional',
          'conditions': const [
            {'kind': 'count', 'of': 'life', 'owner': 'self', 'max': 2},
          ],
          'effects': const [
            {'kind': 'draw', 'count': 3},
          ],
          'otherwise': const [
            {'kind': 'draw', 'count': 1},
          ],
        },
      ]),
      _ability(
        const [
          {'kind': 'useAbility', 'trigger': 'onPlay'},
        ],
        id: 'b',
        trigger: 'lifeTrigger',
      ),
    ],
  ),
];

/// The built-in rules, in which the player may always choose none.
CardCatalog _catalog({
  String whenFull = 'replace',
  bool takeOnlyTarget = false,
  List<CardDefinition> more = const [],
}) {
  final rules = jsonDecode(builtInRulesJson) as Map<String, Object?>;
  (rules['board']! as Map)['whenFull'] = whenFull;
  rules['choices'] = {'takeOnlyTarget': takeOnlyTarget};
  return CardCatalog.fromManifest(
    CardPackManifest(
      packId: 'test',
      name: 'Test',
      version: '1',
      cards: [..._cards, ...more],
    ),
    rules: GameRules.fromJson(rules),
  );
}

CardInstance _one(String cardId, {String? id, int energy = 0}) => CardInstance(
  instanceId: id ?? cardId.toLowerCase(),
  cardId: cardId,
  turnPlayed: 1,
  attachedEnergy: energy,
);

PlayerBoardState _board(
  PlayerSeat seat, {
  List<CardInstance> characters = const [],
  List<CardInstance> hand = const [],
  List<CardInstance> trash = const [],
  CardInstance? stage,
  int life = 4,
}) => PlayerBoardState(
  seat: seat,
  leader: CardInstance(instanceId: '${seat.name}_leader', cardId: 'LEAD'),
  characters: characters,
  stage: stage,
  activeEnergy: 2,
  restedEnergy: 3,
  energyDeck: 5 - characters.fold(0, (sum, c) => sum + c.attachedEnergy),
  deck: [for (var i = 0; i < 20; i++) _one('PLAIN', id: '${seat.name}_d$i')],
  hand: hand,
  life: [for (var i = 0; i < life; i++) _one('PLAIN', id: '${seat.name}_l$i')],
  trash: trash,
);

GameState _state(PlayerBoardState p1, [PlayerBoardState? p2]) => GameState(
  matchId: 'm',
  turnNumber: 5,
  firstPlayer: .p1,
  activePlayer: .p1,
  phase: .main,
  p1: p1,
  p2: p2 ?? _board(.p2),
  rngState: 1,
  sequence: 1,
);

List<String> _ids(List<CardInstance> cards) => [
  for (final c in cards) c.instanceId,
];

/// Plays the only card named [cardId] in hand, then answers with [answers].
GameState _play(
  GameState state,
  String cardId, {
  CardCatalog? catalog,
  List<GameAction> answers = const [],
}) {
  final engine = GameEngine(catalog ?? _catalog());
  var next = state;
  for (final action in [
    PlayCardAction(handInstanceId: cardId.toLowerCase()),
    ...answers,
  ]) {
    final result = engine.applyAction(next, .p1, action);
    expect(result.errorOrNull, isNull, reason: '$action');
    next = result.valueOrNull!;
  }
  return next;
}

SelectTargetsAction _pick(List<String> ids) =>
    SelectTargetsAction(targetInstanceIds: ids);

const _yes = ConfirmAbilityAction(use: true);
const _no = ConfirmAbilityAction(use: false);

void main() {
  test('everything survives a round trip through JSON', () {
    for (final card in _cards) {
      expect(
        CardDefinition.fromJson(
          jsonDecode(jsonEncode(card.toJson())) as Map<String, Object?>,
        ).toJson(),
        card.toJson(),
      );
    }
    expect(GameAction.fromJson(_yes.toJson()), isA<ConfirmAbilityAction>());
  });

  group('an optional ability with a cost to choose', () {
    final state = _state(
      _board(
        .p1,
        hand: [
          _one('TRADER'),
          _one('BIG'),
          _one('PLAIN'),
          _one('BIG', id: 'big2'),
        ],
      ),
    );

    test('asks first, then for the cards that fit', () {
      var next = _play(state, 'TRADER');
      expect(next.pendingPrompt, isA<ConfirmAbilityPrompt>());
      expect(next.p1.trash, isEmpty);

      next = _play(state, 'TRADER', answers: [_yes]);
      final prompt = next.pendingPrompt! as SelectTargetsPrompt;
      expect(prompt.candidateInstanceIds, ['big', 'big2']);
      expect((prompt.minTargets, prompt.maxTargets), (1, 1));
      expect(next.p1.hand, hasLength(3), reason: 'draws only once it is paid');

      next = _play(
        state,
        'TRADER',
        answers: [
          _yes,
          _pick(['big2']),
        ],
      );
      expect(_ids(next.p1.trash), ['big2']);
      expect(next.p1.hand, hasLength(4));
      expect(next.pendingPrompt, isNull);
    });

    test('does nothing after a no', () {
      final next = _play(state, 'TRADER', answers: [_no]);
      expect(next.p1.hand, hasLength(3));
      expect(next.p1.trash, isEmpty);
      expect(next.pendingPrompt, isNull);
    });

    test('is not offered when nothing can pay', () {
      final next = _play(
        _state(_board(.p1, hand: [_one('TRADER'), _one('PLAIN')])),
        'TRADER',
      );
      expect(next.pendingPrompt, isNull);
      expect(next.p1.hand, hasLength(1));
    });

    test('neither prompt tells the opponent anything', () {
      for (final next in [
        _play(state, 'TRADER'),
        _play(state, 'TRADER', answers: [_yes]),
      ]) {
        ProjectedPrompt? seenBy(ViewerRole role) => ProjectedGameState.fromJson(
          jsonDecode(jsonEncode(projectGameState(next, role).toJson()))
              as Map<String, Object?>,
        ).pendingPrompt;
        expect(seenBy(.p1), isA<VisiblePrompt>());
        expect(seenBy(.p2), isA<WaitingOnOpponentPrompt>());
        expect(seenBy(.spectator), isA<WaitingOnOpponentPrompt>());
      }
    });

    test('the bot answers both', () {
      final catalog = _catalog();
      final engine = GameEngine(catalog);
      for (final difficulty in BotDifficulty.values) {
        final bot = SoloBot(catalog, difficulty: difficulty);
        var next = _play(state, 'TRADER');
        while (next.pendingPrompt != null) {
          next = engine
              .applyAction(next, .p1, bot.chooseAction(next, .p1))
              .valueOrNull!;
        }
        // The novice picks at random.
        if (difficulty != .novice) {
          expect(next.p1.trash, hasLength(1), reason: difficulty.name);
        }
      }
    });
  });

  group('playing cards by an effect', () {
    test('from two zones, with their own abilities afterwards', () {
      final state = _state(
        _board(
          .p1,
          hand: [_one('CALLER'), _one('GREETER'), _one('TRICK')],
          trash: [_one('BIG'), _one('DOCK')],
          stage: _one('DOCK', id: 'old_dock'),
        ),
      );
      final asked =
          _play(state, 'CALLER').pendingPrompt! as SelectTargetsPrompt;
      expect(asked.candidateInstanceIds, [
        'greeter',
        'big',
        'dock',
      ], reason: 'an Event cannot be put into play');

      final next = _play(
        state,
        'CALLER',
        answers: [
          _pick(['greeter', 'dock']),
        ],
      );
      expect(_ids(next.p1.characters), ['caller', 'greeter']);
      expect(next.p1.characters.last.rested, isTrue);
      expect(next.p1.stage!.instanceId, 'dock');
      expect(_ids(next.p1.trash), ['big', 'old_dock']);
      expect(_ids(next.p1.hand), ['trick', 'p1_d0']);
      expect((next.p1.activeEnergy, next.p1.restedEnergy), (3, 2));
    });

    final full = _state(
      _board(
        .p1,
        characters: [
          for (var i = 0; i < 3; i++) _one('PLAIN', id: 'c$i'),
          _one('PLAIN', id: 'c3', energy: 2),
        ],
        hand: [_one('CALLER'), _one('BIG'), _one('GREETER')],
      ),
    );

    test('makes the player choose who makes room on a full board', () {
      var next = _play(
        full,
        'CALLER',
        answers: [
          _pick(['big', 'greeter']),
        ],
      );
      final prompt = next.pendingPrompt! as SelectTargetsPrompt;
      expect(prompt.candidateInstanceIds, ['c0', 'c1', 'c2', 'c3', 'caller']);
      expect(prompt.minTargets, 1);
      next = _play(
        full,
        'CALLER',
        answers: [
          _pick(['big', 'greeter']),
          _pick(['c3']),
          _pick(['c0']),
        ],
      );
      expect(_ids(next.p1.characters), [
        'c1',
        'c2',
        'caller',
        'big',
        'greeter',
      ]);
      expect(_ids(next.p1.trash), ['c3', 'c0']);
      expect(next.p1.totalEnergy, full.p1.totalEnergy);
    });

    test('is not possible on a full board that takes no more', () {
      final next = _play(full, 'CALLER', catalog: _catalog(whenFull: 'refuse'));
      expect(next.pendingPrompt, isNull);
      expect(next.p1.characters, hasLength(5));
    });
  });

  group('up to one', () {
    final state = _state(
      _board(.p1, hand: [_one('SENDER')]),
      _board(.p2, characters: [_one('PLAIN', id: 'target', energy: 2)]),
    );

    test('lets the player choose none, and returns Energy', () {
      final prompt =
          _play(state, 'SENDER').pendingPrompt! as SelectTargetsPrompt;
      expect(prompt.candidateInstanceIds, ['target'], reason: 'no Leader');
      final kept = _play(state, 'SENDER', answers: [_pick([])]);
      expect(kept.p2.characters, hasLength(1));
      final sent = _play(
        state,
        'SENDER',
        answers: [
          _pick(['target']),
        ],
      );
      expect(sent.p2.deck.last.instanceId, 'target');
      expect(sent.p2.deck.last.attachedEnergy, 0);
      expect(sent.p2.totalEnergy, state.p2.totalEnergy);
    });

    test('takes the only one if the rules say so', () {
      final next = _play(
        state,
        'SENDER',
        catalog: _catalog(takeOnlyTarget: true),
      );
      expect(next.pendingPrompt, isNull);
      expect(next.p2.characters, isEmpty);
    });
  });

  test('a condition inside an ability picks the branch', () {
    for (final (life, drawn) in [(4, 1), (2, 3)]) {
      final next = _play(
        _state(_board(.p1, hand: [_one('TIDE')], life: life)),
        'TIDE',
      );
      expect(next.p1.hand, hasLength(drawn));
    }
  });

  test('a life trigger can use the main ability of the same card', () {
    final engine = GameEngine(_catalog());
    var next = _state(
      _board(.p1, characters: [_one('PLAIN', id: 'attacker')]),
      _board(.p2).copyWith(life: [_one('TIDE')]),
    );
    for (final (seat, action) in <(PlayerSeat, GameAction)>[
      (
        .p1,
        const DeclareAttackAction(
          attackerInstanceId: 'p1_leader',
          targetInstanceId: 'p2_leader',
        ),
      ),
      (.p2, const PassCounterStepAction()),
      (.p2, const ResolveLifeTriggerAction(activateTrigger: true)),
    ]) {
      next = engine.applyAction(next, seat, action).valueOrNull!;
    }
    expect(next.p2.hand, hasLength(3));
    expect(_ids(next.p2.trash), ['tide']);
  });

  test('an ability that another one uses asks and is paid like any other', () {
    final trader = _cards.firstWhere((c) => c.id == 'TRADER').abilities.single;
    final caller = CardDefinition(
      id: 'TWICE',
      name: 'TWICE',
      type: .character,
      colors: const {.red},
      cost: 0,
      power: 1000,
      abilities: [
        const CardAbility(
          id: 'first',
          trigger: .onPlay,
          effects: [UseAbilityEffect(.activateMain)],
        ),
        CardAbility(
          id: 'second',
          trigger: .activateMain,
          oncePerTurn: true,
          optional: true,
          costs: trader.costs,
          effects: trader.effects,
        ),
      ],
    );
    final catalog = _catalog(more: [caller]);
    final state = _state(
      _board(.p1, hand: [_one('TWICE'), _one('BIG'), _one('PLAIN')]),
    );
    final next = _play(state, 'TWICE', catalog: catalog, answers: [_yes]);
    expect(_ids(next.p1.trash), ['big']);
    expect(next.p1.hand, hasLength(3));
    expect(
      GameEngine(catalog)
          .legalActions(next, .p1)
          .whereType<ActivateAbilityAction>(),
      isEmpty,
      reason: 'once per turn',
    );
  });

  group('costs that the player chooses', () {
    CardCatalog withCost(
      Map<String, Object?> cost, {
      bool takeOnlyTarget = false,
    }) => _catalog(
      takeOnlyTarget: takeOnlyTarget,
      more: [
        _card(
          'PAYER',
          cost: 0,
          abilities: [
            _ability(
              const [
                {'kind': 'draw', 'count': 1},
              ],
              costs: [cost],
            ),
          ],
        ),
      ],
    );
    final state = _state(
      _board(
        .p1,
        characters: [_one('PLAIN', id: 'mate', energy: 1)],
        hand: [_one('PAYER'), _one('BIG')],
      ),
    );

    test('Energy goes back from wherever they say, one after the other', () {
      final catalog = withCost(const {
        'kind': 'returnEnergy',
        'amount': 2,
        'choice': true,
      });
      final first =
          _play(state, 'PAYER', catalog: catalog).pendingPrompt!
              as SelectTargetsPrompt;
      expect(first.candidateInstanceIds, [
        ReturnEnergyEffect.rested,
        ReturnEnergyEffect.active,
        'mate',
      ]);
      final next = _play(
        state,
        'PAYER',
        catalog: catalog,
        answers: [
          _pick(['mate']),
          _pick([ReturnEnergyEffect.active]),
        ],
      );
      expect(next.findInPlay('mate')!.$2.attachedEnergy, 0);
      expect((next.p1.activeEnergy, next.p1.restedEnergy), (1, 3));
      expect(next.p1.energyDeck, state.p1.energyDeck + 2);
      expect(next.p1.totalEnergy, state.p1.totalEnergy);
      expect(next.p1.hand, hasLength(2));
    });

    test('attached Energy alone is enough, and needs no choice', () {
      final next = _play(
        state.withBoard(
          .p1,
          state.p1.copyWith(activeEnergy: 0, restedEnergy: 0, energyDeck: 9),
        ),
        'PAYER',
        catalog: withCost(const {
          'kind': 'returnEnergy',
          'amount': 1,
          'choice': true,
        }),
      );
      expect(next.pendingPrompt, isNull);
      expect(next.p1.energyDeck, 10);
      expect(next.p1.hand, hasLength(2));
    });

    test('cards are shown, rested, moved, or K.O.', () {
      final shown = _play(
        state,
        'PAYER',
        catalog: withCost({
          'kind': 'revealFromHand',
          'filter': _at('hand', more: const {'minCost': 5}),
          'count': 1,
        }),
      );
      expect(
        shown.log.map((e) => e.message),
        contains('P1 revealed BIG (BIG).'),
      );
      expect(shown.p1.hand, hasLength(2));

      GameState paid(String kind, [Map<String, Object?> more = const {}]) =>
          _play(
            state,
            'PAYER',
            catalog: withCost({
              'kind': kind,
              'target': _at(
                'character',
                more: const {'mustBeActive': true, 'excludeSelf': true},
              ),
              'count': 1,
              ...more,
            }),
          );
      expect(paid('restCards').findInPlay('mate')!.$2.rested, isTrue);
      expect(_ids(paid('koCards').p1.trash), ['mate']);
      expect(
        paid('moveCards', const {'to': 'hand'}).p1.hand.map((c) => c.cardId),
        ['BIG', 'PLAIN', 'PLAIN'],
      );
    });

    test('nothing happens without enough cards', () {
      final next = _play(
        state,
        'PAYER',
        catalog: withCost({
          'kind': 'koCards',
          'target': _at('character'),
          'count': 3,
        }),
      );
      expect(next.pendingPrompt, isNull);
      expect(next.p1.hand, hasLength(1));
    });

    test('the card itself cannot pay twice', () {
      final engine = GameEngine(
        _catalog(
          more: [
            for (final (id, self, kind) in [
              ('RESTER', 'restSelf', 'restCards'),
              ('LEAVER', 'trashSelf', 'koCards'),
            ])
              _card(
                id,
                abilities: [
                  _ability(
                    const [
                      {'kind': 'draw', 'count': 1},
                    ],
                    trigger: 'activateMain',
                    costs: [
                      {'kind': self},
                      {
                        'kind': kind,
                        'target': _at(
                          'character',
                          more: const {'mustBeActive': true},
                        ),
                        'count': 1,
                      },
                    ],
                  ),
                ],
              ),
          ],
        ),
      );
      for (final id in ['RESTER', 'LEAVER']) {
        for (final alone in [true, false]) {
          expect(
            engine
                .legalActions(
                  _state(
                    _board(
                      .p1,
                      characters: [_one(id), if (!alone) _one('PLAIN')],
                    ),
                  ),
                  .p1,
                )
                .whereType<ActivateAbilityAction>(),
            hasLength(alone ? 0 : 1),
          );
        }
      }
    });

    test('what is paid first does not change what fits', () {
      final catalog = _catalog(
        more: [
          _card(
            'CROWD',
            abilities: [
              {
                'id': 'strong',
                'trigger': 'continuous',
                'conditions': const [
                  {'kind': 'count', 'of': 'characters', 'min': 3},
                ],
                'effects': [
                  {
                    'kind': 'modifyPower',
                    'target': _at('character'),
                    'delta': 1000,
                  },
                ],
              },
            ],
          ),
          _card(
            'LEAVER',
            abilities: [
              _ability(
                const [
                  {'kind': 'draw', 'count': 1},
                ],
                trigger: 'activateMain',
                costs: [
                  const {'kind': 'trashSelf'},
                  {
                    'kind': 'koCards',
                    'target': _at('character', more: const {'minPower': 5000}),
                    'count': 1,
                  },
                ],
              ),
            ],
          ),
        ],
      );
      final next = GameEngine(catalog)
          .applyAction(
            _state(
              _board(
                .p1,
                characters: [_one('LEAVER'), _one('CROWD'), _one('PLAIN')],
              ),
            ),
            .p1,
            const ActivateAbilityAction(
              sourceInstanceId: 'leaver',
              abilityId: 'a',
            ),
          )
          .valueOrNull!;
      final prompt = next.pendingPrompt! as SelectTargetsPrompt;
      expect(prompt.candidateInstanceIds, ['crowd', 'plain']);
      expect(next.p1.hand, isEmpty);
    });

    test('a K.O. is paid even if paying the rest would prevent it', () {
      final catalog = _catalog(
        more: [
          _card(
            'SHELTER',
            abilities: [
              {
                'id': 'safe',
                'trigger': 'continuous',
                'conditions': const [
                  {'kind': 'count', 'of': 'hand', 'max': 1},
                ],
                'effects': [
                  {
                    'kind': 'grantKeyword',
                    'target': _at('character'),
                    'keyword': 'steadfast',
                  },
                ],
              },
              _ability(
                const [
                  {'kind': 'draw', 'count': 1},
                ],
                trigger: 'activateMain',
                costs: [
                  const {'kind': 'trashFromHand', 'count': 1},
                  {'kind': 'koCards', 'target': _at('character'), 'count': 1},
                ],
              ),
            ],
          ),
        ],
      );
      final engine = GameEngine(catalog);
      var next = _state(
        _board(
          .p1,
          characters: [
            _one('SHELTER'),
            _one('PLAIN', id: 'mate'),
          ],
          hand: [_one('BIG'), _one('TRICK')],
        ),
      );
      for (final action in <GameAction>[
        const ActivateAbilityAction(
          sourceInstanceId: 'shelter',
          abilityId: 'a',
        ),
        _pick(['big']),
        _pick(['mate']),
      ]) {
        next = engine.applyAction(next, .p1, action).valueOrNull!;
      }
      expect(_ids(next.p1.trash), ['big', 'mate']);
      expect(next.p1.hand, hasLength(2));
    });

    test('a K.O. does not offer the Leader', () {
      final prompt =
          _play(
                state,
                'PAYER',
                catalog: withCost({
                  'kind': 'koCards',
                  'target': _at('leaderOrCharacter'),
                  'count': 1,
                }),
              ).pendingPrompt!
              as SelectTargetsPrompt;
      expect(prompt.candidateInstanceIds, ['mate', 'payer']);
    });

    test('two that could take the same cards are refused', () {
      for (final other in [
        {'kind': 'trashFromHand', 'count': 1},
        {
          'kind': 'moveCards',
          'target': _at('field'),
          'to': 'trash',
          'count': 1,
        },
        {'kind': 'restCards', 'target': _at('trash'), 'count': 1},
        {'kind': 'moveCards', 'target': _at('trash'), 'to': 'hand', 'count': 1},
      ]) {
        expect(
          () => _card(
            'BAD',
            abilities: [
              _ability(
                const [
                  {'kind': 'draw', 'count': 1},
                ],
                costs: [
                  {'kind': 'revealFromHand', 'filter': _at('hand'), 'count': 1},
                  {'kind': 'koCards', 'target': _at('character'), 'count': 1},
                  other,
                ],
              ),
            ],
          ),
          throwsArgumentError,
        );
      }
    });
  });

  group('searching', () {
    CardDefinition seeker(Map<String, Object?> how) => _card(
      'SEEKER',
      cost: 0,
      abilities: [
        _ability([
          {
            'kind': 'searchTopDeck',
            'lookCount': 4,
            'filter': _at('deckTop'),
            ...how,
          },
        ]),
      ],
    );

    GameState search(
      Map<String, Object?> how,
      List<String> picks, {
      List<CardInstance> characters = const [],
      String whenFull = 'replace',
      bool atOnce = false,
    }) => _play(
      _state(
        _board(.p1, hand: [_one('SEEKER')], characters: characters).copyWith(
          deck: [
            for (final (i, id) in [
              'GREETER',
              'PLAIN',
              'BIG',
              'TRICK',
              'DOCK',
            ].indexed)
              _one(id, id: 'top$i'),
          ],
        ),
      ),
      'SEEKER',
      catalog: _catalog(whenFull: whenFull, more: [seeker(how)]),
      answers: atOnce
          ? [SelectRevealedCardsAction(chosenInstanceIds: picks)]
          : [
              for (final id in picks)
                SelectRevealedCardAction(chosenInstanceId: id),
            ],
    );

    test('can take more than one, and trash the others', () {
      const how = {'maxPicks': 2, 'rest': 'trash'};
      final asked =
          search(how, ['top0']).pendingPrompt! as SelectFromRevealedPrompt;
      expect(asked.eligibleInstanceIds, ['top1', 'top2', 'top3']);
      expect(asked.picksLeft, 1);
      final next = search(how, ['top0', 'top2']);
      expect(_ids(next.p1.hand), ['top0', 'top2']);
      expect(_ids(next.p1.trash), ['top1', 'top3']);
      expect(_ids(next.p1.deck), ['top4']);
    });

    test('takes several at once as one after the other', () {
      const picks = ['top2', 'top0'];
      for (final how in const <Map<String, Object?>>[
        {},
        {'rest': 'trash'},
        {'to': 'lifeTop'},
        {'to': 'trash'},
        {'to': 'play'},
        {'to': 'play', 'rest': 'deckTop'},
      ]) {
        final each = {...how, 'maxPicks': 2};
        final one = search(each, picks);
        final all = search(each, picks, atOnce: true);
        Object? shape(GameState state) => [
          for (final cards in [
            state.p1.hand,
            state.p1.deck,
            state.p1.life,
            state.p1.trash,
            state.p1.characters,
          ])
            _ids(cards),
          state.pendingPrompt?.toJson(),
        ].toString();
        expect(shape(all), shape(one), reason: '$how');
        expect(all.sequence, one.sequence - 1, reason: '$how');
        // One line says all of it.
        final lines = all.log.where((e) => e.type == 'searchResolved');
        expect(lines, hasLength(1), reason: '$how');
      }
      // Fewer than it may, without another question.
      final less = search(const {'maxPicks': 3}, ['top1'], atOnce: true);
      expect(less.pendingPrompt, isNull);
      expect(_ids(less.p1.hand), ['top1']);
      final none = search(const {'maxPicks': 3}, [], atOnce: true);
      expect(none.pendingPrompt, isNull);
      expect(_ids(none.p1.hand), isEmpty);
    });

    test('says and shows all that it takes at once', () {
      final shown = search(
        {
          'maxPicks': 2,
          'filter': _at('deckTop', more: const {'maxCost': 9}),
        },
        ['top0', 'top1'],
        atOnce: true,
      ).log.lastWhere((e) => e.type == 'searchResolved');
      expect(shown.revealedCardIds, ['GREETER', 'PLAIN']);
      expect(
        shown.seenBy(.p2)!.message,
        'P1 revealed GREETER (GREETER) and PLAIN (PLAIN) and added them to '
        'hand, and put 2 cards at the bottom of the deck.',
      );
      final secret = search(
        const {'maxPicks': 2},
        ['top0', 'top1'],
        atOnce: true,
      ).log.lastWhere((e) => e.type == 'searchResolved');
      expect(secret.revealedCardIds, isEmpty);
      expect(
        secret.seenBy(.p2)!.message,
        'P1 added 2 cards to hand, and put 2 cards at the bottom of the deck.',
      );
      expect(secret.seenBy(.p1)!.message, contains('PLAIN (PLAIN)'));
    });

    test('the answer of a bot can be told as one', () {
      const how = {'maxPicks': 2};
      final catalog = _catalog(more: [seeker(how)]);
      final engine = GameEngine(catalog);
      final asked = search(how, []);
      GameAction whole(List<String?> picks) => engine.wholeSearch(
        asked,
        .p1,
        SelectRevealedCardAction(chosenInstanceId: picks.first),
        (_) => SelectRevealedCardAction(chosenInstanceId: picks[1]),
      );
      List<String> taken(GameAction action) => (GameAction.fromJson(
        action.toJson(),
      ) as SelectRevealedCardsAction).chosenInstanceIds;
      expect(taken(whole(['top2', 'top0'])), ['top2', 'top0']);
      expect(taken(whole(['top2', null])), ['top2']);
      expect(whole([null]), isA<SelectRevealedCardAction>());
      // Nothing changes where only one can be taken.
      const one = SelectRevealedCardAction(chosenInstanceId: 'top0');
      expect(
        engine.wholeSearch(search(const {}, []), .p1, one, (_) => one),
        same(one),
      );

      // The coach has ideas about all that the player takes at once.
      final advice = MatchCoach(catalog).advise(asked, .p1)!;
      expect([
        for (final idea in advice.ideas) idea.action,
      ], contains(isA<SelectRevealedCardsAction>()));
      for (final idea in advice.ideas) {
        final json = idea.toJson();
        expect(CoachIdea.fromJson(json), idea);
        // An older app reads this, and has to know the kind.
        expect((json['action']! as Map)['kind'], 'selectRevealed');
        expect(
          engine.applyAction(asked, .p1, idea.action).valueOrNull,
          isNotNull,
        );
      }
    });

    test('refuses cards that cannot be taken together', () {
      void refused(
        Map<String, Object?> how,
        List<String> picks, {
        int characters = 0,
        int most = 2,
      }) {
        final catalog = _catalog(whenFull: 'refuse');
        final asked = search(
          how,
          [],
          whenFull: 'refuse',
          characters: [
            for (var i = 0; i < characters; i++) _one('PLAIN', id: 'c$i'),
          ],
        );
        final prompt = asked.pendingPrompt! as SelectFromRevealedPrompt;
        final action = SelectRevealedCardsAction(chosenInstanceIds: picks);
        expect(
          GameEngine(catalog).applyAction(asked, .p1, action),
          isA<EngineErr<GameState>>(),
          reason: '$picks',
        );
        // A client that got the question as text knows it as well.
        final sent = ProjectedPrompt.fromJson(VisiblePrompt(prompt).toJson());
        final known =
            (sent as VisiblePrompt).prompt as SelectFromRevealedPrompt;
        expect(known.takesSeveral, isTrue);
        if (picks.toSet().length == picks.length &&
            picks.length <= prompt.picksLeft) {
          expect(known.fitTogether(picks, catalog), isFalse);
        }
        expect(known.fitTogether([picks.first], catalog), isTrue);
        expect(known.mostTogether(catalog), most);
      }

      refused(const {'maxPicks': 2}, ['top0', 'top0']);
      refused(const {'maxPicks': 2}, ['top0', 'top1', 'top2']);
      refused(
        const {'to': 'play', 'maxPicks': 2},
        ['top0', 'top1'],
        characters: 3,
        most: 1,
      );
    });

    test('shows the card that it takes, if it asks for certain ones', () {
      GameLogEntry entry(Map<String, Object?> how, [String pick = 'top0']) =>
          GameLogEntry.fromJson(
            search(how, [
              pick,
            ]).log.lastWhere((e) => e.type == 'searchResolved').toJson(),
          );
      for (final more in const [
        {'maxCost': 6},
        {
          'cardTypes': ['character'],
        },
      ]) {
        final shown = entry({'filter': _at('deckTop', more: more)});
        expect(shown.revealedCardIds, ['GREETER']);
        expect(shown.seenBy(.p2)!.message, contains('GREETER'));
        expect(shown.seenBy(.p2)!.revealedCardIds, ['GREETER']);
      }
      // One that takes any card has nothing to prove.
      final secret = entry(const {});
      expect(secret.revealedCardIds, isEmpty);
      expect(
        secret.seenBy(.p2)!.message,
        'P1 added a card to hand, and put 3 cards at the bottom of the deck.',
      );
      expect(secret.seenBy(.p1)!.message, contains('GREETER (GREETER)'));
      expect(secret.seenBy(null)!.message, isNot(contains('GREETER')));
      // Whoever has seen all of them has seen this one.
      expect(entry(const {'reveal': true}).revealedCardIds, ['GREETER']);
      // It can be seen on the board.
      expect(entry(const {'to': 'play'}).revealedCardIds, isEmpty);
      expect(entry(const {'to': 'lifeTop'}).revealedCardIds, isEmpty);
    });

    test('shows the rest that goes to the trash', () {
      final next = search(const {'rest': 'trash'}, ['top0']);
      final shown = next.log.lastWhere((e) => e.type == 'cardsWent');
      expect(shown.targetInstanceIds, _ids(next.p1.trash));
      expect(shown.revealedCardIds, [
        for (final card in next.p1.trash) card.cardId,
      ]);
      expect(shown.revealedCardIds, isNotEmpty);
    });

    test('can put a card into play', () {
      final next = search(const {'to': 'play', 'rest': 'deckTop'}, ['top0']);
      expect(_ids(next.p1.characters), ['seeker', 'top0']);
      // The one that came into play draws a card.
      expect(_ids(next.p1.hand), ['top1']);
      expect(_ids(next.p1.deck), ['top2', 'top3', 'top4']);

      final asked =
          search(
                const {'to': 'play'},
                [],
                whenFull: 'refuse',
                characters: [
                  for (var i = 0; i < 4; i++) _one('PLAIN', id: 'c$i'),
                ],
              ).pendingPrompt!
              as SelectFromRevealedPrompt;
      expect(asked.eligibleInstanceIds, isEmpty);
    });

    test('a Stage that comes into play takes no room', () {
      final asked =
          search(
                const {'to': 'play', 'maxPicks': 2, 'lookCount': 5},
                ['top4'],
                whenFull: 'refuse',
                characters: [
                  for (var i = 0; i < 3; i++) _one('PLAIN', id: 'c$i'),
                ],
              ).pendingPrompt!
              as SelectFromRevealedPrompt;
      expect(asked.eligibleInstanceIds, ['top0', 'top1', 'top2']);
    });

    test('does not offer more Characters than there is room for', () {
      final next = search(
        const {'to': 'play', 'maxPicks': 3},
        ['top0'],
        whenFull: 'refuse',
        characters: [for (var i = 0; i < 3; i++) _one('PLAIN', id: 'c$i')],
      );
      expect(next.pendingPrompt, isNull);
      expect(next.p1.characters.last.instanceId, 'top0');
      expect(next.p1.characters, hasLength(5));
    });
  });

  test('filters by printed values, colors, and part of a trait', () {
    final catalog = _catalog();
    final state = _state(_board(.p1, characters: [_one('BIG'), _one('PLAIN')]))
        .copyWith(
          costModifiers: [
            const StatModifier(
              targetInstanceId: 'big',
              delta: -6,
              duration: .thisTurn,
              sourceSeat: .p1,
            ),
          ],
        );
    List<String> found(Map<String, Object?> more) => state.findTargets(
      .p1,
      TargetFilter.fromJson(_at('field', more: more)),
      catalog,
      sourceInstanceId: 'big',
    );
    expect(
      found(const {
        'maxCost': 1,
        'cardTypes': ['character'],
      }),
      ['big'],
    );
    expect(found(const {'maxBaseCost': 6}), ['plain']);
    expect(found(const {'minBaseCost': 6}), ['big']);
    expect(found(const {'traitContains': 'Harbor'}), ['big']);
    expect(found(const {'multicolored': true}), isEmpty);
    expect(found(const {}), ['p1_leader', 'big', 'plain']);
    expect(found(const {'orZone': 'character'}), [
      'p1_leader',
      'big',
      'plain',
    ], reason: 'each card once');
  });

  test('abilities that the engine cannot play are refused', () {
    void refused(Map<String, Object?> effect, {String? trigger}) => expect(
      () => _card(
        'BAD',
        abilities: [
          _ability([effect], trigger: trigger ?? 'onPlay'),
        ],
      ),
      throwsArgumentError,
      reason: '$effect',
    );
    refused({
      'kind': 'moveCards',
      'target': _at('hand', owner: 'opponent'),
      'to': 'trash',
    });
    refused({'kind': 'moveCards', 'target': _at('life'), 'to': 'lifeTop'});
    refused({'kind': 'playCard', 'target': _at('character')});
    refused({
      'kind': 'moveCards',
      'target': _at('trash'),
      'to': 'hand',
      'minTargets': 2,
    });
    refused({'kind': 'koTarget', 'target': _at('field', owner: 'opponent')});
    refused(const {'kind': 'useAbility', 'trigger': 'onPlay'});
    refused(const {'kind': 'useAbility', 'trigger': 'activateMain'});
    refused(const {
      'kind': 'conditional',
      'conditions': <Object?>[],
      'effects': <Object?>[],
    });
  });
}
