import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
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

Map<String, Object?> _onPlay(
  List<Map<String, Object?>> effects, {
  int returns = 0,
}) => {
  'trigger': 'onPlay',
  if (returns > 0) 'optional': true,
  if (returns > 0)
    'costs': [
      {'kind': 'returnEnergy', 'amount': returns},
    ],
  'effects': effects,
};

const _draw = {'kind': 'draw', 'count': 1};

final CardCatalog _catalog = CardCatalog.fromManifest(
  CardPackManifest.parse(
    jsonEncode({
      'packId': 'test',
      'name': 'Test',
      'version': '1',
      'cards': [
        _card('LEAD', more: {'type': 'leader', 'life': 4, 'cost': null}),
        _card(
          'WELL',
          does: [
            {
              'trigger': 'activateMain',
              'oncePerTurn': true,
              'effects': [
                {'kind': 'addEnergy', 'count': 1, 'active': true},
                {'kind': 'addEnergy', 'count': 4, 'active': false},
              ],
            },
          ],
          more: {'type': 'leader', 'life': 4, 'cost': null},
        ),
        _card('PLAIN'),
        _card('BIG', more: {'cost': 6}),
        _card(
          'SCOUT',
          does: [
            _onPlay([_draw]),
          ],
        ),
        _card(
          'RUSHER',
          more: {
            'keywords': ['rush'],
          },
        ),
        _card(
          'SNIPER',
          does: [
            _onPlay([
              {
                'kind': 'koTarget',
                'target': {'owner': 'opponent', 'zone': 'character'},
              },
            ]),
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
        _card(
          'SPELL',
          does: [
            _onPlay([_draw], returns: 1),
          ],
          more: {'type': 'event', 'cost': 0, 'power': null},
        ),
      ],
    }),
  ),
);

final _engine = GameEngine(_catalog, writesLog: false);

GameState _state({
  List<String> hand = const [],
  List<String> mine = const [],
  String leader = 'LEAD',
  int active = 3,
  int inDeck = 7,
}) {
  PlayerBoardState board(PlayerSeat seat) => PlayerBoardState(
    seat: seat,
    leader: CardInstance(
      instanceId: '${seat.name}_leader',
      cardId: seat == .p1 ? leader : 'LEAD',
    ),
    characters: [
      if (seat == .p1)
        for (final id in mine)
          CardInstance(instanceId: id.toLowerCase(), cardId: id),
      if (seat == .p2) CardInstance(instanceId: 'theirs', cardId: 'PLAIN'),
    ],
    hand: [
      if (seat == .p1)
        for (final id in hand)
          CardInstance(instanceId: id.toLowerCase(), cardId: id),
    ],
    activeEnergy: active,
    restedEnergy: 0,
    energyDeck: inDeck,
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
    sequence: 0,
  );
}

/// What the bot does in the rest of this turn, in a word for each action.
List<String> _turnOf(GameState start, BotDifficulty difficulty) {
  final bot = SoloBot(_catalog, difficulty: difficulty);
  final done = <String>[];
  var state = start;
  while (state.activePlayer == .p1 && !state.isGameOver) {
    final seat =
        state.pendingPrompt?.player ??
        state.battle?.defenderSeat ??
        state.activePlayer;
    final action = bot.chooseAction(state, seat);
    if (seat == .p1) {
      switch (action) {
        case PlayCardAction(:final handInstanceId):
          done.add('play $handInstanceId');
        case DeclareAttackAction(:final attackerInstanceId):
          done.add('attack $attackerInstanceId');
        case AttachEnergyAction(:final targetInstanceId):
          done.add('attach $targetInstanceId');
        case ActivateAbilityAction():
          done.add('ability');
        default:
          break;
      }
    }
    final result = _engine.applyAction(state, seat, action);
    expect(result.errorOrNull, isNull, reason: '$action');
    state = result.valueOrNull!;
  }
  return done;
}

void main() {
  for (final difficulty in BotDifficulty.values.skip(1)) {
    group('the ${difficulty.name} bot', () {
      for (final id in ['PLAIN', 'SCOUT']) {
        test('attacks before it plays $id, and keeps the Energy for it', () {
          expect(_turnOf(_state(hand: [id]), difficulty), [
            'attack p1_leader',
            'play ${id.toLowerCase()}',
          ]);
        });
      }

      for (final id in ['RUSHER', 'SNIPER', 'CAPTAIN']) {
        test('plays $id before it attacks', () {
          final done = _turnOf(_state(hand: [id]), difficulty);
          expect(done.first, 'play ${id.toLowerCase()}');
          expect(done, contains('attack p1_leader'));
        });
      }

      test('keeps Energy open until the attack that it is for', () {
        final done = _turnOf(
          _state(mine: ['PLAIN', 'SCOUT', 'CAPTAIN'], active: 6),
          difficulty,
        );
        expect(done.where((move) => move.startsWith('attach')), isNotEmpty);
        String? ready;
        for (final move in done) {
          final [kind, id] = move.split(' ');
          if (kind == 'attach') {
            expect(ready ?? id, id, reason: '$done');
            ready = id;
          } else {
            ready = null;
          }
        }
        expect(done.where((move) => move.startsWith('attack')), hasLength(4));
      });

      test('plays a card without any attack on the first turn', () {
        final first = _state(hand: ['PLAIN']).copyWith(turnNumber: 1);
        expect(_turnOf(first, difficulty), ['play plain']);
      });
    });
  }

  test('it attaches only the Energy that it does not need later', () {
    expect(_turnOf(_state(hand: ['PLAIN'], active: 4), .standard), [
      'attach p1_leader',
      'attack p1_leader',
      'play plain',
    ]);
  });

  test('it keeps the Energy for all Characters that wait', () {
    final state = _state(hand: ['PLAIN', 'SCOUT'], active: 6);
    final done = _turnOf(state, .standard);
    expect(done.first, 'attack p1_leader');
    expect(done.skip(1), unorderedEquals(['play plain', 'play scout']));
  });

  test('it returns Energy that comes back before it is needed', () {
    // All that it returns comes back in the same turn, but only afterwards.
    final well = _state(leader: 'WELL', hand: ['SPELL'], active: 4, inDeck: 0);
    expect(_turnOf(well, .standard).take(2), ['play spell', 'ability']);
    // Without such a Leader it would be short of Energy in the next turn.
    final lead = _state(hand: ['SPELL'], active: 4, inDeck: 3);
    expect(_turnOf(lead, .standard), isNot(contains('play spell')));
  });

  test('it takes Energy at once if that pays for a bigger Character', () {
    final state = _state(
      leader: 'WELL',
      hand: ['SPELL', 'BIG'],
      active: 5,
      inDeck: 1,
    );
    expect(_turnOf(state, .standard).first, 'ability');
  });
}
