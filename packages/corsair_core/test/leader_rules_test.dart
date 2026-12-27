import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

Map<String, Object?> _leader(String id, List<Map<String, Object?>> rules) => {
  'id': id,
  'name': id,
  'type': 'leader',
  'colors': ['red'],
  'power': 5000,
  'life': 4,
  if (rules.isNotEmpty)
    'abilities': [
      {'id': 'rules', 'trigger': 'continuous', 'effects': rules},
    ],
};

Map<String, Object?> _card(
  String id, {
  String type = 'character',
  int cost = 1,
  List<String> traits = const [],
  List<Map<String, Object?>> abilities = const [],
}) => {
  'id': id,
  'name': id,
  'type': type,
  'colors': ['red'],
  'cost': cost,
  if (type == 'character') 'power': 3000,
  'traits': traits,
  if (abilities.isNotEmpty) 'abilities': abilities,
};

Map<String, Object?> _limit(
  Map<String, Object?> filter, {
  bool without = false,
}) => {
  'kind': 'deckLimit',
  'filter': {'owner': 'self', 'zone': 'deckTop', ...filter},
  if (without) 'without': true,
};

final _catalog = CardCatalog.fromManifest(
  CardPackManifest.fromJson({
    'packId': 'test',
    'name': 'Test',
    'version': '1',
    'cards': [
      _leader('FREE', const []),
      _leader('PURIST', [
        _limit({'requiredTrait': 'Mill'}),
      ]),
      _leader('THRIFTY', [
        _limit({'minBaseCost': 5}, without: true),
        _limit({
          'cardTypes': ['event'],
          'minBaseCost': 2,
        }, without: true),
      ]),
      _leader('SPARSE', [
        {'kind': 'energyDeck', 'size': 6},
      ]),
      _leader('DIGGER', [
        {'kind': 'emptyDeck', 'rule': 'wins'},
      ]),
      _leader('LATE', [
        {'kind': 'emptyDeck', 'rule': 'losesAtEndOfTurn'},
      ]),
      for (var i = 0; i < 13; i++) _card('MILL$i', traits: ['Mill']),
      for (var i = 0; i < 13; i++) _card('PLAIN$i'),
      _card('GIANT', cost: 5),
      _card(
        'TALE',
        type: 'event',
        cost: 2,
        abilities: [
          {
            'id': 'a',
            'trigger': 'onPlay',
            'effects': [
              {'kind': 'draw', 'count': 1},
            ],
          },
        ],
      ),
    ],
  }),
);
final _engine = GameEngine(_catalog);

DeckList _deck(String leader, String card, {String? odd}) => DeckList(
  name: leader,
  leaderId: leader,
  mainDeck: [
    for (var i = 0; i < 12; i++) DeckEntry(cardId: '$card$i', count: 4),
    if (odd == null)
      DeckEntry(cardId: '${card}12', count: 2)
    else
      DeckEntry(cardId: odd, count: 2),
  ],
);

List<DeckIssueCode> _issues(DeckList deck) => [
  for (final issue in validateDeck(deck, _catalog)) issue.code,
];

/// The main phase of the first player's turn 3, with [left] cards in the deck.
GameState _late(String leader, {required int left}) {
  var state = _engine
      .createMatch(
        matchId: 'm',
        p1Deck: _deck(leader, 'PLAIN'),
        p2Deck: _deck('FREE', 'PLAIN'),
        seed: 1,
      )
      .valueOrNull!;
  while (state.turnNumber < 3) {
    final seat = state.pendingPrompt?.player ?? state.activePlayer;
    final action = switch (state.pendingPrompt) {
      ChooseTurnOrderPrompt() => ChooseTurnOrderAction(goFirst: seat == .p1),
      MulliganPrompt() => const MulliganAction(keepHand: true),
      _ => const EndMainPhaseAction(),
    };
    state = _engine.applyAction(state, seat, action).valueOrNull!;
  }
  return state.withBoard(
    .p1,
    state.p1.copyWith(
      deck: state.p1.deck.take(left).toList(),
      hand: [CardInstance(instanceId: 'tale', cardId: 'TALE')],
    ),
  );
}

