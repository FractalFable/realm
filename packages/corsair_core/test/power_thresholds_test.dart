import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

const _self = {'owner': 'self', 'zone': 'character', 'onlySelf': true};

Map<String, Object?> _matching(Map<String, Object?> filter) => {
  'kind': 'matching',
  'filter': filter,
};

Map<String, Object?> _keyword(String keyword) => {
  'kind': 'grantKeyword',
  'target': _self,
  'keyword': keyword,
};

CardDefinition _card(
  String id, {
  int power = 4000,
  String type = 'character',
  List<(List<Map<String, Object?>>, List<Map<String, Object?>>)> always =
      const [],
}) => CardDefinition.fromJson({
  'id': id,
  'name': 'Card $id',
  'type': type,
  'colors': ['red'],
  if (type == 'leader') 'life': 4 else 'cost': 5,
  'power': power,
  'abilities': [
    for (final (index, (conditions, effects)) in always.indexed)
      {
        'id': 'always-$index',
        'trigger': 'continuous',
        'conditions': conditions,
        'effects': effects,
      },
  ],
});

final _catalog = CardCatalog.fromManifest(
  CardPackManifest(
    packId: 'test',
    name: 'Test',
    version: '1',
    cards: [
      _card('LEAD', power: 5000, type: 'leader'),
      _card('PLAIN'),
      // Gets more with each 1000 power, like a list on one card.
      _card(
        'LADDER',
        always: [
          for (final (power, keyword) in [
            (5000, 'rush'),
            (6000, 'banish'),
            (7000, 'evasive'),
          ])
            (
              [
                _matching({..._self, 'minPower': power}),
              ],
              [_keyword(keyword)],
            ),
        ],
      ),
      _card(
        'BANNER',
        always: [
          (
            [],
            [
              {
                'kind': 'modifyPower',
                'target': {
                  'owner': 'self',
                  'zone': 'character',
                  'excludeSelf': true,
                },
                'delta': 1000,
              },
            ],
          ),
        ],
      ),
      // Stronger beside a strong one.
      _card(
        'FOLLOWER',
        always: [
          (
            [
              _matching({
                'owner': 'self',
                'zone': 'character',
                'minPower': 5000,
              }),
            ],
            [
              {'kind': 'modifyPower', 'target': _self, 'delta': 7000},
              _keyword('blocker'),
            ],
          ),
        ],
      ),
      _card(
        'SHY',
        always: [
          (
            [
              _matching({..._self, 'maxPower': 4000}),
            ],
            [
              {'kind': 'modifyPower', 'target': _self, 'delta': 3000},
              _keyword('blocker'),
            ],
          ),
        ],
      ),
      _card(
        'GIANT',
        always: [
          (
            [],
            [
              {'kind': 'setBasePower', 'target': _self, 'power': 9000},
            ],
          ),
        ],
      ),
      _card(
        'CROWN',
        always: [
          (
            [],
            [
              {
                'kind': 'setBasePower',
                'target': {'owner': 'self', 'zone': 'leader'},
                'power': 7000,
              },
            ],
          ),
        ],
      ),
      _card(
        'MIRROR',
        always: [
          (
            [],
            [
              {
                'kind': 'setBasePower',
                'target': _self,
                'sameBaseAs': {'owner': 'self', 'zone': 'leader'},
              },
            ],
          ),
        ],
      ),
      _card(
        'HUNTER',
        always: [
          (
            [
              _matching({
                'owner': 'opponent',
                'zone': 'character',
                'minBasePower': 8000,
              }),
            ],
            [_keyword('blocker')],
          ),
        ],
      ),
      _card(
        'BARGAIN',
        always: [
          (
            [
              _matching({
                'owner': 'self',
                'zone': 'character',
                'minPower': 5000,
              }),
            ],
            [
              {
                'kind': 'modifyCost',
                'target': {'owner': 'self', 'zone': 'hand', 'onlySelf': true},
                'delta': -3,
              },
            ],
          ),
        ],
      ),
    ],
  ),
);

