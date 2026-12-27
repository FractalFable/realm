import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

const _own = {'owner': 'self', 'zone': 'character'};

Map<String, Object?> _card(
  String id, {
  List<Map<String, Object?>> abilities = const [],
  Map<String, Object?> more = const {},
}) => {
  'id': id,
  'name': id,
  'type': 'character',
  'colors': ['red'],
  'cost': 3,
  'power': 5000,
  'abilities': abilities,
  ...more,
};

Map<String, Object?> _drawsFor(Map<String, Object?>? watch) => {
  'id': 'a',
  'trigger': 'whenAttacking',
  'watch': ?watch,
  'effects': [
    {'kind': 'draw', 'count': 1},
  ],
};

final _catalog = CardCatalog.fromManifest(
  CardPackManifest.fromJson({
    'packId': 'test',
    'name': 'Test',
    'version': '1',
    'cards': [
      _card('LEAD', more: {'type': 'leader', 'life': 4, 'cost': null}),
      _card(
        'CAPTAIN',
        more: {'type': 'leader', 'life': 4, 'cost': null},
        abilities: [_drawsFor(_own)],
      ),
      _card('PLAIN'),
      _card(
        'RELIC',
        abilities: [
          {
            'id': 'a',
            'trigger': 'onAttacked',
            'watch': {'owner': 'self', 'zone': 'leader'},
            'oncePerTurn': true,
            'effects': [
              {'kind': 'extraTurn'},
              {'kind': 'draw', 'count': 1},
            ],
          },
        ],
      ),
      _card(
        'BANNER',
        abilities: [
          {
            'id': 'a',
            'trigger': 'activateMain',
            'effects': [
              for (final duration in [
                'thisTurn',
                'untilStartOfNextTurn',
                'untilEndOfOpponentTurn',
              ])
                {
                  'kind': 'modifyPower',
                  'target': {..._own, 'onlySelf': true},
                  'delta': switch (duration) {
                    'thisTurn' => 1000,
                    'untilStartOfNextTurn' => 2000,
                    _ => 4000,
                  },
                  'duration': duration,
                  'minTargets': 1,
                },
            ],
          },
        ],
      ),
      _card(
        'MUFFLER',
        abilities: [
          {
            'id': 'a',
            'trigger': 'continuous',
            'effects': [
              {
                'kind': 'grantKeyword',
                'keyword': 'silenced',
                'target': {..._own, 'excludeSelf': true},
              },
            ],
          },
        ],
      ),
      _card(
        'HOURGLASS',
        abilities: [
          {
            'id': 'a',
            'trigger': 'activateMain',
            'oncePerTurn': true,
            'effects': [
              {'kind': 'extraTurn'},
            ],
          },
        ],
      ),
      for (final (id, filter) in [
        ('OTHERS', {..._own, 'excludeSelf': true}),
        ('SELF', null),
      ])
        _card(id, abilities: [_drawsFor(filter)]),
    ],
  }),
);
final _engine = GameEngine(_catalog);

