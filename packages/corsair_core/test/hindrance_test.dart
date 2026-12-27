import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_core/src/hindrance.dart';
import 'package:test/test.dart';

/// A red card called [id] that costs 3, with an ability for each of [does].
Map<String, Object?> _card(
  String id, {
  List<Map<String, Object?>> does = const [],
  Map<String, Object?> more = const {},
}) => {
  'id': id,
  'name': id,
  'type': 'character',
  'colors': ['red'],
  'cost': 3,
  'power': 5000,
  if (does.isNotEmpty)
    'abilities': [
      for (final (i, ability) in does.indexed) {'id': 'a$i', ...ability},
    ],
  ...more,
};

const _theirs = {'owner': 'opponent', 'zone': 'character'};
const _draw = [
  {'kind': 'draw', 'count': 1},
];

/// A Leader that does [effects] when it attacks.
Map<String, Object?> _leader(String id, List<Map<String, Object?>> effects) =>
    _card(
      id,
      does: [
        {'trigger': 'whenAttacking', 'effects': effects},
      ],
      more: {'type': 'leader', 'life': 4, 'cost': null},
    );

Map<String, Object?> _gives(String keyword, String duration) => {
  'kind': 'grantKeyword',
  'target': _theirs,
  'keyword': keyword,
  'duration': duration,
};

final CardCatalog _catalog = CardCatalog.fromManifest(
  CardPackManifest.parse(
    jsonEncode({
      'packId': 'test',
      'name': 'Test',
      'version': '1',
      'cards': [
        _leader('MUTER', [_gives('silenced', 'thisTurn')]),
        _leader('LONG_MUTER', [_gives('silenced', 'untilEndOfOpponentTurn')]),
        _leader('PINNER', [_gives('cannotBlock', 'thisTurn')]),
        _leader('JAILER', [_gives('cannotAttack', 'untilEndOfOpponentTurn')]),
        _leader('RESTER', [
          {'kind': 'restTarget', 'target': _theirs},
        ]),
        _leader('FREEZER', [
          {
            'kind': 'withTarget',
            'target': _theirs,
            'effects': [
              {
                'kind': 'restTarget',
                'target': {..._theirs, 'chosen': true},
              },
              {
                ..._gives('staysRested', 'untilEndOfOpponentTurn'),
                'target': {..._theirs, 'chosen': true},
              },
            ],
          },
        ]),
        // Its only ability is used by the time it is in play.
        _card(
          'GIANT',
          does: [
            {'trigger': 'onPlay', 'effects': _draw},
          ],
          more: {'cost': 8, 'power': 10000},
        ),
        _card(
          'SHIELD',
          more: {
            'keywords': ['blocker'],
            'power': 1000,
          },
        ),
        _card(
          'RAIDER',
          does: [
            {'trigger': 'whenAttacking', 'effects': _draw},
          ],
        ),
        _card(
          'CAPTAIN',
          does: [
            {
              'trigger': 'continuous',
              'effects': [
                {
                  'kind': 'modifyPower',
                  'target': {'owner': 'self', 'zone': 'leader'},
                  'delta': 1000,
                },
              ],
            },
          ],
        ),
        _card('PLAIN'),
      ],
    }),
  ),
);

