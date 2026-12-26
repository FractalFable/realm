import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

/// An invented game that differs from the built-in one wherever it can: two
/// chances to play cards around a phase only for attacks, a hand limit, no
/// blocks or counters, attackers that can fall, and no Energy on cards.
const _duelRules = '''
{
  "format": 1,
  "id": "lanterns",
  "name": "Lantern Duel",
  "deck": {"minSize": 20, "maxSize": 24, "copies": 5, "empty": "losesOnDraw"},
  "setup": {"hand": 4, "extraForSecond": 1},
  "energy": {"max": 6},
  "board": {"characters": 3, "whenFull": "refuse"},
  "life": {"amount": 3, "lose": "atZero"},
  "combat": {
    "firstTurn": 2,
    "targets": ["leader", "restedCharacters", "activeCharacters"],
    "whenPlayed": true,
    "weakerAttackerFalls": true
  },
  "turn": {
    "start": "dawn",
    "phases": {
      "dawn": {
        "auto": [
          {"do": "readyCards"},
          {"do": "returnEnergy"},
          {"do": "gainEnergy", "count": 1},
          {"do": "draw", "count": 2}
        ],
        "next": "plans"
      },
      "plans": {
        "name": "Plans",
        "actions": ["play", "activate"],
        "next": [
          {"to": "clash", "when": [{"kind": "turn", "min": 2}]},
          {"to": "dusk"}
        ]
      },
      "clash": {"name": "Clash", "actions": ["attack"], "next": "regroup"},
      "regroup": {"actions": ["play"], "next": "dusk"},
      "dusk": {
        "auto": [
          {"do": "trigger", "trigger": "endOfTurn"},
          {"do": "discardDownTo", "count": 5}
        ],
        "next": "finish"
      }
    }
  },
  "attack": {
    "start": "strike",
    "phases": {
      "strike": {
        "auto": [
          {"do": "trigger", "trigger": "whenAttacking"},
          {"do": "dealDamage"}
        ],
        "next": "finish"
      }
    }
  }
}
''';

CardDefinition _unit(String id, int cost, int power, {CardColor? color}) =>
    CardDefinition(
      id: id,
      name: id,
      type: .character,
      colors: {color ?? .red},
      cost: cost,
      power: power,
    );

final _catalog = CardCatalog.fromManifest(
  CardPackManifest(
    packId: 'lanterns',
    name: 'Lanterns',
    version: '1',
    cards: [
      CardDefinition(
        id: 'KEEPER',
        name: 'Keeper',
        type: .leader,
        colors: const {.red},
        power: 3,
        life: 9,
      ),
      _unit('MOTH', 0, 1),
      _unit('SPARK', 1, 3),
      _unit('GLOW', 1, 4, color: .blue),
      _unit('BLAZE', 2, 6),
    ],
  ),
  rules: GameRules.fromJson(jsonDecode(_duelRules)),
);

final _deck = DeckList(
  name: 'Lights',
  leaderId: 'KEEPER',
  mainDeck: const [
    DeckEntry(cardId: 'MOTH', count: 5),
    DeckEntry(cardId: 'SPARK', count: 5),
    DeckEntry(cardId: 'GLOW', count: 5),
    DeckEntry(cardId: 'BLAZE', count: 5),
  ],
);

final _engine = GameEngine(_catalog);

GameState _start([int seed = 1]) => _engine
    .createMatch(matchId: 'm', p1Deck: _deck, p2Deck: _deck, seed: seed)
    .valueOrNull!;

GameState _do(GameState state, GameAction action) {
  final seat = state.pendingPrompt?.player ?? state.activePlayer;
  final result = _engine.applyAction(state, seat, action);
  expect(result, isA<EngineOk<GameState>>(), reason: '$action');
  return result.valueOrNull!;
}

RuleErrorCode? _refusal(GameState state, GameAction action) =>
    switch (_engine.applyAction(state, state.activePlayer, action)) {
      EngineErr(:final error) => error.code,
      EngineOk() => null,
    };

const _pass = EndMainPhaseAction();

CardInstance _card(String id, String cardId, {bool rested = false}) =>
    CardInstance(instanceId: id, cardId: cardId, rested: rested, turnPlayed: 1);

