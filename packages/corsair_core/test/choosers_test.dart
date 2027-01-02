import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

const _own = {'owner': 'self', 'zone': 'character'};
const _hand = {'owner': 'self', 'zone': 'hand'};
const _theirs = {'owner': 'opponent', 'zone': 'character'};
const _draw = {'kind': 'draw', 'count': 1};

/// A card whose text happens when it is played.
CardDefinition _card(
  String id, {
  String type = 'character',
  List<Map<String, Object?>> effects = const [],
  List<Map<String, Object?>> costs = const [],
}) => CardDefinition.fromJson({
  'id': id,
  'name': id,
  'type': type,
  'colors': const ['red'],
  if (type == 'leader') 'life': 4 else 'cost': 0,
  if (type != 'event') 'power': 4000,
  if (effects.isNotEmpty)
    'abilities': [
      {
        'id': 'a',
        'trigger': 'onPlay',
        'effects': effects,
        if (costs.isNotEmpty) ...{'costs': costs, 'optional': true},
      },
    ],
});

final _cards = [
  _card('LEAD', type: 'leader'),
  _card('PLAIN'),
  _card(
    'MUST',
    type: 'event',
    effects: const [
      {'kind': 'koTarget', 'target': _theirs, 'minTargets': 1},
      _draw,
    ],
  ),
  _card(
    'BOTH',
    type: 'event',
    effects: const [
      {'kind': 'koTarget', 'target': _theirs, 'minTargets': 2, 'maxTargets': 2},
    ],
  ),
  _card(
    'MAY',
    type: 'event',
    effects: const [
      {'kind': 'koTarget', 'target': _theirs},
    ],
  ),
  _card(
    'GIFT',
    type: 'event',
    effects: const [
      {'kind': 'attachEnergy', 'target': _own, 'count': 1, 'minTargets': 1},
    ],
  ),
  _card(
    'THEY',
    type: 'event',
    effects: const [
      {
        'kind': 'moveCards',
        'target': {'owner': 'opponent', 'zone': 'hand'},
        'to': 'trash',
        'minTargets': 1,
        'chosenBy': 'opponent',
      },
    ],
  ),
  _card(
    'PAYER',
    type: 'event',
    effects: const [_draw],
    costs: const [
      {'kind': 'trashFromHand', 'count': 1, 'filter': _hand},
    ],
  ),
  // These say something about the card that paid.
  _card(
    'BACK',
    type: 'event',
    effects: const [
      {
        'kind': 'moveCards',
        'target': {'owner': 'self', 'zone': 'trash', 'paid': true},
        'to': 'deckTop',
        'minTargets': 1,
      },
    ],
    costs: const [
      {'kind': 'trashFromHand', 'count': 1},
    ],
  ),
  _card(
    'MORE',
    type: 'event',
    effects: const [_draw],
    costs: const [
      {'kind': 'trashFromHand', 'count': 1, 'orMore': true},
    ],
  ),
  // The text of these says which card it is.
  _card(
    'SELFBACK',
    effects: const [
      {
        'kind': 'moveCards',
        'target': {'owner': 'self', 'zone': 'trash', 'paid': true},
        'to': 'deckTop',
        'minTargets': 1,
      },
    ],
    costs: const [
      {
        'kind': 'moveCards',
        'target': {..._own, 'onlySelf': true},
        'count': 1,
        'to': 'trash',
      },
    ],
  ),
  _card(
    'SELF',
    effects: const [
      {
        'kind': 'modifyPower',
        'target': {..._own, 'onlySelf': true},
        'delta': 1000,
        'duration': 'thisTurn',
        'minTargets': 1,
      },
    ],
  ),
  _card(
    'SELFPAY',
    effects: const [_draw],
    costs: const [
      {
        'kind': 'moveCards',
        'target': {..._own, 'onlySelf': true},
        'count': 1,
        'to': 'hand',
      },
    ],
  ),
  _card(
    'BOSS',
    type: 'event',
    effects: const [
      {
        'kind': 'modifyPower',
        'target': {'owner': 'self', 'zone': 'leader'},
        'delta': 1000,
        'duration': 'thisTurn',
        'minTargets': 1,
      },
    ],
  ),
  _card(
    'ALL',
    type: 'event',
    effects: const [
      {
        'kind': 'modifyPower',
        'target': _theirs,
        'delta': -1000,
        'duration': 'thisTurn',
        'allTargets': true,
      },
    ],
  ),
  _card(
    'TOP',
    type: 'event',
    effects: const [
      {
        'kind': 'moveCards',
        'target': {'owner': 'self', 'zone': 'life'},
        'to': 'hand',
        'minTargets': 1,
      },
    ],
  ),
];

CardCatalog _catalog({bool takeOnlyTarget = false}) {
  final rules = jsonDecode(builtInRulesJson) as Map<String, Object?>;
  rules['choices'] = {'takeOnlyTarget': takeOnlyTarget};
  return CardCatalog.fromManifest(
    CardPackManifest(packId: 't', name: 'T', version: '1', cards: _cards),
    rules: GameRules.fromJson(rules),
  );
}

CardInstance _one(String cardId, String id) =>
    CardInstance(instanceId: id, cardId: cardId, turnPlayed: 1);

PlayerBoardState _board(
  PlayerSeat seat, {
  List<CardInstance> characters = const [],
  List<CardInstance> hand = const [],
}) => PlayerBoardState(
  seat: seat,
  leader: _one('LEAD', '${seat.name}_leader'),
  characters: characters,
  activeEnergy: 5,
  restedEnergy: 0,
  energyDeck: 5,
  deck: [for (var i = 0; i < 9; i++) _one('PLAIN', '${seat.name}_d$i')],
  hand: hand,
  life: [for (var i = 0; i < 4; i++) _one('PLAIN', '${seat.name}_l$i')],
  trash: const [],
);

