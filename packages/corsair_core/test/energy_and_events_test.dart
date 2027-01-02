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

/// Attaches [count] Energy to a Character of [owner].
Map<String, Object?> _attach(
  int count, {
  String owner = 'self',
  String? from,
  Map<String, Object?> more = const {},
}) => {
  'kind': 'attachEnergy',
  'target': _at('leaderOrCharacter', owner),
  'count': count,
  if (owner != 'self') 'owner': owner,
  'from': ?from,
  ...more,
};

final _pack = CardPackManifest.parse(
  jsonEncode({
    'packId': 'test',
    'name': 'Test',
    'version': '1',
    'cards': [
      _card('LEAD', more: {'type': 'leader', 'life': 4, 'cost': null}),
      _card('PLAIN'),
      _card('GIVER', effects: [_attach(3)]),
      _card('SPARK', effects: [_attach(2, from: 'activeEnergy')]),
      _card('LEECH', effects: [_attach(4, owner: 'opponent')]),
      _card(
        'SHARER',
        effects: [_attach(1, owner: 'any', from: 'restedEnergy')],
      ),
      _card(
        'FAREWELL',
        effects: _draw,
        ability: {
          'costs': [
            _attach(
              1,
              from: 'activeEnergy',
              more: {'target': _at('character')},
            ),
            {'kind': 'trashSelf'},
          ],
        },
      ),
      _card(
        'GUARD',
        effects: [
          {
            'kind': 'redirectAttack',
            'target': _at('leaderOrCharacter', 'self', {'minBasePower': 5000}),
            'minTargets': 1,
          },
        ],
        ability: {
          'trigger': 'onOpponentAttack',
          'optional': true,
          'costs': [
            {'kind': 'turnLife', 'count': 1, 'faceUp': true, 'orBottom': true},
          ],
        },
        more: {'power': 9000},
      ),
      _card('MOVER', effects: [_attach(2, from: 'attachedEnergy')]),
      _card(
        'TOLL',
        effects: _draw,
        ability: {
          'costs': [_attach(2, owner: 'opponent', from: 'activeEnergy')],
        },
      ),
      _card(
        'SHIFT',
        effects: _draw,
        ability: {
          'costs': [
            {'kind': 'restEnergy', 'amount': 1},
            _attach(2, from: 'attachedEnergy'),
          ],
        },
      ),
      _card(
        'PUSH',
        effects: _draw,
        ability: {
          'costs': [
            {'kind': 'restEnergy', 'amount': 2},
            _attach(1, from: 'activeEnergy'),
          ],
        },
      ),
      _card(
        'RUFFIAN',
        effects: [
          {
            'kind': 'moveCards',
            'target': _at('hand', 'opponent'),
            'to': 'trash',
            'maxTargets': 2,
            'minTargets': 2,
            'chosenBy': 'chance',
          },
        ],
      ),
      _card(
        'BARD',
        effects: [
          {
            'kind': 'activateEvent',
            'target': _at('hand', 'self', {'maxCost': 3}),
          },
        ],
      ),
      _card(
        'WATCHER',
        effects: _draw,
        ability: {'trigger': 'onEventPlayed', 'watch': _at('trash')},
      ),
      for (final (id, cost) in [('SONG', 3), ('BALLAD', 1), ('OPERA', 4)])
        _card(
          id,
          effects: [
            {'kind': 'draw', 'count': 2},
          ],
          ability: {'trigger': 'onPlay'},
          more: {'type': 'event', 'power': null, 'cost': cost},
        ),
      _card(
        'DODGE',
        effects: _draw,
        ability: {'trigger': 'counter'},
        more: {'type': 'event', 'power': null, 'cost': 1},
      ),
      _card(
        'DIVER',
        effects: _draw,
        ability: {
          'costs': [
            {'kind': 'turnLife', 'count': 1, 'faceUp': true, 'orBottom': true},
          ],
        },
      ),
      _card(
        'DEALER',
        effects: [
          {
            'kind': 'mayDo',
            'effects': [
              {
                'kind': 'moveCards',
                'target': _at('hand'),
                'to': 'trash',
                'minTargets': 1,
              },
              {'kind': 'restEnergyCards', 'owner': 'self', 'count': 1},
            ],
            'ifDone': [
              {'kind': 'draw', 'count': 3},
            ],
          },
        ],
      ),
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
}) {
  PlayerBoardState board(PlayerSeat seat) => PlayerBoardState(
    seat: seat,
    leader: CardInstance(instanceId: '${seat.name}_leader', cardId: 'LEAD'),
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

/// [state] in which the Characters called [ids] are changed by [change].
GameState _changed(
  GameState state,
  Set<String> ids,
  CardInstance Function(CardInstance card) change,
) => PlayerSeat.values.fold(state, (next, seat) {
  final board = next.boardOf(seat);
  return next.withBoard(
    seat,
    board.copyWith(
      characters: [
        for (final c in board.characters)
          if (ids.contains(c.instanceId)) change(c) else c,
      ],
    ),
  );
});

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

/// Active, rested, and attached Energy of [seat], and what is in the deck.
(int, int, int, int) _energyOf(GameState state, PlayerSeat seat) {
  final board = state.boardOf(seat);
  return (
    board.activeEnergy,
    board.restedEnergy,
    [
      board.leader,
      ...board.characters,
    ].fold(0, (sum, card) => sum + card.attachedEnergy),
    board.energyDeck,
  );
}

int _on(GameState state, String id) => state.findInPlay(id)!.$2.attachedEnergy;

GameState _holding(GameState state, Map<String, int> energy) => _changed(
  state,
  energy.keys.toSet(),
  (c) => c.copyWith(attachedEnergy: energy[c.instanceId]),
);

void main() {
  group('attached Energy', () {
    test('comes from rested Energy first, unless the card says so', () {
      final given = _choose(_use(_state(['GIVER']), 'giver'), ['p1_leader']);
      expect(_on(given, 'p1_leader'), 3);
      expect(_energyOf(given, .p1), (2, 0, 3, 5));
      final spark = _choose(_use(_state(['SPARK']), 'spark'), ['spark']);
      expect(_energyOf(spark, .p1), (1, 2, 2, 5));
    });

    test('that of the opponent goes to a card of theirs, active first', () {
      final asked = _use(_state(['LEECH'], theirs: ['PLAIN']), 'leech');
      final prompt = asked.pendingPrompt! as SelectTargetsPrompt;
      expect(prompt.player, PlayerSeat.p1);
      expect(prompt.candidateInstanceIds, ['p2_leader', 'plain']);
      expect(prompt.minTargets, 0);
      final next = _choose(asked, ['plain']);
      expect(_energyOf(next, .p2), (0, 1, 4, 5));
      expect(_energyOf(next, .p1), (3, 2, 0, 5));
      final none = _choose(asked, []);
      expect(_energyOf(none, .p2), (3, 2, 0, 5));
      expect(none.pendingPrompt, isNull);
    });

    test('can go from card to card, one after the other', () {
      final state = _holding(_state(['MOVER', 'PLAIN', 'GIVER']), {
        'plain': 1,
        'giver': 2,
      });
      var next = _choose(_use(state, 'mover'), ['mover']);
      final prompt = next.pendingPrompt! as SelectTargetsPrompt;
      expect(prompt.candidateInstanceIds, ['plain', 'giver']);
      next = _choose(next, ['plain']);
      // Only one card is left that has any.
      expect(next.pendingPrompt, isNull);
      expect(
        [
          for (final id in ['mover', 'plain', 'giver']) _on(next, id),
        ],
        [2, 0, 1],
      );
      expect(_energyOf(next, .p1), (3, 2, 3, 5));
      // The player can also stop.
      final stopped = _choose(_choose(_use(state, 'mover'), ['mover']), []);
      expect(stopped.pendingPrompt, isNull);
      expect(_on(stopped, 'mover'), 0);
      // The card that has it all cannot get more.
      final alone = _holding(_state(['MOVER']), {'mover': 2});
      final asked = _use(alone, 'mover');
      // One card and one place that gives: nobody is asked.
      expect(asked.pendingPrompt, isNull);
      expect(_on(asked, 'p1_leader'), 2);
      expect(_use(_state(['MOVER']), 'mover').pendingPrompt, isNull);
    });

    test('can be a cost, which is paid in full or not at all', () {
      final state = _state(['TOLL'], theirs: ['PLAIN']);
      final asked = _use(state, 'toll');
      expect((asked.pendingPrompt! as SelectTargetsPrompt).minTargets, 1);
      final paid = _choose(asked, ['p2_leader']);
      expect(_energyOf(paid, .p2), (1, 2, 2, 5));
      expect(paid.p1.hand, hasLength(1));
      final poor = state.withBoard(
        .p2,
        state.p2.copyWith(activeEnergy: 1, restedEnergy: 4),
      );
      expect(_canUse(poor, 'toll'), isFalse);
    });

    test('only a card for which there is enough can be chosen to pay', () {
      final state = _holding(_state(['SHIFT', 'PLAIN']), {'plain': 2});
      final asked = _use(state, 'shift');
      expect(
        (asked.pendingPrompt! as SelectTargetsPrompt).candidateInstanceIds,
        ['p1_leader', 'shift'],
      );
      final paid = _choose(asked, ['shift']);
      expect(paid.pendingPrompt, isNull);
      expect(_on(paid, 'shift'), 2);
      expect(paid.p1.hand, hasLength(1));
      final spread = _holding(state, {'plain': 1, 'shift': 1});
      final leader = _use(spread, 'shift');
      // Both go there, so nobody asks from where.
      expect(leader.pendingPrompt, isNull);
      expect(_on(leader, 'p1_leader'), 2);
      expect(_canUse(_holding(state, {'plain': 1}), 'shift'), isFalse);
    });

    test('comes from the player whose card gets it', () {
      final asked = _use(_state(['SHARER'], theirs: ['PLAIN']), 'sharer');
      expect(
        (asked.pendingPrompt! as SelectTargetsPrompt).candidateInstanceIds,
        unorderedEquals(['p1_leader', 'sharer', 'p2_leader', 'plain']),
      );
      final mine = _choose(asked, ['sharer']);
      expect(_energyOf(mine, .p1), (3, 1, 1, 5));
      expect(_energyOf(mine, .p2), (3, 2, 0, 5));
      final theirs = _choose(asked, ['plain']);
      expect(_energyOf(theirs, .p1), (3, 2, 0, 5));
      expect(_energyOf(theirs, .p2), (3, 1, 1, 5));
    });

    test('a card that is trashed to pay cannot get it', () {
      expect(_canUse(_state(['FAREWELL']), 'farewell'), isFalse);
      final paid = _use(_state(['FAREWELL', 'PLAIN']), 'farewell');
      expect(_on(paid, 'plain'), 1);
      expect(paid.p1.trash.single.instanceId, 'farewell');
      expect(paid.p1.hand, hasLength(1));
    });

    test('active Energy cannot pay twice', () {
      GameState having(int active) {
        final state = _state(['PUSH']);
        return state.withBoard(
          .p1,
          state.p1.copyWith(activeEnergy: active, restedEnergy: 5 - active),
        );
      }

      expect(_canUse(having(2), 'push'), isFalse);
      final paid = _choose(_use(having(3), 'push'), ['push']);
      expect(_energyOf(paid, .p1), (0, 4, 1, 5));
    });
  });

  test('cards can be trashed from a hand by chance', () {
    final state = _state(['RUFFIAN'], cards: 5);
    GameState at(int seed) => _use(state.copyWith(rngState: seed), 'ruffian');
    final results = <String>{};
    for (var seed = 1; seed < 12; seed++) {
      final next = at(seed * 7919);
      expect(next.pendingPrompt, isNull);
      expect(next.p2.hand, hasLength(3));
      expect(next.rngState, isNot(seed * 7919));
      results.add([for (final c in next.p2.trash) c.instanceId].join(' '));
    }
    expect(results.length, greaterThan(3));
    expect(at(5).p2.trash, at(5).p2.trash);
    final few = _use(_state(['RUFFIAN'], cards: 1), 'ruffian');
    expect(few.p2.hand, isEmpty);
    expect(few.log.last.message, startsWith('At random, PLAIN (PLAIN) went'));
  });

  test('the log says when chance has picked the cards of a hand', () {
    final before = _state(['RUFFIAN'], cards: 5);
    final after = _use(before, 'ruffian');
    final entry = after.log.singleWhere((e) => e.type == 'cardsWentAtRandom');
    expect(
      entry.message,
      "At random, PLAIN (PLAIN) and PLAIN (PLAIN) went from P2's hand to P2's "
      '${_catalog.words.trash}.',
    );
    expect(entry.actor, PlayerSeat.p2);
    expect(entry.revealedCardIds, ['PLAIN', 'PLAIN']);
    expect(
      entry.targetInstanceIds,
      unorderedEquals([for (final c in after.p2.trash) c.instanceId]),
    );
    expect(after.log.where((e) => e.type == 'cardsWent'), isEmpty);
  });

  test('an Event is used without its cost', () {
    final state = _state(
      ['BARD', 'WATCHER'],
      hand: ['SONG', 'BALLAD', 'OPERA', 'DODGE', 'PLAIN'],
    );
    final broke = state.withBoard(
      .p1,
      state.p1.copyWith(activeEnergy: 0, restedEnergy: 5),
    );
    final asked = _use(broke, 'bard');
    // Not one that is too expensive, or only a counter.
    expect((asked.pendingPrompt! as SelectTargetsPrompt).candidateInstanceIds, [
      'h_song',
      'h_ballad',
    ]);
    expect(
      projectGameState(asked, .p2).pendingPrompt,
      isA<WaitingOnOpponentPrompt>(),
    );
    final next = _choose(asked, ['h_song']);
    expect(next.p1.trash.single.instanceId, 'h_song');
    // Two for the Event, and one for the card that saw it.
    expect(next.p1.hand, hasLength(7));
    expect(next.p1.restedEnergy, 5);
    expect(_choose(asked, []).p1.hand, hasLength(5));
  });

  group('an attack can be turned to another card', () {
    GameState attacked(List<String> theirs) => _do(
      _state(['PLAIN'], theirs: theirs),
      const DeclareAttackAction(
        attackerInstanceId: 'plain',
        targetInstanceId: 'p2_leader',
      ),
    );

    test('also to one that cannot be attacked', () {
      var next = attacked(['GUARD', 'WATCHER']);
      expect(next.p2.characters.first.rested, isFalse);
      next = _do(next, const ConfirmAbilityAction(use: true));
      next = _do(next, const ChooseOptionAction(0));
      // The Leader is the target already, so it is not among the choices.
      if (next.pendingPrompt case SelectTargetsPrompt(
        :final candidateInstanceIds,
      )) {
        expect(candidateInstanceIds, ['guard', 'watcher']);
        next = _choose(next, ['guard']);
      }
      expect(next.battle!.targetInstanceId, 'guard');
      expect(next.log.last.type, isNotEmpty);
      while (next.battle != null) {
        next = _do(
          next,
          _engine
              .legalActions(next, .p2)
              .firstWhere(
                (action) =>
                    action is PassCounterStepAction ||
                    action is DeclareBlockerAction &&
                        action.blockerInstanceId == null,
              ),
        );
      }
      expect(next.p2.life, hasLength(4));
      expect(next.p2.characters, hasLength(2));
    });

    test('by the solo opponent, if that card withstands it', () {
      final bot = SoloBot(_catalog, difficulty: BotDifficulty.values.last);
      var next = attacked(['GUARD', 'WATCHER']);
      while (next.battle?.targetInstanceId == 'p2_leader') {
        next = _do(next, bot.chooseAction(next, .p2));
      }
      expect(next.battle!.targetInstanceId, 'guard');
    });
  });

  test('Life can be turned at either end', () {
    GameState life(List<bool> faceUp) {
      final state = _state(['DIVER']);
      return state.withBoard(
        .p1,
        state.p1.copyWith(
          life: [
            for (final (i, up) in faceUp.indexed)
              state.p1.life[i].copyWith(faceUp: up),
          ],
        ),
      );
    }

    final asked = _use(life([false, false, false]), 'diver');
    expect((asked.pendingPrompt! as ChooseOptionPrompt).labels, [
      'Top of Life',
      'Bottom of Life',
    ]);
    expect(
      [
        for (final option
            in (asked.pendingPrompt! as ChooseOptionPrompt).options)
          option.single.toJson()['fromBottom'],
      ],
      [null, true],
    );
    expect(_do(asked, const ChooseOptionAction(1)).p1.lifeFaceUp, [
      false,
      false,
      true,
    ]);
    final only = _use(life([true, false, false]), 'diver');
    expect(only.p1.lifeFaceUp, [true, false, true]);
    expect(only.p1.hand, hasLength(1));
    expect(_canUse(life([true, false, true]), 'diver'), isFalse);
    expect(_use(life([false]), 'diver').p1.lifeFaceUp, [true]);
  });

  test('"if you do" can follow two things that do not get in the way', () {
    final asked = _use(_state(['DEALER'], cards: 2), 'dealer');
    final next = _choose(_do(asked, const ChooseOptionAction(0)), ['p1_h0']);
    expect(_energyOf(next, .p1), (2, 3, 0, 5));
    expect(next.p1.hand, hasLength(4));
    // Without a card to trash, nobody is asked.
    expect(_use(_state(['DEALER']), 'dealer').pendingPrompt, isNull);
  });

  for (final (mine, theirs) in [
    (
      ['GIVER', 'LEECH', 'MOVER', 'TOLL', 'SHIFT'],
      ['RUFFIAN', 'DIVER', 'GUARD'],
    ),
    (
      ['BARD', 'DEALER', 'WATCHER', 'PUSH', 'RUFFIAN'],
      ['SPARK', 'LEECH', 'SHARER'],
    ),
  ]) {
    for (final difficulty in BotDifficulty.values) {
      test('the ${difficulty.name} solo opponent plays with $mine', () {
        final bot = SoloBot(_catalog, difficulty: difficulty);
        var state = _state(
          mine,
          theirs: theirs,
          hand: ['SONG', 'OPERA'],
          cards: 3,
        );
        for (var i = 0; i < 80 && !state.isGameOver; i++) {
          final seat = PlayerSeat.values.firstWhere(
            (seat) => _engine.legalActions(state, seat).isNotEmpty,
          );
          state = _do(state, bot.chooseAction(state, seat));
          for (final seat in PlayerSeat.values) {
            final (active, rested, attached, deck) = _energyOf(state, seat);
            expect(active + rested + attached + deck, 10);
          }
        }
        expect(state.isGameOver || state.turnNumber > 5, isTrue);
      });
    }
  }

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
      List<Map<String, Object?>> effects, [
      List<Map<String, Object?>> costs = const [],
    ]) => expect(
      () => CardDefinition.fromJson(
        _card(
          'BAD',
          effects: effects,
          ability: {if (costs.isNotEmpty) 'costs': costs},
        ),
      ),
      throwsArgumentError,
      reason: '$effects $costs',
    );
    refuses([_attach(0)]);
    refuses([_attach(1, from: 'hand')]);
    refuses([
      _attach(1, more: {'owner': 'opponent'}),
    ]);
    refuses([
      _attach(1, more: {'target': _at('field')}),
    ]);
    refuses([
      _attach(1, more: {'targetId': 'plain'}),
    ]);
    for (final other in [
      {'kind': 'returnEnergy', 'amount': 1},
      {'kind': 'koCards', 'target': _at('character'), 'count': 1},
      _attach(1),
    ]) {
      refuses(_draw, [_attach(1), other]);
    }
    refuses(_draw, [_attach(1, owner: 'any')]);
    refuses(_draw, [
      {'kind': 'restSelf'},
      _attach(
        1,
        more: {
          'target': _at('character', 'self', {'mustBeActive': true}),
        },
      ),
    ]);
    refuses(_draw, [
      {'kind': 'moveCards', 'target': _at('hand'), 'to': 'lifeTop'},
      {'kind': 'turnLife', 'count': 1, 'faceUp': false, 'orBottom': true},
    ]);
    refuses([
      {'kind': 'turnLife', 'count': 1, 'faceUp': true, 'fromBottom': true},
    ]);
    for (final (first, second) in [
      (
        {
          'kind': 'moveCards',
          'target': _at('character'),
          'to': 'hand',
          'minTargets': 1,
        },
        _attach(1, more: {'minTargets': 1}),
      ),
      (
        {'kind': 'recoverLife', 'count': 1},
        {'kind': 'turnLife', 'count': 1, 'faceUp': false},
      ),
    ]) {
      refuses([
        {
          'kind': 'mayDo',
          'effects': [first, second],
          'ifDone': _draw,
        },
      ]);
    }
    refuses(_draw, [
      _attach(1, from: 'attachedEnergy'),
      {'kind': 'trashSelf'},
    ]);
    refuses([
      {'kind': 'redirectAttack', 'target': _at('character', 'opponent')},
    ]);
    refuses([
      {'kind': 'activateEvent', 'target': _at('life')},
    ]);
    refuses([
      {'kind': 'activateEvent', 'target': _at('hand', 'opponent')},
    ]);
    Map<String, Object?> chance(Map<String, Object?> more) => {
      'kind': 'moveCards',
      'target': _at('hand', 'opponent'),
      'to': 'trash',
      'chosenBy': 'chance',
      ...more,
    };
    refuses([
      chance({
        'target': _at('hand', 'opponent', {'maxCost': 1}),
      }),
    ]);
    refuses([
      chance({'target': _at('character', 'opponent')}),
    ]);
    refuses([
      chance({'to': 'deckTopOrBottom'}),
    ]);
    refuses([
      {'kind': 'turnLife', 'all': true, 'faceUp': true, 'orBottom': true},
    ]);
    // Both need cards from the hand.
    final discard = {
      'kind': 'moveCards',
      'target': _at('hand'),
      'to': 'trash',
      'minTargets': 1,
    };
    refuses([
      {
        'kind': 'mayDo',
        'effects': [discard, discard],
        'ifDone': _draw,
      },
    ]);
    refuses([
      {
        'kind': 'mayDo',
        'effects': [_attach(1)],
        'ifDone': _draw,
      },
    ]);
  });
}
