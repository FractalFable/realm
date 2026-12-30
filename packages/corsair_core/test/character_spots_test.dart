import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

import 'small_match.dart';

void main() {
  final match = SmallMatch([
    card('NEW', more: {'cost': 0}),
    card('ALSO', more: {'cost': 0}),
    card(
      'KO',
      effects: [
        {
          'kind': 'koTarget',
          'target': at('character'),
          'minTargets': 1,
          'maxTargets': 1,
        },
      ],
      more: {'cost': 0},
    ),
    card(
      'CALL',
      effects: [
        {'kind': 'playCard', 'target': at('hand'), 'maxTargets': 1},
      ],
    ),
  ]);

  /// The ID of the Character on each of the five spots.
  List<String?> spots(BoardView board) => [
    for (var i = 0; i < 5; i++) board.characterOn(i)?.instanceId,
  ];

  GameState playTo(GameState state, String id, int spot, {String? trash}) =>
      match.act(
        state,
        PlayCardAction(
          handInstanceId: 'h_$id',
          spot: spot,
          trashCharacterInstanceId: trash,
        ),
      );

  RuleErrorCode? refusal(GameState state, PlayCardAction action) =>
      match.engine.applyAction(state, .p1, action).errorOrNull?.code;

  test('a Character stays on its spot when another one leaves', () {
    var state = match.state(
      mine: ['PLAIN', 'KO', 'PLAIN'],
      hand: ['NEW', 'ALSO'],
    );
    expect(spots(state.p1), ['plain', 'ko', 'plain2', null, null]);
    state = match.choose(match.use(state, 'ko'), ['plain']);
    expect(spots(state.p1), [null, 'ko', 'plain2', null, null]);
    // The rules still see them in the order in which they were played.
    expect(idsOf(state.p1.characters), ['ko', 'plain2']);

    // Nobody chooses: the first free spot, and then the next one.
    state = match.play(state, 'new');
    expect(spots(state.p1), ['h_new', 'ko', 'plain2', null, null]);
    expect(idsOf(state.p1.characters), ['ko', 'plain2', 'h_new']);
    state = match.play(state, 'also');
    expect(spots(state.p1), ['h_new', 'ko', 'plain2', 'h_also', null]);
  });

  test('a player chooses any free spot', () {
    final state = match.state(mine: ['PLAIN'], hand: ['NEW', 'ALSO']);
    var next = playTo(state, 'new', 4);
    expect(spots(next.p1), ['plain', null, null, null, 'h_new']);
    next = playTo(next, 'also', 2);
    expect(spots(next.p1), ['plain', null, 'h_also', null, 'h_new']);
    for (final spot in [0, 5, -1]) {
      expect(
        refusal(state, PlayCardAction(handInstanceId: 'h_new', spot: spot)),
        RuleErrorCode.invalidTarget,
      );
    }
  });

  test('on a full board, a new Character takes the spot that gets free', () {
    final state = match.state(mine: List.filled(5, 'PLAIN'), hand: ['NEW']);
    final next = match.act(
      state,
      const PlayCardAction(
        handInstanceId: 'h_new',
        trashCharacterInstanceId: 'plain3',
      ),
    );
    final wanted = ['plain', 'plain2', 'h_new', 'plain4', 'plain5'];
    expect(spots(next.p1), wanted);
    expect(spots(playTo(state, 'new', 2, trash: 'plain3').p1), wanted);
    expect(
      refusal(
        state,
        const PlayCardAction(
          handInstanceId: 'h_new',
          trashCharacterInstanceId: 'plain3',
          spot: 1,
        ),
      ),
      RuleErrorCode.invalidTarget,
    );
  });

  test('an effect plays a Character to the first free spot', () {
    var state = match.state(mine: ['PLAIN'], hand: ['CALL', 'NEW']);
    state = playTo(state, 'call', 3);
    state = match.use(state, 'h_call');
    expect(spots(state.p1), ['plain', 'h_new', null, 'h_call', null]);
  });

  test('both players see the same spots, also through JSON', () {
    final state = playTo(
      match.state(mine: ['PLAIN'], hand: ['NEW'], theirs: ['PLAIN']),
      'new',
      3,
    );
    for (final viewer in [ViewerRole.p1, ViewerRole.p2]) {
      final seen = ProjectedGameState.fromJson(
        jsonDecode(jsonEncode(projectGameState(state, viewer).toJson()))
            as Map<String, Object?>,
      );
      expect(spots(seen.p1), ['plain', null, null, 'h_new', null]);
      expect(spots(seen.p2), ['plain2', null, null, null, null]);
    }
  });

  test('a board of an older server has its Characters in a row', () {
    final state = playTo(match.state(hand: ['NEW']), 'new', 3);
    final json = projectGameState(state, .p1).p1.toJson();
    for (final said in [
      null,
      <int>[],
      [-1],
      [0, 1],
    ]) {
      final board = ProjectedPlayerBoard.fromJson({
        ...json,
        'characterSpots': said,
      });
      expect(board.characterSpots, [0]);
    }
  });

  test('the chosen spot is part of a recorded action', () {
    const action = PlayCardAction(handInstanceId: 'h_new', spot: 3);
    final read = GameAction.fromJson(action.toJson());
    expect((read as PlayCardAction).spot, 3);
    const without = PlayCardAction(handInstanceId: 'h_new');
    expect(without.toJson().containsKey('spot'), isFalse);
  });
}