/// Which of [theirs] the bot chooses when [leader] attacks. Those in [rested]
/// are rested.
String? _choiceOf(
  String leader,
  List<String> theirs, {
  BotDifficulty difficulty = .standard,
  Set<String> rested = const {},
}) {
  PlayerBoardState board(PlayerSeat seat) => PlayerBoardState(
    seat: seat,
    leader: CardInstance(
      instanceId: '${seat.name}_leader',
      cardId: seat == .p1 ? leader : 'MUTER',
    ),
    characters: [
      if (seat == .p2)
        for (final id in theirs)
          CardInstance(instanceId: id, cardId: id, rested: rested.contains(id)),
    ],
    hand: const [],
    activeEnergy: 0,
    restedEnergy: 0,
    energyDeck: 10,
    deck: [
      for (var i = 0; i < 20; i++)
        CardInstance(instanceId: '${seat.name}_d$i', cardId: 'PLAIN'),
    ],
    life: [
      for (var i = 0; i < 3; i++)
        CardInstance(instanceId: '${seat.name}_l$i', cardId: 'PLAIN'),
    ],
    trash: const [],
  );
  final state = GameEngine(_catalog, writesLog: false)
      .applyAction(
        GameState(
          matchId: 'm',
          turnNumber: 5,
          firstPlayer: .p1,
          activePlayer: .p1,
          phase: .main,
          p1: board(.p1),
          p2: board(.p2),
          rngState: 1,
          sequence: 0,
        ),
        .p1,
        const DeclareAttackAction(
          attackerInstanceId: 'p1_leader',
          targetInstanceId: 'p2_leader',
        ),
      )
      .valueOrNull!;
  final action = SoloBot(
    _catalog,
    difficulty: difficulty,
  ).chooseAction(state, .p1);
  return (action as SelectTargetsAction).targetInstanceIds.firstOrNull;
}

void main() {
  for (final difficulty in BotDifficulty.values.skip(1)) {
    group('the ${difficulty.name} bot', () {
      test('silences the Blocker, not the giant that loses nothing', () {
        expect(
          _choiceOf('MUTER', ['GIANT', 'SHIELD'], difficulty: difficulty),
          'SHIELD',
        );
      });

      test('keeps the Character from blocking that can block', () {
        expect(
          _choiceOf('PINNER', ['GIANT', 'SHIELD'], difficulty: difficulty),
          'SHIELD',
        );
      });

      test('rests the Blocker, not the giant that it cannot beat', () {
        expect(
          _choiceOf('RESTER', ['GIANT', 'SHIELD'], difficulty: difficulty),
          'SHIELD',
        );
      });
    });
  }

  test('a rested Blocker loses nothing in this turn', () {
    expect(
      _choiceOf('MUTER', ['SHIELD', 'CAPTAIN'], rested: {'SHIELD'}),
      'CAPTAIN',
    );
  });

  test('abilities for an attack count only if the effect lasts so long', () {
    expect(_choiceOf('MUTER', ['RAIDER', 'CAPTAIN']), 'CAPTAIN');
    expect(_choiceOf('LONG_MUTER', ['RAIDER', 'CAPTAIN']), 'RAIDER');
  });

  test('it keeps the strongest from attacking, also a rested one', () {
    expect(
      _choiceOf('JAILER', ['SHIELD', 'PLAIN', 'GIANT'], rested: {'GIANT'}),
      'GIANT',
    );
  });

  test('it does not rest one that is rested', () {
    expect(_choiceOf('RESTER', ['PLAIN', 'GIANT'], rested: {'GIANT'}), 'PLAIN');
  });

  test('a Blocker rested in its own turn cannot block in the next', () {
    final blocker = CardInstance(instanceId: 'b', cardId: 'SHIELD');
    final giant = CardInstance(instanceId: 'g', cardId: 'GIANT', turnPlayed: 5);
    PlayerBoardState board(PlayerSeat seat) => PlayerBoardState(
      seat: seat,
      leader: CardInstance(instanceId: seat.name, cardId: 'RESTER'),
      characters: [
        if (seat == .p2) ...[blocker, giant],
      ],
      hand: const [],
      activeEnergy: 0,
      restedEnergy: 0,
      energyDeck: 10,
      deck: const [],
      life: const [],
      trash: const [],
    );
    final state = GameState(
      matchId: 'm',
      turnNumber: 5,
      firstPlayer: .p1,
      activePlayer: .p2,
      phase: .main,
      p1: board(.p1),
      p2: board(.p2),
      rngState: 1,
      sequence: 0,
    );
    const rest = RestTargetEffect(
      target: TargetFilter(owner: .opponent, zone: .character),
    );
    final loses = Hindrance(state, _catalog, .p2);
    expect(loses.lossOf(blocker, rest), greaterThan(0));
    // It could not attack yet, and nothing beats it.
    expect(loses.lossOf(giant, rest), 0);
  });

  test('one that stays rested loses its attack, too', () {
    expect(_choiceOf('FREEZER', ['GIANT', 'SHIELD']), 'GIANT');
  });
}
