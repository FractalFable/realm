import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

import 'small_match.dart';

/// Takes one Energy, and gives itself the power of the attacker.
Map<String, Object?> _mimic(String id, {bool optional = true}) => card(
  id,
  ability: {
    'trigger': 'onOpponentAttack',
    if (optional) 'optional': true,
    'costs': [
      {'kind': 'returnEnergy', 'amount': 1},
    ],
  },
  effects: [
    {
      'kind': 'modifyPower',
      'target': itself,
      'delta': 1000,
      'duration': 'thisTurn',
    },
  ],
);

Map<String, Object?> _onAttack(
  String id,
  List<Map<String, Object?>> effects, {
  Map<String, Object?> more = const {},
}) => card(
  id,
  ability: {'trigger': 'onOpponentAttack', ...more},
  effects: effects,
);

final _match = SmallMatch([
  _mimic('MIMIC'),
  _mimic('MUST', optional: false),
  _onAttack('DRAWER', drawOne),
  _onAttack('OTHER', drawOne),
  _onAttack(
    'POOR',
    drawOne,
    more: {
      'conditions': [
        {'kind': 'handAtMost', 'count': 0},
      ],
    },
  ),
  // Whatever happens, it happens again.
  for (final id in ['PING', 'PONG'])
    card(
      id,
      ability: {'trigger': 'onKO'},
      effects: [
        {
          'kind': 'playCard',
          'target': at('trash', 'self', {'onlySelf': true}),
          'minTargets': 1,
        },
        {'kind': 'koAll', 'target': at('character')},
      ],
    ),
  card(
    'MAYBE',
    ability: {'trigger': 'onKO', 'optional': true},
    effects: drawOne,
  ),
  card(
    'BOMB',
    effects: [
      {'kind': 'koAll', 'target': at('character', 'opponent')},
    ],
  ),
  card(
    'NEWS',
    effects: drawOne,
    ability: {'trigger': 'onPlay'},
    more: {'type': 'event', 'power': null, 'cost': 1},
  ),
  card(
    'READER',
    ability: {
      'trigger': 'onEventPlayed',
      'optional': true,
      'watch': {'owner': 'self', 'zone': 'trash'},
    },
    effects: drawOne,
  ),
]);

GameState _attacked(List<String> theirs) =>
    _match.attack(_match.state(theirs: theirs), 'p1_leader', 'p2_leader');

List<String>? _asked(GameState state) => switch (state.pendingPrompt) {
  final ConfirmAbilityPrompt prompt => [
    for (final t in prompt.all) t.sourceInstanceId,
  ],
  _ => null,
};

GameState _first(GameState state, int index) =>
    _match.act(state, ConfirmAbilityAction(use: true, index: index));

