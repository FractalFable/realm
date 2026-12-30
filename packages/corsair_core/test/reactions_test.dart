import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

const _own = {'owner': 'self', 'zone': 'character'};
const _theirs = {'owner': 'opponent', 'zone': 'character'};
const _restSelf = [
  {'kind': 'restSelf'},
];
const _draw = [
  {'kind': 'draw', 'count': 1},
];
const _discard = [
  {'kind': 'trashFromHand', 'count': 1},
];

/// A Character called [id] whose only ability is [ability].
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

/// A Character that does [effect] for resting.
Map<String, Object?> _does(String id, Map<String, Object?> effect) =>
    _card(id, {
      'trigger': 'activateMain',
      'costs': _restSelf,
      'effects': [effect],
    });

const _event = {'type': 'event', 'power': null};

final _catalog = CardCatalog.fromManifest(
  CardPackManifest.fromJson({
    'packId': 'test',
    'name': 'Test',
    'version': '1',
    'cards': [
      _card('LEAD', null, {'type': 'leader', 'life': 4, 'cost': null}),
      _card('PLAIN'),
      _card('GIANT', null, {'power': 9000}),
      _does('SMASHER', {'kind': 'koTarget', 'target': _theirs}),
      _does('FEUD', {'kind': 'koTarget', 'target': _own}),
      _does('STORM', {'kind': 'koAll', 'target': _theirs}),
      _does('LIFTER', {'kind': 'bounceToHand', 'target': _theirs}),
      _does('PUSHER', {
        'kind': 'restTarget',
        'target': _theirs,
        'minTargets': 1,
      }),
      _does('THIEF', {
        'kind': 'trashTopLife',
        'targetOwner': 'opponent',
        'count': 2,
      }),
      _does('GRAVEDIGGER', {
        'kind': 'playCard',
        'target': {'owner': 'self', 'zone': 'trash'},
        'minTargets': 1,
      }),
      _does('TOSSER', {
        'kind': 'drawThenTrash',
        'drawCount': 1,
        'trashCount': 2,
      }),
      _card('PAYER', {
        'trigger': 'activateMain',
        'costs': [
          {'kind': 'returnEnergy', 'amount': 2, 'choice': true},
        ],
        'effects': _draw,
      }),
      // Replacements.
      _card('SHIELD', {
        'trigger': 'insteadOfKo',
        'watch': _own,
        'by': 'opponentEffect',
        'optional': true,
        'costs': [
          {'kind': 'trashSelf'},
        ],
      }),
      _card('LEAVER', {
        'trigger': 'insteadOfLeaving',
        'by': ['opponentEffect', 'ko'],
        'costs': [
          {'kind': 'trashSelf'},
        ],
        'effects': _draw,
      }),
      _card('PHOENIX', null, {
        'abilities': [
          {
            'id': 'a',
            'trigger': 'insteadOfLeaving',
            'watch': _own,
            'by': 'opponentEffect',
            'optional': true,
            'costs': [
              {
                'kind': 'koCards',
                'target': {..._own, 'onlySelf': true},
                'count': 1,
              },
            ],
            'effects': <Object?>[],
          },
          {'id': 'b', 'trigger': 'onKO', 'effects': _draw},
        ],
      }),
      _card('RUNNER', {
        'trigger': 'insteadOfLeaving',
        'optional': true,
        'costs': [
          {
            'kind': 'moveCards',
            'target': {..._own, 'onlySelf': true},
            'to': 'hand',
            'count': 1,
          },
        ],
      }),
      _card('SPENDER', {
        'trigger': 'insteadOfLeaving',
        'optional': true,
        'costs': [
          {'kind': 'trashSelf'},
          {'kind': 'trashLife', 'count': 1},
        ],
        'effects': _draw,
      }),
      _card('DOUBLE', {
        'trigger': 'insteadOfLeaving',
        'watch': _own,
        'optional': true,
        'costs': [
          {'kind': 'trashSelf'},
          {'kind': 'moveCards', 'target': _own, 'to': 'deckBottom', 'count': 1},
        ],
      }),
      _card('HUNTER', {
        'trigger': 'insteadOfLeaving',
        'watch': _own,
        'optional': true,
        'costs': [
          {'kind': 'koCards', 'target': _own, 'count': 1},
        ],
      }),
      _card('STEADY', null, {
        'keywords': ['steadfast'],
      }),
      _card('SURVIVOR', {
        'trigger': 'insteadOfLeaving',
        'optional': true,
        'costs': _discard,
      }),
      _card('FIGHTER', {
        'trigger': 'insteadOfKo',
        'by': 'battle',
        'effects': _draw,
      }),
      _card('STUBBORN', {
        'trigger': 'insteadOfLeaving',
        'by': ['ko', 'opponentEffect'],
        'oncePerTurn': true,
        'costs': _discard,
      }),
      _card('SWAPPER', {
        'trigger': 'insteadOfLeaving',
        'watch': _own,
        'by': 'opponentEffect',
        'optional': true,
        'costs': [
          {'kind': 'moveCards', 'target': _own, 'to': 'deckBottom', 'count': 1},
        ],
      }),
      _card('MEDIC', {
        'trigger': 'insteadOfLeaving',
        'watch': _own,
        'by': 'opponentEffect',
        'oncePerTurn': true,
        'optional': true,
        'costs': [
          {'kind': 'returnEnergy', 'amount': 1, 'choice': true},
        ],
      }),
      _card('WEAKENER', {
        'trigger': 'insteadOfKo',
        'watch': {..._own, 'excludeSelf': true},
        'by': 'opponentEffect',
        'optional': true,
        'costs': [
          {
            'kind': 'modifyPower',
            'target': {..._own, 'triggerCard': true},
            'delta': -1000,
            'duration': 'thisTurn',
            'count': 1,
          },
        ],
      }),
      _card('TYRANT', {
        'trigger': 'insteadOfKo',
        'watch': {..._own, 'excludeSelf': true},
        'effects': [
          {
            'kind': 'koTarget',
            'target': {..._own, 'excludeSelf': true},
            'minTargets': 1,
          },
        ],
      }),
      // Reactions. Each draws a card, so that a test can count them.
      for (final (id, more) in [
        ('GUARDIAN', {'trigger': 'onOpponentAttack'}),
        (
          'WARY',
          {
            'trigger': 'onOpponentAttack',
            'watch': {'owner': 'opponent', 'zone': 'leader'},
          },
        ),
        ('NIGHTOWL', {'trigger': 'endOfOpponentTurn'}),
        ('MARTYR', {'trigger': 'onKO', 'by': 'opponentEffect'}),
        (
          'MOURNER',
          {
            'trigger': 'onCharacterKo',
            'watch': {'owner': 'any', 'zone': 'character'},
          },
        ),
        ('HERALD', {'trigger': 'onCharacterPlayed', 'watch': _own}),
        (
          'NECRO',
          {'trigger': 'onCharacterPlayed', 'watch': _own, 'from': 'trash'},
        ),
        (
          'SCHOLAR',
          {
            'trigger': 'onEventPlayed',
            'watch': {'owner': 'any', 'zone': 'trash'},
          },
        ),
        (
          'VULTURE',
          {
            'trigger': 'onLifeLost',
            'watch': {'owner': 'opponent', 'zone': 'life'},
          },
        ),
        ('RAIDER', {'trigger': 'onAttackDamage'}),
        ('DUELIST', {'trigger': 'onBattleKo'}),
        ('NAPPER', {'trigger': 'onRested'}),
        (
          'BANKER',
          {'trigger': 'onEnergyReturned', 'by': 'ownEffect', 'min': 2},
        ),
        ('HOARDER', {'trigger': 'onEnergyReturned', 'min': 3}),
        (
          'CENSUS',
          {
            'trigger': 'onCharacterLeft',
            'watch': {'owner': 'any', 'zone': 'character'},
          },
        ),
        (
          'AVENGER',
          {'trigger': 'onCharacterLeft', 'watch': _own, 'by': 'opponentEffect'},
        ),
        ('TARGET', {'trigger': 'whenAttacking', 'orTrigger': 'onAttacked'}),
        (
          'SPOILER',
          {
            'trigger': 'onBlockerUsed',
            'watch': _theirs,
            'orTrigger': 'onEventPlayed',
            'orWatch': {'owner': 'opponent', 'zone': 'trash'},
            'oncePerTurn': true,
          },
        ),
        (
          'ORACLE',
          {
            'trigger': 'onLifeTriggerUsed',
            'watch': {'owner': 'opponent', 'zone': 'trash'},
          },
        ),
      ])
        _card(id, {...more, 'effects': _draw}),
      _card('WALL', null, {
        'keywords': ['blocker'],
      }),
      _card('LUCKY', {'trigger': 'lifeTrigger', 'effects': _draw}),
      _card('BAIT', {
        'trigger': 'activateMain',
        'costs': [
          {'kind': 'trashSelf'},
        ],
        'effects': _draw,
      }),
      _card('SCAVENGER', {
        'trigger': 'onHandTrashed',
        'watch': _own,
        'effects': [
          {'kind': 'draw', 'perTriggerCard': true},
        ],
      }),
      _card('INSIGHT', {'trigger': 'onPlay', 'effects': _draw}, _event),
      _card('PARRY', {'trigger': 'counter', 'effects': _draw}, _event),
      _card(
        'RELIC',
        {
          'trigger': 'activateMain',
          'costs': [
            {'kind': 'trashSelf'},
          ],
          'effects': _draw,
        },
        {'type': 'stage', 'power': null},
      ),
    ],
  }),
);
final _engine = GameEngine(_catalog);