GameState _state(
  List<String> cards, {
  List<String> theirs = const [],
  String leader = 'LEAD',
}) {
  PlayerBoardState board(PlayerSeat seat) => PlayerBoardState(
    seat: seat,
    leader: CardInstance(instanceId: '${seat.name}_leader', cardId: leader),
    characters: [
      for (final (i, id) in (seat == .p1 ? cards : theirs).indexed)
        CardInstance(instanceId: '${seat.name}_$i', cardId: id, turnPlayed: 1),
    ],
    hand: const [],
    activeEnergy: 4,
    restedEnergy: 0,
    energyDeck: 6,
    deck: [
      for (var i = 0; i < 10; i++)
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

GameState _do(GameState state, PlayerSeat seat, GameAction action) {
  final result = _engine.applyAction(state, seat, action);
  expect(result.errorOrNull, isNull, reason: '$action');
  return result.valueOrNull!;
}

GameState _end(GameState state) =>
    _do(state, state.activePlayer, const EndMainPhaseAction());

GameState _attack(GameState state, String attacker) => _do(
  state,
  .p1,
  DeclareAttackAction(
    attackerInstanceId: attacker,
    targetInstanceId: 'p2_leader',
  ),
);

void main() {
  group('an extra turn', () {
    test('starts after this one like any other, and only once', () {
      final used = _do(
        _state(['HOURGLASS', 'PLAIN']),
        .p1,
        const ActivateAbilityAction(sourceInstanceId: 'p1_0', abilityId: 'a'),
      );
      expect(used.activePlayer, PlayerSeat.p1);
      expect(used.nextTurnOf, PlayerSeat.p1);
      final tired = _attack(used, 'p1_1');
      final extra = _end(_do(tired, .p2, const PassCounterStepAction()));

      expect(extra.activePlayer, PlayerSeat.p1);
      expect(extra.turnNumber, 6);
      expect(extra.p1.hand, hasLength(1), reason: 'the draw of a turn');
      expect(extra.p1.activeEnergy, 6);
      expect(extra.p1.characters.last.rested, isFalse);
      expect(extra.p2.hand, hasLength(1), reason: 'only the lost Life card');

      final after = _end(extra);
      expect(after.activePlayer, PlayerSeat.p2);
      expect(after.turnNumber, 7);
      expect(_end(after).activePlayer, PlayerSeat.p1);
    });

    test('is not lost to one that the opponent gets', () {
      final used = _do(
        _state(['HOURGLASS', 'PLAIN'], theirs: ['RELIC']),
        .p1,
        const ActivateAbilityAction(sourceInstanceId: 'p1_0', abilityId: 'a'),
      );
      var next = _attack(used, 'p1_1');
      expect(next.p2.hand, hasLength(1), reason: 'the RELIC did something');
      next = _end(_do(next, .p2, const PassCounterStepAction()));
      expect(next.activePlayer, PlayerSeat.p1);

      // It is another turn, so what works once per turn works again.
      expect(_attack(next, 'p1_1').p2.hand, hasLength(3));
      expect(_end(next).activePlayer, PlayerSeat.p2);
    });

    test('changes nothing in a turn of the opponent', () {
      var next = _attack(_state(['PLAIN'], theirs: ['RELIC']), 'p1_0');
      expect(next.nextTurnOf, isNull);
      next = _end(_do(next, .p2, const PassCounterStepAction()));
      expect(next.activePlayer, PlayerSeat.p2);
      expect(_end(next).activePlayer, PlayerSeat.p1);
    });

    test('ends what lasts until the next turn of its player', () {
      GameState use(GameState state, String id) => _do(
        state,
        .p1,
        ActivateAbilityAction(sourceInstanceId: id, abilityId: 'a'),
      );
      int powerIn(GameState state) =>
          state.effectivePower(.p1, state.p1.characters.last, _catalog);
      var next = use(use(_state(['HOURGLASS', 'BANNER']), 'p1_0'), 'p1_1');
      expect(powerIn(next), 12000);
      next = _end(next);
      expect(powerIn(next), 9000);
      next = _end(next);
      expect(powerIn(next), 9000, reason: 'the turn of the opponent');
      expect(powerIn(_end(next)), 5000);
    });

    test('the effect survives JSON', () {
      const effect = ExtraTurnEffect();
      expect(EffectStep.fromJson(effect.toJson()), isA<ExtraTurnEffect>());
    });
  });

  group('an ability for attacks', () {
    test('is about its own card unless it says which others', () {
      final state = _state(['SELF', 'PLAIN'], theirs: ['OTHERS']);
      expect(_attack(state, 'p1_0').p1.hand, hasLength(1));
      expect(_attack(state, 'p1_1').p1.hand, isEmpty);
      expect(_attack(state, 'p1_1').p2.hand, isEmpty);
    });

    test('can watch the other attackers of its player', () {
      final state = _state(['OTHERS', 'PLAIN']);
      expect(_attack(state, 'p1_1').p1.hand, hasLength(1));
      expect(_attack(state, 'p1_0').p1.hand, isEmpty);
      expect(_attack(state, 'p1_leader').p1.hand, isEmpty);
    });

    test('can be on a Leader, and does nothing while silenced', () {
      final led = _state(['PLAIN'], leader: 'CAPTAIN');
      expect(_attack(led, 'p1_0').p1.hand, hasLength(1));
      expect(_attack(led, 'p1_leader').p1.hand, isEmpty);

      final quiet = _state(['OTHERS', 'PLAIN', 'MUFFLER']);
      expect(_attack(quiet, 'p1_1').p1.hand, isEmpty);
    });
  });

  test(
    'continuous abilities are worked out anew for each state and catalog',
    () {
      bool isSilenced(GameState state, CardCatalog catalog) =>
          state.hasKeyword(state.p1.characters.first, .silenced, catalog);
      final state = _state(['PLAIN', 'MUFFLER']);
      expect(isSilenced(state, _catalog), isTrue);
      final alone = state.withBoard(
        .p1,
        state.p1.copyWith(characters: [state.p1.characters.first]),
      );
      expect(isSilenced(alone, _catalog), isFalse);

      final plain = CardCatalog.fromManifest(
        CardPackManifest.fromJson({
          'packId': 'plain',
          'name': 'Plain',
          'version': '1',
          'cards': [
            _card('LEAD', more: {'type': 'leader', 'life': 4, 'cost': null}),
            _card('PLAIN'),
            _card('MUFFLER'),
          ],
        }),
      );
      expect(isSilenced(state, plain), isFalse);
      expect(isSilenced(state, _catalog), isTrue);
    },
  );
}