void main() {
  test('the player picks which of two copies goes first', () {
    final asked = _attacked(['MIMIC', 'MIMIC']);
    expect(asked.pendingPrompt!.player, PlayerSeat.p2);
    expect(_asked(asked), ['mimic', 'mimic2']);
    var next = _first(asked, 1);
    while (next.pendingPrompt is SelectTargetsPrompt) {
      next = _match.choose(next, [_match.choices(next).first]);
    }
    expect(_match.power(next, 'mimic'), 5000);
    expect(_match.power(next, 'mimic2'), 6000);
    // Then the other one, which can still be refused.
    expect(_asked(next), ['mimic']);
    final done = _match.answer(next, yes: false);
    expect(done.pendingPrompt, isNull);
    expect(done.pendingTriggers, isEmpty);
    expect(_match.power(done, 'mimic'), 5000);
  });

  test('no to the first one asks about the others, and no to all does not', () {
    final asked = _attacked(['MIMIC', 'MIMIC', 'MIMIC']);
    expect(_asked(_match.answer(asked, yes: false)), ['mimic2', 'mimic3']);
    final none = _match.act(
      asked,
      const ConfirmAbilityAction(use: false, all: true),
    );
    expect(none.pendingPrompt, isNull);
    expect(none.pendingTriggers, isEmpty);
    expect(none.p2.energyDeck, 5);
    expect(none.log.where((e) => e.type == 'abilityDeclined'), hasLength(3));
  });

  test('one that has to happen can wait, but not be refused', () {
    final asked = _attacked(['MUST', 'MIMIC']);
    expect(_asked(asked), ['must', 'mimic']);
    for (final wrong in const [
      ConfirmAbilityAction(use: false),
      ConfirmAbilityAction(use: true),
      ConfirmAbilityAction(use: true, index: 2),
      ConfirmAbilityAction(use: true, index: -1),
      ConfirmAbilityAction(use: true, all: true),
      ConfirmAbilityAction(use: false, index: 1),
    ]) {
      expect(
        _match.engine.applyAction(asked, .p2, wrong).errorOrNull?.code,
        RuleErrorCode.promptRequired,
        reason: '${wrong.toJson()}',
      );
    }
    expect(
      [for (final a in _match.engine.legalActions(asked, .p2)) a.toJson()],
      [
        {'kind': 'confirmAbility', 'use': true, 'index': 0},
        {'kind': 'confirmAbility', 'use': true, 'index': 1},
      ],
    );
    final rest = _match.act(
      asked,
      const ConfirmAbilityAction(use: false, all: true),
    );
    expect(
      rest.log.where((e) => e.type == 'abilityDeclined').single.message,
      contains('MIMIC'),
    );
    expect(_match.power(rest, 'mimic'), 5000);
  });

  test('nobody is asked if the order makes no difference', () {
    final plain = _attacked(['DRAWER', 'OTHER', 'DRAWER']);
    expect(plain.pendingPrompt, isNull);
    expect(plain.p2.hand, hasLength(3));
    // Twice the same.
    expect(_asked(_attacked(['MUST', 'MUST'])), isNull);
    // One that looks at the hand does make one.
    final poor = _attacked(['DRAWER', 'POOR']);
    expect(_asked(poor), ['drawer', 'poor']);
    expect(_first(poor, 0).p2.hand, hasLength(1));
    expect(_first(poor, 1).p2.hand, hasLength(2));
  });

  test('what reacts to an Event waits until the Event is done', () {
    final next = _match.play(
      _match.state(mine: ['READER'], hand: ['NEWS']),
      'news',
    );
    expect(next.p1.hand, hasLength(1));
    expect(_asked(next), ['reader']);
  });

  test('cards that start each other forever stop, whatever comes first', () {
    var next = _match.use(
      _match.state(mine: ['BOMB'], theirs: ['PING', 'PONG']),
      'bomb',
    );
    var questions = 0;
    while (next.pendingPrompt != null) {
      expect(++questions, lessThan(2000));
      next = _match.act(
        next,
        _match.engine.legalActions(next, next.pendingPrompt!.player).last,
      );
    }
    expect(questions, greaterThan(0));
    expect(next.log.any((e) => e.type == 'abilitiesStopped'), isTrue);
    expect(next.abilitySteps, 0);
  });

  test('they stop also if one that is optional waits all the time', () {
    for (final chosen in [1, 2]) {
      var next = _match.use(
        _match.state(mine: ['BOMB'], theirs: ['MAYBE', 'PING', 'PONG']),
        'bomb',
      );
      expect(_asked(next)?.first, 'maybe');
      var questions = 0;
      while (next.pendingPrompt != null) {
        final others = (next.pendingPrompt! as ConfirmAbilityPrompt).others;
        expect(++questions, lessThan(2000));
        next = others.isEmpty
            ? _match.answer(next, yes: false)
            : _first(next, chosen.clamp(0, others.length));
      }
      expect(next.log.any((e) => e.type == 'abilitiesStopped'), isTrue);
    }
  });

  test('a match from before players chose the order goes the same way', () {
    for (final (theirs, answers) in [
      // The first one happened by itself, and the answer was for the second.
      (['MUST', 'MIMIC'], [true]),
      (['MUST', 'MIMIC'], [false]),
      (['MIMIC', 'MIMIC'], [false, true]),
      (['MIMIC', 'MUST', 'OTHER'], [true]),
    ]) {
      var old = _attacked(theirs);
      final before = old.sequence;
      for (final yes in answers) {
        old = _match.engine
            .replayAction(old, .p2, ConfirmAbilityAction(use: yes))
            .valueOrNull!;
      }
      expect(old.sequence, before + answers.length);
      final after = _match.engine
          .replayAction(old, .p2, const PassCounterStepAction())
          .valueOrNull!;
      expect(after.pendingPrompt, isNull, reason: '$theirs');
      expect(after.pendingTriggers, isEmpty);
      final used = answers.where((yes) => yes).length;
      final forced = theirs.where((id) => id == 'MUST').length;
      expect(after.p2.energyDeck, 5 + used + forced, reason: '$theirs');
    }
    // What is wrong stays so.
    final asked = _attacked(['MUST', 'MIMIC']);
    expect(
      _match.engine
          .replayAction(asked, .p1, const EndMainPhaseAction())
          .errorOrNull,
      isNotNull,
    );
  });

  test('only the player who chooses sees the question, also when sent', () {
    final asked = _attacked(['MIMIC', 'MUST']);
    ProjectedPrompt? seen(PlayerSeat seat) => ProjectedGameState.fromJson(
      (jsonDecode(
        jsonEncode(projectGameState(asked, seat == .p1 ? .p1 : .p2).toJson()),
      ) as Map).cast(),
    ).pendingPrompt;
    expect(seen(.p1), isA<WaitingOnOpponentPrompt>());
    final prompt = (seen(.p2)! as VisiblePrompt).prompt as ConfirmAbilityPrompt;
    expect(prompt.toJson(), asked.pendingPrompt!.toJson());
    expect(prompt.all, hasLength(2));
    for (final action in const [
      ConfirmAbilityAction(use: true, index: 3),
      ConfirmAbilityAction(use: false, all: true),
    ]) {
      expect(GameAction.fromJson(action.toJson()).toJson(), action.toJson());
    }
  });

  test('the bots answer', () {
    final asked = _attacked(['MUST', 'MIMIC', 'OTHER']);
    for (final action in [
      SoloBot(_match.catalog).chooseAction(asked, .p2),
      PlanningBot(_match.catalog).chooseAction(asked, .p2),
    ]) {
      expect(_match.engine.applyAction(asked, .p2, action).errorOrNull, isNull);
      expect(
        moveInWords(_match.catalog, asked, action),
        startsWith('first use the ability of '),
      );
    }
  });
}