PlayerBoardState _board(
  PlayerSeat seat,
  List<String> characters, {
  List<String> hand = const [],
  int energy = 0,
}) => PlayerBoardState(
  seat: seat,
  leader: CardInstance(instanceId: '${seat.name}_leader', cardId: 'LEAD'),
  characters: [
    for (final (index, id) in characters.indexed)
      CardInstance(
        instanceId: '${seat.name}_$index',
        cardId: id,
        turnPlayed: seat == .p1 ? 5 : 1,
        attachedEnergy: index == 0 ? energy : 0,
      ),
  ],
  activeEnergy: 2,
  restedEnergy: 0,
  energyDeck: 8 - energy,
  deck: [
    for (var i = 0; i < 9; i++)
      CardInstance(instanceId: '${seat.name}_d$i', cardId: 'PLAIN'),
  ],
  hand: [
    for (final id in hand)
      CardInstance(instanceId: '${seat.name}_h_$id', cardId: id),
  ],
  life: [
    for (var i = 0; i < 4; i++)
      CardInstance(instanceId: '${seat.name}_l$i', cardId: 'PLAIN'),
  ],
  trash: const [],
);

/// The first of [own] has [energy].
GameState _state(
  List<String> own, {
  List<String> other = const [],
  List<String> hand = const [],
  int energy = 0,
}) => GameState(
  matchId: 'm',
  turnNumber: 5,
  firstPlayer: .p1,
  activePlayer: .p1,
  phase: .main,
  p1: _board(.p1, own, hand: hand, energy: energy),
  p2: _board(.p2, other),
  rngState: 1,
  sequence: 1,
);

int _power(GameState state, int index) =>
    state.effectivePower(.p1, state.p1.characters[index], _catalog);

Set<CardKeyword> _keywords(GameState state, int index) =>
    state.grantedKeywords(state.p1.characters[index], _catalog);

void main() {
  test('each step of a list counts the power that other cards give', () {
    for (final (banners, energy, keywords) in <(int, int, Set<CardKeyword>)>[
      (0, 0, {}),
      (1, 0, {.rush}),
      (0, 1, {.rush}),
      (2, 0, {.rush, .banish}),
      (2, 1, {.rush, .banish, .evasive}),
      (3, 0, {.rush, .banish, .evasive}),
    ]) {
      final state = _state([
        'LADDER',
        for (var i = 0; i < banners; i++) 'BANNER',
      ], energy: energy);
      expect(_power(state, 0), 4000 + 1000 * (banners + energy));
      expect(_keywords(state, 0), keywords, reason: '$banners, $energy');
    }
  });

  test('nobody can block a card that gets that from its power', () {
    BattleStep step(int banners) => GameEngine(_catalog)
        .applyAction(
          _state(
            ['LADDER', for (var i = 0; i < banners; i++) 'BANNER'],
            other: ['FOLLOWER', 'BANNER'],
            energy: 1,
          ),
          .p1,
          const DeclareAttackAction(
            attackerInstanceId: 'p1_0',
            targetInstanceId: 'p2_leader',
          ),
        )
        .valueOrNull!
        .battle!
        .step;
    expect(step(1), BattleStep.block);
    expect(step(2), BattleStep.counter);
  });

  test('power that asks for power counts what others give, not itself', () {
    expect(_power(_state(['FOLLOWER', 'PLAIN']), 0), 4000);
    final state = _state(['FOLLOWER', 'PLAIN', 'BANNER']);
    expect(_power(state, 0), 12000);
    expect(_keywords(state, 0), {CardKeyword.blocker});
    // Two of them do not start each other.
    expect(_power(_state(['FOLLOWER', 'FOLLOWER']), 0), 4000);
  });

  test('an ability that ends its own condition does all of it or nothing', () {
    final shy = _state(['SHY']);
    expect(_power(shy, 0), 7000);
    expect(_keywords(shy, 0), {CardKeyword.blocker});
    final proud = _state(['SHY', 'BANNER']);
    expect(_power(proud, 0), 5000);
    expect(_keywords(proud, 0), isEmpty);
  });

  test('base power that a card gets counts as its base power', () {
    expect(_keywords(_state(['HUNTER'], other: ['PLAIN']), 0), isEmpty);
    expect(_keywords(_state(['HUNTER'], other: ['GIANT']), 0), {
      CardKeyword.blocker,
    });
    // In both orders.
    expect(_power(_state(['MIRROR', 'CROWN']), 0), 7000);
    expect(_power(_state(['CROWN', 'MIRROR']), 1), 7000);
  });

  test('the cost of a card in hand counts the power that others give', () {
    int cost(List<String> own) {
      final state = _state(own, hand: ['BARGAIN']);
      return state.effectiveCost(state.p1.hand.single, _catalog);
    }

    expect(cost(['PLAIN']), 5);
    expect(cost(['PLAIN', 'BANNER']), 2);
  });
}