GameState _do(GameState state, GameAction action) =>
    _engine.applyAction(state, state.activePlayer, action).valueOrNull!;

void main() {
  test('a Leader can allow only some cards in its deck', () {
    expect(_issues(_deck('PURIST', 'MILL')), isEmpty);
    expect(_issues(_deck('FREE', 'PLAIN', odd: 'GIANT')), isEmpty);
    expect(_issues(_deck('PURIST', 'MILL', odd: 'GIANT')), [
      DeckIssueCode.notAllowedByLeader,
    ]);
    for (final odd in ['GIANT', 'TALE']) {
      expect(_issues(_deck('THRIFTY', 'PLAIN', odd: odd)), [
        DeckIssueCode.notAllowedByLeader,
      ]);
    }
    final forged = DeckForge(_catalog)
        .build(name: 'Forged', leader: _catalog.require('PURIST'), seed: 1);
    expect(
      forged.mainDeck.map((e) => e.cardId),
      everyElement(startsWith('MILL')),
    );
    expect(_issues(forged), isEmpty);
  });

  test('a Leader can have fewer Energy cards', () {
    final state = _late('SPARSE', left: 10);
    expect(state.p1.totalEnergy, 6);
    expect(state.p2.totalEnergy, 10);
  });

  group('an empty deck', () {
    const play = PlayCardAction(handInstanceId: 'tale');

    test('loses at once by the rules of the game', () {
      final next = _do(_late('FREE', left: 1), play);
      expect((next.winner, next.endReason), (PlayerSeat.p2, EndReason.deckOut));
    });

    test('wins with a Leader that says so', () {
      final next = _do(_late('DIGGER', left: 1), play);
      expect((next.winner, next.endReason), (PlayerSeat.p1, EndReason.deckOut));
    });

    test('loses only at the end of the turn with another one', () {
      final next = _do(_late('LATE', left: 1), play);
      expect(next.isGameOver, isFalse);
      expect(
        _do(
          next.withBoard(
            .p1,
            next.p1.copyWith(deck: next.p1.hand, hand: const []),
          ),
          const EndMainPhaseAction(),
        ).isGameOver,
        isFalse,
      );
      final over = _do(next, const EndMainPhaseAction());
      expect((over.winner, over.endReason), (PlayerSeat.p2, EndReason.deckOut));
    });
  });

  test('the rules survive a round trip through JSON', () {
    for (final card in _catalog.byId.values) {
      expect(
        CardDefinition.fromJson(
          jsonDecode(jsonEncode(card.toJson())) as Map<String, Object?>,
        ).toJson(),
        card.toJson(),
      );
    }
  });

  test('rules that make no sense are refused', () {
    for (final rule in [
      _limit({'maxPower': 3000}),
      _limit({'zone': 'hand'}),
      _limit({
        'anyOf': [
          {'mustBeRested': true},
        ],
      }),
      {'kind': 'energyDeck', 'size': 0},
      {'kind': 'emptyDeck', 'rule': 'explodes'},
    ]) {
      expect(
        () => CardDefinition.fromJson(_leader('BAD', [rule])),
        throwsArgumentError,
        reason: '$rule',
      );
    }
    for (final (trigger, conditions) in [
      ('continuous', <Object>[]),
      ('onPlay', <Object>[]),
    ]) {
      expect(
        () => CardDefinition.fromJson(
          _card(
            'BAD',
            abilities: [
              {
                'id': 'a',
                'trigger': trigger,
                'conditions': conditions,
                'effects': [
                  {'kind': 'energyDeck', 'size': 6},
                ],
              },
            ],
          ),
        ),
        throwsArgumentError,
        reason: trigger,
      );
    }
    expect(
      () => CardDefinition.fromJson({
        ..._leader('BAD', const []),
        'abilities': [
          {
            'id': 'a',
            'trigger': 'continuous',
            'conditions': [
              {'kind': 'yourTurn'},
            ],
            'effects': [
              {'kind': 'energyDeck', 'size': 6},
            ],
          },
        ],
      }),
      throwsArgumentError,
    );
  });
}