CardInstance _one(String id, {bool rested = false}) => CardInstance(
  instanceId: id.toLowerCase(),
  cardId: id,
  rested: rested,
  turnPlayed: 1,
);

GameState _state({
  List<String> own = const [],
  List<String> theirs = const [],
  List<String> hand = const [],
  List<String> theirHand = const [],
  List<String> trash = const [],
  List<String> theirRested = const [],
}) {
  PlayerBoardState board(PlayerSeat seat) => PlayerBoardState(
    seat: seat,
    leader: CardInstance(instanceId: '${seat.name}_leader', cardId: 'LEAD'),
    characters: [
      for (final id in seat == .p1 ? own : theirs) _one(id),
      if (seat == .p2)
        for (final id in theirRested) _one(id, rested: true),
    ],
    hand: [for (final id in seat == .p1 ? hand : theirHand) _one(id)],
    activeEnergy: 5,
    restedEnergy: 0,
    energyDeck: 5,
    deck: [
      for (var i = 0; i < 20; i++)
        CardInstance(instanceId: '${seat.name}_d$i', cardId: 'PLAIN'),
    ],
    life: [
      for (var i = 0; i < 4; i++)
        CardInstance(instanceId: '${seat.name}_l$i', cardId: 'PLAIN'),
    ],
    trash: [
      if (seat == .p1)
        for (final id in trash) _one(id),
    ],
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

GameState _use(GameState state, String id, {PlayerSeat seat = .p1}) => _do(
  state,
  seat,
  ActivateAbilityAction(sourceInstanceId: id, abilityId: 'a'),
);

GameState _choose(GameState state, List<String> ids) => _do(
  state,
  state.pendingPrompt!.player,
  SelectTargetsAction(targetInstanceIds: ids),
);

GameState _answer(GameState state, {required bool use}) =>
    _do(state, state.pendingPrompt!.player, ConfirmAbilityAction(use: use));

GameState _attack(GameState state, String attacker, String target) => _do(
  state,
  .p1,
  DeclareAttackAction(attackerInstanceId: attacker, targetInstanceId: target),
);

GameState _fight(GameState state, String attacker, String target) =>
    _do(_attack(state, attacker, target), .p2, const PassCounterStepAction());

/// Which card is asked about now, and by which ability.
(String, String?)? _question(GameState state) => switch (state.pendingPrompt) {
  ConfirmAbilityPrompt(:final trigger) => (
    trigger.sourceInstanceId,
    trigger.saves,
  ),
  _ => null,
};

List<String> _inPlay(GameState state, PlayerSeat seat) => [
  for (final card in state.boardOf(seat).characters) card.instanceId,
];

int _hand(GameState state, PlayerSeat seat) => state.boardOf(seat).hand.length;

void main() {
  group('instead of leaving play', () {
    test('another card can take the place of the one that falls', () {
      final asked = _choose(
        _use(_state(own: ['SMASHER'], theirs: ['PLAIN', 'SHIELD']), 'smasher'),
        ['plain'],
      );
      expect(_question(asked), ('shield', 'plain'));
      expect(_inPlay(asked, .p2), ['plain', 'shield']);

      final saved = _answer(asked, use: true);
      expect(_inPlay(saved, .p2), ['plain']);
      expect(saved.p2.trash.single.instanceId, 'shield');
      expect(saved.pendingRemovals, isEmpty);

      expect(_inPlay(_answer(asked, use: false), .p2), ['shield']);
    });

    test('a card can leave play in its own way instead', () {
      GameState hit(String by, List<String> theirs) =>
          _use(_state(own: [by, 'MOURNER'], theirs: theirs), by.toLowerCase());

      // It is trashed and not K.O.'d, so nobody sees a K.O.
      for (final by in ['SMASHER', 'LIFTER']) {
        final left = hit(by, ['LEAVER']);
        expect(left.pendingPrompt, isNull);
        expect(left.pendingRemovals, isEmpty);
        expect(left.p2.trash.single.instanceId, 'leaver');
        expect(_hand(left, .p2), 1, reason: 'only the card that it draws');
        expect(_hand(left, .p1), 0);
      }
      final fought = _fight(
        _state(own: ['GIANT', 'MOURNER'], theirRested: ['LEAVER']),
        'giant',
        'leaver',
      );
      expect(fought.battle, isNull);
      expect(fought.p2.trash.single.instanceId, 'leaver');
      expect((_hand(fought, .p2), _hand(fought, .p1)), (1, 0));

      final asked = hit('SMASHER', ['SHIELD']);
      expect(_question(asked), ('shield', 'shield'));
      final trashed = _answer(asked, use: true);
      expect(trashed.p2.trash.single.instanceId, 'shield');
      expect(_hand(trashed, .p1), 0);
      expect(_hand(_answer(asked, use: false), .p1), 1);
    });

    test("a card can be K.O.'d instead of going back to the hand", () {
      final asked = _use(
        _state(own: ['LIFTER', 'MOURNER'], theirs: ['PHOENIX']),
        'lifter',
      );
      expect(_question(asked), ('phoenix', 'phoenix'));
      final fallen = _answer(asked, use: true);
      expect(fallen.pendingPrompt, isNull);
      expect(fallen.p2.trash.single.instanceId, 'phoenix');
      expect(_hand(fallen, .p2), 1, reason: 'the draw for its K.O.');
      expect(_hand(fallen, .p1), 1, reason: 'somebody saw the K.O.');
    });

    test('a chosen card that pays can be the one that would leave', () {
      final alone = _use(
        _state(own: ['LIFTER'], theirs: ['SWAPPER']),
        'lifter',
      );
      expect(_question(alone), ('swapper', 'swapper'));
      expect(_answer(alone, use: true).p2.deck.last.instanceId, 'swapper');

      final two = _answer(
        _choose(
          _use(_state(own: ['LIFTER'], theirs: ['SWAPPER', 'PLAIN']), 'lifter'),
          ['swapper'],
        ),
        use: true,
      );
      final other = _choose(two, ['plain']);
      expect(_inPlay(other, .p2), ['swapper']);
      expect(other.p2.deck.last.instanceId, 'plain');
      final same = _choose(two, ['swapper']);
      expect(_inPlay(same, .p2), ['plain']);
      expect(same.p2.deck.last.instanceId, 'swapper');
    });

    test('the bot lets a card leave in its own way if that helps', () {
      final bot = SoloBot(_catalog);
      bool uses(String by, String card) {
        final asked = _use(_state(own: [by], theirs: [card]), by.toLowerCase());
        return switch (bot.chooseAction(asked, .p2)) {
          ConfirmAbilityAction(:final use) => use,
          final other => fail('$other'),
        };
      }

      expect(uses('LIFTER', 'PHOENIX'), isTrue);
      // It is K.O.'d anyway.
      expect(uses('SMASHER', 'PHOENIX'), isFalse);
      expect(uses('SMASHER', 'SHIELD'), isFalse);
      // The hand is better than the bottom of the deck, and than the trash.
      expect(uses('LIFTER', 'SWAPPER'), isFalse);
      expect(uses('SMASHER', 'RUNNER'), isTrue);
      expect(uses('LIFTER', 'RUNNER'), isFalse);
      // A card and a Life card are too much for one drawn card.
      expect(uses('SMASHER', 'SPENDER'), isFalse);
    });

    test('its costs have to be paid, or nobody is asked', () {
      final state = _state(own: ['LIFTER'], theirs: ['SURVIVOR']);
      expect(_inPlay(_use(state, 'lifter'), .p2), isEmpty);

      final asked = _use(
        _state(own: ['LIFTER'], theirs: ['SURVIVOR'], theirHand: ['PLAIN']),
        'lifter',
      );
      expect(_question(asked), ('survivor', 'survivor'));
      // The only card in hand is taken without a question.
      final paid = _answer(asked, use: true);
      expect(_inPlay(paid, .p2), ['survivor']);
      expect(paid.p2.trash.single.instanceId, 'plain');
      expect(_hand(_answer(asked, use: false), .p2), 2);
    });

    test('some do so only for some causes', () {
      final fighter = _state(
        own: ['SMASHER', 'GIANT'],
        theirRested: ['FIGHTER'],
      );
      final fought = _fight(fighter, 'giant', 'fighter');
      expect(_inPlay(fought, .p2), ['fighter']);
      expect(_hand(fought, .p2), 1);
      expect(fought.battle, isNull);
      expect(_inPlay(_use(fighter, 'smasher'), .p2), isEmpty);

      // No effect of the opponent, and no K.O. that it answers.
      final shield = _state(own: ['GIANT'], theirRested: ['PLAIN', 'SHIELD']);
      expect(_inPlay(_fight(shield, 'giant', 'plain'), .p2), ['shield']);
      final feud = _choose(
        _use(_state(own: ['FEUD', 'PLAIN', 'SHIELD']), 'feud'),
        ['plain'],
      );
      expect(_inPlay(feud, .p1), ['feud', 'shield']);
    });

    test('a list of causes is one question, once per turn', () {
      final state = _state(
        own: ['LIFTER', 'SMASHER', 'GIANT'],
        theirRested: ['STUBBORN'],
        theirHand: ['PLAIN'],
      );
      for (final paid in [
        _use(state, 'lifter'),
        _use(state, 'smasher'),
        _fight(state, 'giant', 'stubborn'),
      ]) {
        expect(_inPlay(paid, .p2), ['stubborn']);
        expect(paid.pendingPrompt, isNull);
        final again = paid.withBoard(
          .p2,
          paid.p2.copyWith(hand: [_one('GIANT')]),
        );
        if (!again.p1.characters[1].rested) {
          expect(_inPlay(_use(again, 'smasher'), .p2), isEmpty);
        }
      }
    });

    test('one that removes a card itself does not go on forever', () {
      final alone = _choose(
        _use(_state(own: ['SMASHER'], theirs: ['TYRANT', 'PLAIN']), 'smasher'),
        ['plain'],
      );
      expect(_inPlay(alone, .p2), ['tyrant']);
      final asked = _choose(
        _use(
          _state(own: ['SMASHER'], theirs: ['TYRANT', 'PLAIN', 'GIANT']),
          'smasher',
        ),
        ['plain'],
      );
      // The giant is saved in turn, and then nobody else is.
      final again = _choose(asked, ['giant']);
      expect(_inPlay(_choose(again, ['giant']), .p2), ['tyrant', 'plain']);
      expect(_inPlay(_choose(asked, ['plain']), .p2), ['tyrant', 'giant']);
    });

    test('one use saves all that would leave together', () {
      final asked = _use(
        _state(own: ['STORM'], theirs: ['PLAIN', 'GIANT', 'MEDIC']),
        'storm',
      );
      expect((asked.pendingPrompt! as ConfirmAbilityPrompt).trigger.allSaved, [
        'plain',
        'giant',
        'medic',
      ]);
      final paid = _answer(asked, use: true);
      expect(paid.pendingPrompt, isNull);
      expect(_inPlay(paid, .p2), ['plain', 'giant', 'medic']);
      expect(paid.p2.energyDeck, 6);
      // Nobody is asked again for the others.
      final refused = _answer(asked, use: false);
      expect(refused.pendingPrompt, isNull);
      expect(_inPlay(refused, .p2), isEmpty);
    });

    test('the one that pays for all of them is gone', () {
      for (final theirs in [
        ['PLAIN', 'GIANT', 'SHIELD'],
        ['SHIELD', 'PLAIN', 'GIANT'],
      ]) {
        final asked = _use(_state(own: ['STORM'], theirs: theirs), 'storm');
        expect(
          (_question(asked)?.$1, asked.pendingRemovals.length),
          ('shield', 1),
        );
        final saved = _answer(asked, use: true);
        expect(saved.pendingPrompt, isNull);
        expect(_inPlay(saved, .p2), ['plain', 'giant']);
        expect(saved.p2.trash.single.instanceId, 'shield');
        // The bot gives it for two better ones.
        expect(
          SoloBot(_catalog).chooseAction(asked, .p2),
          isA<ConfirmAbilityAction>().having((a) => a.use, 'use', isTrue),
        );
      }
    });

    test('one that is about the card itself is asked for each', () {
      final asked = _use(
        _state(own: ['STORM'], theirs: ['PLAIN', 'GIANT', 'WEAKENER']),
        'storm',
      );
      final trigger = (asked.pendingPrompt! as ConfirmAbilityPrompt).trigger;
      expect(trigger.allSaved, ['plain']);
      final second = _answer(asked, use: true);
      expect(_question(second), ('weakener', 'giant'));
      expect(_inPlay(_answer(second, use: false), .p2), ['plain']);
    });

    test('which cards stay for sure is known before the answer', () {
      List<String> staying(String by, List<String> theirs, [String? on]) {
        var asked = _use(_state(own: [by], theirs: theirs), by.toLowerCase());
        if (on != null) {
          asked = _choose(asked, [on]);
        }
        final prompt = asked.pendingPrompt! as ConfirmAbilityPrompt;
        final staying = _engine.stayingAfter(asked, prompt.trigger);
        // The page of the player works it out from what it sees.
        expect(
          _engine.stayingAfter(projectGameState(asked, .p2), prompt.trigger),
          staying,
        );
        return staying;
      }

      expect(staying('STORM', ['PLAIN', 'SHIELD']), ['plain']);
      expect(staying('SMASHER', ['SHIELD']), isEmpty);
      expect(staying('LIFTER', ['SWAPPER']), isEmpty);
      expect(staying('LIFTER', ['SWAPPER', 'PLAIN'], 'swapper'), ['swapper']);
      // It is trashed first, so only the other one can go to the deck.
      expect(staying('SMASHER', ['DOUBLE', 'PLAIN'], 'plain'), isEmpty);
      // An effect cannot K.O. it, so it cannot pay with that.
      expect(staying('LIFTER', ['HUNTER', 'STEADY'], 'hunter'), isEmpty);
    });

    test('a waiting question keeps all that it saves when it is stored', () {
      final asked = _use(
        _state(own: ['STORM'], theirs: ['PLAIN', 'MEDIC']),
        'storm',
      );
      final trigger = (asked.pendingPrompt! as ConfirmAbilityPrompt).trigger;
      final read = PendingTrigger.fromJson(
        (jsonDecode(jsonEncode(trigger.toJson())) as Map).cast(),
      );
      expect(read.allSaved, ['plain', 'medic']);
    });
  });

  group('reactions', () {
    test('to an attack come after its own abilities, before blocks', () {
      final state = _state(own: ['PLAIN'], theirs: ['GUARDIAN', 'WARY']);
      expect(_hand(_attack(state, 'p1_leader', 'p2_leader'), .p2), 2);
      expect(_hand(_attack(state, 'plain', 'p2_leader'), .p2), 1);
    });

    test('to the end of a turn of the opponent', () {
      final state = _state(own: ['NIGHTOWL'], theirs: ['NIGHTOWL']);
      final next = _do(state, .p1, const EndMainPhaseAction());
      expect(_hand(next, .p1), 0);
      // One of them is the draw of the turn that starts.
      expect(_hand(next, .p2), 2);
    });

    test('to a K.O., with its cause', () {
      expect(
        _hand(
          _use(_state(own: ['SMASHER'], theirs: ['MARTYR']), 'smasher'),
          .p2,
        ),
        1,
      );
      expect(
        _hand(
          _fight(
            _state(own: ['GIANT'], theirRested: ['MARTYR']),
            'giant',
            'martyr',
          ),
          .p2,
        ),
        0,
      );
      // Those that fall together do not see each other.
      final storm = _use(
        _state(own: ['STORM'], theirs: ['PLAIN', 'MOURNER']),
        'storm',
      );
      expect(_hand(storm, .p2), 0);
      final watched = _use(
        _state(own: ['STORM', 'MOURNER'], theirs: ['PLAIN', 'GIANT']),
        'storm',
      );
      expect(_hand(watched, .p1), 2);
    });

    test('to a Character that is played, and where it came from', () {
      final state = _state(
        own: ['HERALD', 'NECRO', 'GRAVEDIGGER'],
        hand: ['PLAIN'],
        trash: ['GIANT'],
      );
      final paid = _do(
        state,
        .p1,
        const PlayCardAction(handInstanceId: 'plain'),
      );
      expect(_hand(paid, .p1), 1);
      expect(_hand(_use(state, 'gravedigger'), .p1), 3);
    });

    test('to an Event, in the main phase or as a counter', () {
      final state = _state(
        own: ['SCHOLAR'],
        hand: ['INSIGHT'],
        theirHand: ['PARRY'],
      );
      final used = _do(
        state,
        .p1,
        const PlayCardAction(handInstanceId: 'insight'),
      );
      expect(_hand(used, .p1), 2);
      final countered = _do(
        _attack(state, 'p1_leader', 'p2_leader'),
        .p2,
        const PlayCounterCardAction(handInstanceId: 'parry'),
      );
      expect(_hand(countered, .p1), 2);
    });

    test('to Life that is lost, once for each time', () {
      final state = _state(own: ['VULTURE', 'THIEF', 'RAIDER']);
      expect(_hand(_use(state, 'thief'), .p1), 1);
      expect(_hand(_fight(state, 'p1_leader', 'p2_leader'), .p1), 1);
      expect(_hand(_fight(state, 'raider', 'p2_leader'), .p1), 2);
    });

    test('to a Character that it beats, unless that one stays', () {
      final state = _state(own: ['DUELIST'], theirRested: ['PLAIN', 'FIGHTER']);
      expect(_hand(_fight(state, 'duelist', 'plain'), .p1), 1);
      expect(_hand(_fight(state, 'duelist', 'fighter'), .p1), 0);
    });

    test('to being rested by an attack or an effect', () {
      final attack = _attack(_state(own: ['NAPPER']), 'napper', 'p2_leader');
      expect(_hand(attack, .p1), 1);
      final pushed = _use(
        _state(own: ['PUSHER'], theirs: ['NAPPER']),
        'pusher',
      );
      expect(_hand(pushed, .p2), 1);
      expect(_hand(pushed, .p1), 0);
    });

    test('to Energy that goes back, once for each cost', () {
      var state = _use(
        _state(own: ['PAYER', 'BANKER', 'HOARDER'], theirs: ['BANKER']),
        'payer',
      );
      while (state.pendingPrompt != null) {
        state = _choose(state, ['energy_active']);
      }
      expect(state.p1.energyDeck, 7);
      expect(_hand(state, .p1), 2);
      expect(_hand(state, .p2), 0);
    });

    test('to cards trashed from hand, by the card that did it', () {
      final state = _choose(
        _use(
          _state(own: ['SCAVENGER', 'TOSSER'], hand: ['PLAIN', 'GIANT']),
          'tosser',
        ),
        ['plain', 'giant'],
      );
      expect(state.p1.trash, hasLength(2));
      expect(_hand(state, .p1), 3);
    });

    test('to a Character that leaves, in any way', () {
      const watching = ['CENSUS', 'AVENGER'];
      GameState against(String id) => _use(
        _state(own: [id], theirs: ['PLAIN', ...watching]),
        id.toLowerCase(),
      );
      final smashed = _choose(against('SMASHER'), ['plain']);
      expect(_hand(smashed, .p2), 2);
      final lifted = _choose(against('LIFTER'), ['plain']);
      // The card itself is there, too.
      expect(_hand(lifted, .p2), 3);

      final state = _state(
        own: [...watching, 'BAIT', 'PLAIN', 'SMASHER'],
        hand: ['GIANT'],
        theirRested: ['WALL'],
      );
      // As a cost: the card draws one as well.
      expect(_hand(_use(state, 'bait'), .p1), 3);
      // To make room for another one.
      final crowded = _do(
        state,
        .p1,
        const PlayCardAction(
          handInstanceId: 'giant',
          trashCharacterInstanceId: 'plain',
        ),
      );
      expect(_hand(crowded, .p1), 1);
      // The one that comes did not see that.
      final late = _do(
        _state(
          own: ['PLAIN', 'WALL', 'BAIT', 'SMASHER', 'STORM'],
          hand: ['CENSUS'],
        ),
        .p1,
        const PlayCardAction(
          handInstanceId: 'census',
          trashCharacterInstanceId: 'plain',
        ),
      );
      expect(_hand(late, .p1), 0);
      // In a battle.
      final fought = _fight(
        _state(own: ['GIANT', ...watching], theirRested: ['PLAIN']),
        'giant',
        'plain',
      );
      expect(_hand(fought, .p1), 1);
      // One that leaves itself does not see it.
      final storm = _use(
        _state(own: ['STORM'], theirs: ['PLAIN', 'CENSUS']),
        'storm',
      );
      expect(_hand(storm, .p2), 0);
    });

    test('to its own attack, or to an attack on it', () {
      final own = _state(own: ['TARGET', 'PLAIN'], theirRested: ['WALL']);
      expect(_hand(_attack(own, 'target', 'p2_leader'), .p1), 1);
      expect(_hand(_attack(own, 'plain', 'p2_leader'), .p1), 0);
      final theirs = _state(own: ['PLAIN'], theirRested: ['TARGET']);
      expect(_hand(_attack(theirs, 'plain', 'target'), .p2), 1);
      expect(_hand(_attack(theirs, 'plain', 'p2_leader'), .p2), 0);
    });

    test('to a block or an Event, once per turn for both', () {
      final state = _state(
        own: ['SPOILER', 'PLAIN'],
        theirs: ['WALL'],
        theirHand: ['PARRY'],
      );
      final attacked = _attack(state, 'plain', 'p2_leader');
      final open = _do(attacked, .p2, const DeclareBlockerAction());
      expect(_hand(open, .p1), 0);
      const parry = PlayCounterCardAction(handInstanceId: 'parry');
      expect(_hand(_do(open, .p2, parry), .p1), 1);
      final blocked = _do(
        attacked,
        .p2,
        const DeclareBlockerAction(blockerInstanceId: 'wall'),
      );
      expect(_hand(blocked, .p1), 1);
      expect(_hand(_do(blocked, .p2, parry), .p1), 1);
      // A block of its own player is none of the opponent.
      final own = _state(own: ['PLAIN'], theirs: ['SPOILER', 'WALL']);
      expect(
        _hand(
          _do(
            _attack(own, 'plain', 'p2_leader'),
            .p2,
            const DeclareBlockerAction(blockerInstanceId: 'wall'),
          ),
          .p2,
        ),
        0,
      );
    });

    test('to a life trigger that is used', () {
      final state = _state(own: ['ORACLE'], theirs: ['ORACLE']);
      final lucky = state.withBoard(
        .p2,
        state.p2.copyWith(life: [_one('LUCKY'), ...state.p2.life]),
      );
      final asked = _fight(lucky, 'p1_leader', 'p2_leader');
      expect(asked.pendingPrompt, isA<LifeTriggerPrompt>());
      GameState resolve({required bool use}) =>
          _do(asked, .p2, ResolveLifeTriggerAction(activateTrigger: use));
      expect(_hand(resolve(use: false), .p1), 0);
      expect(_hand(resolve(use: true), .p1), 1);
      // Its own player only draws for the trigger.
      expect(_hand(resolve(use: true), .p2), 1);
    });
  });

  test('the solo opponent plays with these reactions', () {
    for (final difficulty in BotDifficulty.values) {
      final bot = SoloBot(_catalog, difficulty: difficulty);
      var state = _state(
        own: ['CENSUS', 'SPOILER', 'TARGET', 'SMASHER', 'BAIT'],
        theirs: ['AVENGER', 'ORACLE', 'WALL', 'TARGET'],
        hand: ['GIANT', 'INSIGHT'],
        theirHand: ['PARRY', 'PLAIN'],
      );
      for (var i = 0; i < 80 && !state.isGameOver; i++) {
        final seat = PlayerSeat.values.firstWhere(
          (seat) => _engine.legalActions(state, seat).isNotEmpty,
        );
        state = _do(state, seat, bot.chooseAction(state, seat));
      }
      expect(state.isGameOver || state.turnNumber > 5, isTrue);
    }
  });

  test('a Stage can be trashed as a cost', () {
    final state = _state();
    final used = _use(
      state.withBoard(.p1, state.p1.copyWith(stage: _one('RELIC'))),
      'relic',
    );
    expect(used.p1.stage, isNull);
    expect(used.p1.trash.single.instanceId, 'relic');
    expect(_hand(used, .p1), 1);
  });

  test('the bot gives up what is worth less than the card it keeps', () {
    final bot = SoloBot(_catalog);
    bool? keeps(List<String> theirs, List<String> hand) {
      final state = _choose(
        _use(
          _state(
            own: ['LIFTER'],
            theirs: [...theirs, 'PLAIN'],
            theirHand: hand,
          ),
          'lifter',
        ),
        [theirs.first.toLowerCase()],
      );
      return switch (bot.chooseAction(state, .p2)) {
        ConfirmAbilityAction(:final use) => use,
        _ => null,
      };
    }

    expect(keeps(['SURVIVOR'], ['PLAIN', 'GIANT']), isTrue);
    // Its last card in hand is worth more to it.
    expect(keeps(['SURVIVOR'], ['GIANT']), isFalse);
  });

  test('cards with these abilities are written and read the same', () {
    for (final card in _catalog.byId.values) {
      final json = jsonDecode(jsonEncode(card.toJson())) as Map;
      expect(
        CardDefinition.fromJson(json.cast()).toJson(),
        card.toJson(),
        reason: card.id,
      );
    }
  });

  test('abilities that could never work are refused', () {
    for (final (ability, problem) in [
      ({'trigger': 'onCharacterKo', 'effects': _draw}, 'which cards'),
      (
        {'trigger': 'onPlay', 'effects': _draw, 'watch': _own},
        'cannot have "watch"',
      ),
      (
        {'trigger': 'onLifeLost', 'effects': _draw, 'watch': _own},
        'never happens',
      ),
      (
        {
          'trigger': 'onLifeLost',
          'effects': _draw,
          'watch': {
            'owner': 'opponent',
            'zone': 'life',
            'requiredTrait': 'Sea',
          },
        },
        'are hidden',
      ),
      ({'id': 'phase', 'trigger': 'onPlay', 'effects': _draw}, 'another id'),
      (
        {'trigger': 'onPlay', 'effects': _draw, 'by': 'effect'},
        'cannot have "by"',
      ),
      (
        {'trigger': 'onRested', 'effects': _draw, 'min': 2},
        'cannot have that "min"',
      ),
      (
        {'trigger': 'onRested', 'effects': _draw, 'from': 'hand'},
        'cannot have "from"',
      ),
      (
        {
          'trigger': 'onPlay',
          'effects': [
            {'kind': 'draw', 'perTriggerCard': true},
          ],
        },
        'perTriggerCard',
      ),
      (
        {
          'trigger': 'onCharacterLeft',
          'effects': _draw,
          'watch': {..._own, 'onlySelf': true},
        },
        'once that has left',
      ),
      ({'trigger': 'onBlockerUsed', 'effects': _draw}, 'which cards'),
      (
        {'trigger': 'onPlay', 'orTrigger': 'onPlay', 'effects': _draw},
        'orTrigger',
      ),
      (
        {'trigger': 'onPlay', 'orTrigger': 'activateMain', 'effects': _draw},
        'orTrigger',
      ),
      (
        {'trigger': 'insteadOfKo', 'orTrigger': 'onRested', 'effects': _draw},
        'orTrigger',
      ),
      (
        {'trigger': 'onPlay', 'orTrigger': 'onCharacterKo', 'effects': _draw},
        'which cards',
      ),
      (
        {
          'trigger': 'onCharacterKo',
          'watch': _own,
          'orTrigger': 'onCharacterLeft',
          'orWatch': _own,
          'effects': _draw,
        },
        'orTrigger',
      ),
      ({'trigger': 'onRested', 'orWatch': _own, 'effects': _draw}, 'orWatch'),
    ]) {
      expect(
        () => CardDefinition.fromJson(_card('BAD', ability)),
        throwsA(
          isA<ArgumentError>().having(
            (e) => '${e.message}',
            'message',
            contains(problem),
          ),
        ),
        reason: problem,
      );
    }
    // An ability can use one that starts in two ways, but not in circles.
    Map<String, Object?> both(List<Map<String, Object?>> effects) =>
        _card('BOTH', null, {
          'abilities': [
            {
              'id': 'a',
              'trigger': 'onRested',
              'orTrigger': 'onPlay',
              'effects': effects,
            },
            {
              'id': 'b',
              'trigger': 'activateMain',
              'effects': [
                {'kind': 'useAbility', 'trigger': 'onPlay'},
              ],
            },
          ],
        });
    expect(CardDefinition.fromJson(both(_draw)).abilities, hasLength(2));
    expect(
      () => CardDefinition.fromJson(
        both([
          {'kind': 'useAbility', 'trigger': 'activateMain'},
        ]),
      ),
      throwsArgumentError,
    );
    expect(
      () => CardDefinition.fromJson(
        _card('BAD', {'trigger': 'onRested', 'effects': _draw}, _event),
      ),
      throwsArgumentError,
    );
  });
}