/// [state] with these Characters on both sides.
GameState _with(
  GameState state, {
  List<CardInstance> own = const [],
  List<CardInstance> other = const [],
}) {
  final seat = state.activePlayer;
  return state
      .withBoard(seat, state.boardOf(seat).copyWith(characters: own))
      .withBoard(
        seat.opponent,
        state.boardOf(seat.opponent).copyWith(characters: other),
      );
}

void main() {
  test('decks follow the size, copies, and colors of the rules', () {
    DeckList deck(int moths) => DeckList(
      name: 'd',
      leaderId: 'KEEPER',
      mainDeck: [
        DeckEntry(cardId: 'MOTH', count: moths),
        const DeckEntry(cardId: 'SPARK', count: 5),
        const DeckEntry(cardId: 'GLOW', count: 5),
        const DeckEntry(cardId: 'BLAZE', count: 5),
      ],
    );
    expect(validateDeck(deck(5), _catalog), isEmpty);
    expect(
      validateDeck(deck(4), _catalog).single.message,
      'Main deck has 19 cards (must be 20 to 24).',
    );
    expect(
      validateDeck(deck(6), _catalog).single.code,
      DeckIssueCode.copyLimitExceeded,
    );
  });

  test('a match starts without questions, and the second player gets more', () {
    final state = _start();
    expect(state.pendingPrompt, isNull);
    expect(state.turnNumber, 1);
    final first = state.boardOf(state.activePlayer);
    expect(first.hand, hasLength(4 + 2));
    expect(first.life, hasLength(3));
    expect((first.activeEnergy, first.energyDeck), (1, 5));
    expect(state.boardOf(state.activePlayer.opponent).hand, hasLength(5));
  });

  test('a head start comes on top of what these rules deal', () {
    EngineResult<GameState> start(SeatTerms both) => _engine.createMatch(
      matchId: 'm',
      p1Deck: _deck,
      p2Deck: _deck,
      seed: 1,
      terms: MatchTerms(p1: both, p2: both),
    );
    final state = start(const SeatTerms(extraCards: 2, extraEnergy: 5))
        .valueOrNull!;
    final first = state.boardOf(state.activePlayer);
    expect(first.hand, hasLength(4 + 2 + 2));
    expect((first.activeEnergy, first.energyDeck), (6, 0));
    final second = state.boardOf(state.activePlayer.opponent);
    expect(second.hand, hasLength(5 + 2));
    expect((second.activeEnergy, second.energyDeck), (5, 1));

    // 20 cards are 5 for the hand, 3 Life, and at most 11 more.
    expect(start(const SeatTerms(extraCards: 11)).valueOrNull, isNotNull);
    expect(start(const SeatTerms(extraCards: 12)).valueOrNull, isNull);
    expect(start(const SeatTerms(extraEnergy: 7)).valueOrNull, isNull);
  });

  test('a free deck may be as small as these rules allow, but not as what they '
      'deal', () {
    List<String> issues({
      required int minSize,
      required int cards,
      int life = 3,
    }) {
      final rules = jsonDecode(_duelRules) as Map<String, Object?>
        ..['life'] = {'amount': life, 'lose': 'atZero'};
      (rules['deck']! as Map<String, Object?>)['minSize'] = minSize;
      final deck = DeckList(
        name: 'd',
        leaderId: 'KEEPER',
        mainDeck: [DeckEntry(cardId: 'MOTH', count: cards)],
      );
      final catalog = CardCatalog.fromManifest(
        _catalog.manifest,
        rules: GameRules.fromJson(rules),
      );
      return [
        for (final issue in validateFreeDeck(deck, catalog)) issue.message,
      ];
    }

    expect(issues(minSize: 15, cards: 15), isEmpty);
    expect(issues(minSize: 15, cards: 14), [
      'Main deck has 14 cards (must be at least 15).',
    ]);
    expect(issues(minSize: 24, cards: 20), isEmpty);
    expect(issues(minSize: 24, cards: 20, life: 15), [
      'Main deck has 20 cards, but a player gets 20 before the first turn.',
    ]);
  });

  test('a turn goes through the phases, and each allows only its actions', () {
    var state = _start();
    final leader = state.boardOf(state.activePlayer).leader.instanceId;
    expect(state.turnPoint!.id, 'plans');
    expect(
      _refusal(state, AttachEnergyAction(targetInstanceId: leader)),
      RuleErrorCode.wrongPhase,
    );
    // Turn 1 has no phase for attacks. Its player has 6 cards and keeps 5.
    state = _do(state, _pass);
    expect(state.phase, TurnPhase.end);
    final prompt = state.pendingPrompt! as SelectTargetsPrompt;
    expect((prompt.minTargets, prompt.maxTargets), (1, 1));
    final first = state.activePlayer;
    state = _do(
      state,
      SelectTargetsAction(
        targetInstanceIds: [prompt.candidateInstanceIds.first],
      ),
    );
    expect(state.boardOf(first).hand, hasLength(5));
    expect((state.turnNumber, state.activePlayer), (2, first.opponent));

    state = _do(state, _pass);
    expect(state.turnPoint!.id, 'clash');
    expect(
      _engine.legalActions(state, state.activePlayer),
      everyElement(
        anyOf(isA<DeclareAttackAction>(), isA<EndMainPhaseAction>()),
      ),
    );
    state = _do(state, _pass);
    expect(state.turnPoint!.id, 'regroup');
    expect(
      _engine
          .legalActions(state, state.activePlayer)
          .whereType<DeclareAttackAction>(),
      isEmpty,
    );
  });

  test('an attack has no steps for the defender, and the weaker falls', () {
    var state = _do(_start(), _pass);
    final prompt = state.pendingPrompt! as SelectTargetsPrompt;
    state = _do(
      state,
      SelectTargetsAction(
        targetInstanceIds: [prompt.candidateInstanceIds.first],
      ),
    );
    state = _do(state, _pass);
    final attacker = state.activePlayer;
    final defender = attacker.opponent;
    state = _with(
      state,
      own: [_card('a', 'SPARK'), _card('b', 'GLOW'), _card('c', 'MOTH')],
      other: [_card('x', 'SPARK'), _card('y', 'BLAZE')],
    );
    GameState attack(GameState state, String from, String to) => _do(
      state,
      DeclareAttackAction(attackerInstanceId: from, targetInstanceId: to),
    );
    List<String> characters(GameState state, PlayerSeat seat) => [
      for (final c in state.boardOf(seat).characters) c.instanceId,
    ];

    // The stronger one stays, also against a card that is not rested.
    final won = attack(state, 'b', 'x');
    expect(won.battle, isNull);
    expect(characters(won, attacker), ['a', 'b', 'c']);
    expect(characters(won, defender), ['y']);
    // With the same power, no attack hits, and the attacker falls.
    final tied = attack(state, 'a', 'x');
    expect(characters(tied, attacker), ['b', 'c']);
    expect(characters(tied, defender), ['x', 'y']);
    // Against a Leader it only fails.
    final leader = state.boardOf(defender).leader.instanceId;
    final failed = attack(state, 'c', leader);
    expect(characters(failed, attacker), ['a', 'b', 'c']);
    expect(failed.boardOf(defender).life, hasLength(3));
    final hit = attack(state, 'b', leader);
    expect(hit.boardOf(defender).life, hasLength(2));

    // The last Life ends the match at once.
    final last = state.withBoard(
      defender,
      state
          .boardOf(defender)
          .copyWith(life: [state.boardOf(defender).life.first]),
    );
    final over = attack(last, 'b', leader);
    expect((over.winner, over.endReason), (attacker, EndReason.zeroLifeDamage));
  });

  test('a full board takes no more Characters', () {
    var state = _start();
    final seat = state.activePlayer;
    state = _with(
      state,
      own: [for (final id in 'abc'.split('')) _card(id, 'MOTH')],
    );
    state = state.withBoard(
      seat,
      state.boardOf(seat).copyWith(hand: [_card('h', 'MOTH')]),
    );
    expect(
      _engine.legalActions(state, seat).whereType<PlayCardAction>(),
      isEmpty,
    );
    expect(
      _refusal(
        state,
        const PlayCardAction(
          handInstanceId: 'h',
          trashCharacterInstanceId: 'a',
        ),
      ),
      RuleErrorCode.boardFull,
    );
  });

  test('an empty deck loses only when a card is missing', () {
    var state = _start();
    final next = state.activePlayer.opponent;
    GameState turnWith(int cards) {
      final board = state.boardOf(next);
      return _do(
        state
            .withBoard(next, board.copyWith(deck: board.deck.sublist(0, cards)))
            .withBoard(
              state.activePlayer,
              state.boardOf(state.activePlayer).copyWith(hand: const []),
            ),
        _pass,
      );
    }

    state = _start();
    expect(turnWith(2).isGameOver, isFalse);
    expect(turnWith(1).endReason, EndReason.deckOut);
  });

  test('every bot plays whole matches of it, and all of them end', () {
    for (var seed = 1; seed <= 21; seed++) {
      final bot = SoloBot(
        _catalog,
        difficulty: BotDifficulty.values[seed % BotDifficulty.values.length],
      );
      var state = _start(seed);
      for (var i = 0; i < 600 && !state.isGameOver; i++) {
        final seat = state.pendingPrompt?.player ?? state.activePlayer;
        state = _do(state, bot.chooseAction(state, seat));
        for (final board in [state.p1, state.p2]) {
          expect(board.characters.length, lessThanOrEqualTo(3));
          expect(
            board.deck.length +
                board.hand.length +
                board.life.length +
                board.trash.length +
                board.characters.length,
            20,
          );
        }
      }
      expect(state.isGameOver, isTrue, reason: 'seed $seed');
    }
  });

  test('the bot that looks ahead does so with the rules of the game', () {
    // It holds only a card that it cannot pay, and can win with one attack.
    // The phase for attacks exists only in these rules.
    var state = _do(_start(), _pass);
    final prompt = state.pendingPrompt! as SelectTargetsPrompt;
    state = _do(
      state,
      SelectTargetsAction(
        targetInstanceIds: [prompt.candidateInstanceIds.first],
      ),
    );
    final seat = state.activePlayer;
    final other = state.boardOf(seat.opponent);
    state = _with(state, own: [_card('a', 'BLAZE')]).withBoard(
      seat.opponent,
      other.copyWith(life: [other.life.first], characters: const []),
    );
    final bot = SoloBot(_catalog, difficulty: .tactical);
    for (var i = 0; i < 20 && !state.isGameOver; i++) {
      expect(state.activePlayer, seat, reason: 'ended the turn');
      state = _do(state, bot.chooseAction(state, seat));
    }
    expect(state.winner, seat);
  });

  test('the bot knows that a new Character may attack at once', () {
    var state = _start();
    final seat = state.activePlayer;
    CardInstance rested(String id, String cardId, int turn) => CardInstance(
      instanceId: id,
      cardId: cardId,
      rested: true,
      turnPlayed: turn,
    );
    state =
        _with(
          state,
          own: [rested('old', 'SPARK', 1), rested('new', 'BLAZE', 5)],
        ).copyWith(
          turnNumber: 5,
          pendingPrompt: SelectTargetsPrompt(
            player: seat,
            sourceInstanceId: 'old',
            abilityId: 'ready',
            candidateInstanceIds: const ['old', 'new'],
            minTargets: 0,
            maxTargets: 1,
            pendingEffect: const SetActiveEffect(
              target: TargetFilter(owner: .self, zone: .character),
            ),
          ),
        );
    final choice = SoloBot(_catalog).chooseAction(state, seat);
    expect((choice as SelectTargetsAction).targetInstanceIds, ['new']);
  });

  test('a deck that cannot cover the Life of its Leader is refused', () {
    final json = jsonDecode(_duelRules) as Map<String, Object?>;
    (json['life']! as Map).remove('amount');
    final catalog = CardCatalog.fromManifest(
      CardPackManifest(
        packId: 'p',
        name: 'P',
        version: '1',
        cards: [
          for (final card in _catalog.manifest.cards)
            if (card.type == .leader)
              CardDefinition(
                id: card.id,
                name: card.name,
                type: .leader,
                colors: card.colors,
                power: 3,
                life: 16,
              )
            else
              card,
        ],
      ),
      rules: GameRules.fromJson(json),
    );
    final match = GameEngine(catalog)
        .createMatch(matchId: 'm', p1Deck: _deck, p2Deck: _deck, seed: 1);
    expect(
      match,
      isA<EngineErr<GameState>>().having(
        (e) => e.error.message,
        'message',
        contains('gets 21 before the first turn'),
      ),
    );
  });
}
