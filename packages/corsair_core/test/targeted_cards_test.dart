import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

const _own = {'owner': 'self', 'zone': 'character'};
const _theirs = {'owner': 'opponent', 'zone': 'character'};

Map<String, Object?> _card(
  String id, [
  Map<String, Object?>? ability,
  Map<String, Object?> more = const {},
]) => {
  'id': id,
  'name': id,
  'type': 'character',
  'colors': ['red'],
  'cost': 4,
  'power': 5000,
  if (ability != null)
    'abilities': [
      {'id': 'a', 'effects': <Object?>[], ...ability},
    ],
  ...more,
};

Map<String, Object?> _does(String id, List<Object?> effects) => _card(id, {
  'trigger': 'activateMain',
  'costs': [
    {'kind': 'restSelf'},
  ],
  'effects': effects,
});

final _catalog = CardCatalog.fromManifest(
  CardPackManifest.fromJson({
    'packId': 'test',
    'name': 'Test',
    'version': '1',
    'cards': [
      _card('LEAD', null, {'type': 'leader', 'life': 4, 'cost': null}),
      _card('PLAIN'),
      _card('GIANT', null, {'power': 9000}),
      _does('SMASHER', [
        {'kind': 'koTarget', 'target': _theirs, 'maxTargets': 2},
      ]),
      // It asks for a second card before anything happens to the first.
      _does('CHOOSER', [
        {
          'kind': 'withTarget',
          'target': _theirs,
          'effects': [
            {
              'kind': 'chooseOne',
              'options': [
                {
                  'label': 'Weaken',
                  'effects': [
                    {
                      'kind': 'modifyPower',
                      'target': {..._theirs, 'chosen': true},
                      'delta': -1000,
                      'duration': 'thisTurn',
                    },
                  ],
                },
                {
                  'label': 'Draw',
                  'effects': [
                    {'kind': 'draw', 'count': 1},
                  ],
                },
              ],
            },
          ],
        },
      ]),
      _card('KEEPER', {
        'trigger': 'insteadOfLeaving',
        'watch': _own,
        'by': 'opponentEffect',
        'optional': true,
        'costs': [
          {
            'kind': 'moveCards',
            'target': {'owner': 'self', 'zone': 'trash', 'excludeSelf': true},
            'to': 'deckBottom',
            'count': 3,
          },
        ],
      }),
      _card('WARDEN', {
        'trigger': 'insteadOfKo',
        'watch': _own,
        'optional': true,
        'costs': [
          {'kind': 'trashFromHand', 'count': 1},
        ],
      }),
    ],
  }),
);

final _engine = GameEngine(_catalog);

CardInstance _one(String id, {bool rested = false}) =>
    CardInstance(instanceId: id.toLowerCase(), cardId: id, rested: rested);

GameState _state({
  required List<String> own,
  required List<String> theirs,
  bool rested = false,
}) {
  List<CardInstance> plain(PlayerSeat seat, String zone, int count) => [
    for (var i = 0; i < count; i++)
      CardInstance(instanceId: '${seat.name}_$zone$i', cardId: 'PLAIN'),
  ];
  PlayerBoardState board(PlayerSeat seat) => PlayerBoardState(
    seat: seat,
    leader: CardInstance(instanceId: '${seat.name}_leader', cardId: 'LEAD'),
    characters: [
      if (seat == .p1)
        for (final id in own) _one(id)
      else
        for (final id in theirs) _one(id, rested: rested),
    ],
    hand: plain(seat, 'h', 2),
    activeEnergy: 5,
    restedEnergy: 0,
    energyDeck: 5,
    deck: plain(seat, 'd', 20),
    life: plain(seat, 'l', 4),
    trash: plain(seat, 't', 5),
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

GameState _do(GameState state, GameAction action, [PlayerSeat? seat]) {
  final result = _engine.applyAction(
    state,
    seat ?? state.pendingPrompt?.player ?? state.activePlayer,
    action,
  );
  expect(result.errorOrNull, isNull, reason: '$action');
  return result.valueOrNull!;
}

GameState _use(GameState state, String id) =>
    _do(state, ActivateAbilityAction(sourceInstanceId: id, abilityId: 'a'));

GameState _choose(GameState state, List<String> ids) =>
    _do(state, SelectTargetsAction(targetInstanceIds: ids));

/// What everybody sees, also after it was sent.
List<String> _targeted(GameState state) {
  final seen = [
    for (final viewer in ViewerRole.values)
      ProjectedGameState.fromJson(projectGameState(state, viewer).toJson())
          .targetedIds,
  ];
  expect(seen, everyElement(seen.first));
  final own = projectGameState(state, .p1);
  expect(own.overTheShoulder(matchId: 'x').targetedIds, seen.first);
  expect(own.ifGiven(.p1, 'p1_leader', 1).targetedIds, seen.first);
  return seen.first;
}

void main() {
  test('a card stays a target until its player has saved it', () {
    final choosing = _use(
      _state(own: ['SMASHER'], theirs: ['KEEPER', 'PLAIN']),
      'smasher',
    );
    expect(_targeted(choosing), isEmpty, reason: 'nothing is chosen yet');

    final asked = _choose(choosing, ['keeper']);
    expect(asked.pendingPrompt, isA<ConfirmAbilityPrompt>());
    expect(_targeted(asked), ['keeper']);

    final paying = _do(asked, const ConfirmAbilityAction(use: true));
    expect(paying.pendingPrompt, isA<SelectTargetsPrompt>());
    expect(_targeted(paying), ['keeper'], reason: 'it is not paid yet');
    final saved = _choose(paying, ['p2_t0', 'p2_t1', 'p2_t2']);
    expect(saved.findInPlay('keeper'), isNotNull);
    expect(saved.p2.deck, hasLength(23));
    expect(_targeted(saved), isEmpty);
  });

  test('a card that is not saved is no target any more once it is gone', () {
    final asked = _choose(
      _use(_state(own: ['SMASHER'], theirs: ['KEEPER', 'PLAIN']), 'smasher'),
      ['plain', 'keeper'],
    );
    // Both are hit, also the one that another card could save.
    expect(_targeted(asked), ['plain', 'keeper']);
    final gone = _do(asked, const ConfirmAbilityAction(use: false));
    expect(gone.pendingPrompt, isNull);
    expect(gone.p2.characters, isEmpty);
    expect(_targeted(gone), isEmpty);
  });

  test('a chosen card is a target while its effect asks something else', () {
    final asked = _choose(
      _use(_state(own: ['CHOOSER'], theirs: ['PLAIN', 'GIANT']), 'chooser'),
      ['giant'],
    );
    expect(asked.pendingPrompt, isA<ChooseOptionPrompt>());
    expect(_targeted(asked), ['giant']);
    expect(_targeted(_do(asked, const ChooseOptionAction(0))), isEmpty);
  });

  test('a battle has its own arrow, and no target of an effect', () {
    final asked = _do(
      _do(
        _state(own: ['GIANT'], theirs: ['PLAIN', 'WARDEN'], rested: true),
        const DeclareAttackAction(
          attackerInstanceId: 'giant',
          targetInstanceId: 'plain',
        ),
      ),
      const PassCounterStepAction(),
      .p2,
    );
    expect(asked.pendingPrompt, isA<ConfirmAbilityPrompt>());
    expect(asked.battle, isNotNull);
    expect(_targeted(asked), isEmpty);
  });
}