/// Player 1 plays [cardId], and says yes if that is asked. Each player has one
/// Character, or [theirs], and one more card in hand.
GameState _play(
  String cardId, {
  Set<PlayerSeat> choosers = const {.p1, .p2},
  bool takeOnlyTarget = false,
  int theirs = 1,
}) {
  final engine = GameEngine(_catalog(takeOnlyTarget: takeOnlyTarget));
  var state = GameState(
    matchId: 'm',
    turnNumber: 5,
    firstPlayer: .p1,
    activePlayer: .p1,
    phase: .main,
    p1: _board(
      .p1,
      characters: [if (!cardId.startsWith('SELF')) _one('PLAIN', 'mine')],
      hand: [_one(cardId, 'played'), _one('PLAIN', 'spare')],
    ),
    p2: _board(
      .p2,
      characters: [for (var i = 0; i < theirs; i++) _one('PLAIN', 'theirs$i')],
      hand: [_one('PLAIN', 'held')],
    ),
    choosers: choosers,
    rngState: 1,
    sequence: 1,
  );
  state = engine
      .applyAction(state, .p1, const PlayCardAction(handInstanceId: 'played'))
      .valueOrNull!;
  if (state.pendingPrompt is ConfirmAbilityPrompt) {
    state = engine
        .applyAction(state, .p1, const ConfirmAbilityAction(use: true))
        .valueOrNull!;
  }
  return state;
}

/// Where all cards and all Energy are.
List<Object> _places(GameState state) => [
  for (final board in [state.p1, state.p2]) ...[
    for (final zone in [board.characters, board.hand, board.trash])
      [for (final card in zone) (card.instanceId, card.attachedEnergy)],
    (board.activeEnergy, board.restedEnergy, board.life.length),
  ],
];

void main() {
  for (final (cardId, chooser, candidate)
      in const <(String, PlayerSeat, String)>[
        ('MUST', .p1, 'theirs0'),
        ('GIFT', .p1, 'mine'),
        ('PAYER', .p1, 'spare'),
        ('BACK', .p1, 'spare'),
        ('MORE', .p1, 'spare'),
        ('THEY', .p2, 'held'),
      ]) {
    test('$cardId: a player chooses the only target, and must', () {
      final state = _play(cardId);
      final prompt = state.pendingPrompt! as SelectTargetsPrompt;
      expect(prompt.player, chooser);
      expect(prompt.candidateInstanceIds, [candidate]);
      expect(prompt.minTargets, 1);
      final engine = GameEngine(_catalog());
      expect(
        engine
            .applyAction(
              state,
              chooser,
              SelectTargetsAction(targetInstanceIds: const []),
            )
            .isOk,
        isFalse,
      );
      final after = engine
          .applyAction(
            state,
            chooser,
            SelectTargetsAction(targetInstanceIds: [candidate]),
          )
          .valueOrNull!;
      expect(after.pendingPrompt, isNull);
      // It ends as it does for those who do not choose.
      final taken = _play(cardId, choosers: {chooser.opponent});
      expect(taken.pendingPrompt, isNull);
      expect(_places(after), _places(taken));
    });
  }

  test('as many as there have to be are chosen too', () {
    final prompt = _play('BOTH', theirs: 2).pendingPrompt!;
    expect((prompt as SelectTargetsPrompt).minTargets, 2);
    expect(_play('BOTH', theirs: 2, choosers: const {}).pendingPrompt, isNull);
  });

  test('whatever the rules say, a player may choose none of "up to one"', () {
    final prompt = _play('MAY', takeOnlyTarget: true).pendingPrompt!;
    expect((prompt as SelectTargetsPrompt).minTargets, 0);
    final taken = _play('MAY', takeOnlyTarget: true, choosers: const {.p2});
    expect(taken.pendingPrompt, isNull);
    expect(taken.p2.characters, isEmpty);
  });

  for (final cardId in ['SELF', 'SELFPAY', 'SELFBACK', 'BOSS', 'ALL', 'TOP']) {
    test('$cardId: nobody chooses what the text names', () {
      expect(_play(cardId).pendingPrompt, isNull);
    });
  }

  test('a bot thinks the same, whoever chooses', () {
    for (final cardId in ['THEY', 'MUST', 'PAYER']) {
      List<double> scores(Set<PlayerSeat> choosers) {
        final state = _play('PLAIN', choosers: choosers);
        final hand = [_one(cardId, 'next'), _one('PLAIN', 'spare')];
        return PlanningBot(_catalog())
            .decide(state.copyWith(p1: state.p1.copyWith(hand: hand)), .p1)
            .scores;
      }

      expect(scores(const {.p2}), scores(const {}));
      expect(scores(const {.p1, .p2}), scores(const {}));
    }
  });

  test('the terms of a match say who chooses, also in a replay', () {
    const terms = MatchTerms(choosers: {.p2});
    expect(MatchTerms.fromJson(terms.toJson()), terms);
    expect(terms, isNot(MatchTerms.standard));
    expect(terms.isFair, isTrue);
    expect(const MatchTerms(freeDecks: true).isFair, isFalse);
    expect(MatchTerms.standard.toJson(), {'oneEnd': true, 'makesRoom': true});
    final deck = buildStarterDeck(.red);
    final started = GameEngine(buildStarterCatalog())
        .createMatch(
          matchId: 'm',
          p1Deck: deck,
          p2Deck: deck,
          seed: 1,
          terms: terms,
        )
        .valueOrNull!;
    expect(started.choosers, {PlayerSeat.p2});
  });
}
