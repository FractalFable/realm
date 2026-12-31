import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

void main() {
  final catalog = buildDefaultCorsairCatalog();
  final engine = GameEngine(catalog);
  final bot = SoloBot(catalog);

  /// A match with every state it went through, and how to play it again.
  (List<GameState>, ReplayRecord) play(CardColor color, int seed) {
    final (p1, p2) = (buildStarterDeck(color), buildEx02StarterDeck());
    var state = engine
        .createMatch(matchId: 'm', p1Deck: p1, p2Deck: p2, seed: seed)
        .valueOrNull!;
    final states = [state];
    final actions = <ReplayActionEntry>[];
    while (!state.isGameOver) {
      final seat = engine.legalActions(state, .p1).isNotEmpty
          ? PlayerSeat.p1
          : PlayerSeat.p2;
      final action = bot.chooseAction(state, seat);
      state = engine.applyAction(state, seat, action).valueOrNull!;
      states.add(state);
      actions.add(
        ReplayActionEntry(seq: state.sequence, actor: seat, action: action),
      );
    }
    return (
      states,
      ReplayRecord(
        matchId: 'm',
        packVersion: '1',
        seed: seed,
        p1Deck: p1,
        p2Deck: p2,
        actions: actions,
      ),
    );
  }

  final (states, record) = play(.red, 4);

  MatchRecord logOf(MatchRecorder recorder) => MatchRecord(
    id: '1-m',
    mode: 'soloBot',
    difficulty: 'normal',
    p1Handle: 'Ann',
    p2Handle: 'Bot',
    startedAt: 1000,
    cards: cardsChecksum(catalog, [record.p1Deck, record.p2Deck]),
    record: record,
    steps: recorder.steps,
    problems: recorder.problems,
    result: .of(states.last),
  );

  test('a match that follows the rules has no problems', () {
    for (final color in [CardColor.red, CardColor.blue, CardColor.green]) {
      for (final seed in [1, 2, 3]) {
        final (states, _) = play(color, seed);
        final recorder = MatchRecorder(catalog, states.first);
        states.skip(1).forEach((state) => recorder.acted(state, 0));
        expect(recorder.problems.map((p) => p.text), isEmpty);
      }
    }
  });

  test('has every line of the match, with the hidden cards', () {
    final recorder = MatchRecorder(catalog, states.first);
    for (final (i, state) in states.skip(1).indexed) {
      recorder.acted(state, i * 10);
    }
    expect(recorder.steps, hasLength(record.actions.length + 1));
    expect(recorder.steps.last.at, (states.length - 2) * 10);
    expect(
      recorder.steps.expand((step) => step.log),
      states.last.log.map((entry) => entry.fullMessage),
    );
    final hand = states[3].log.firstWhere((e) => e.type == 'cardsDrawn');
    expect(hand.fullMessage, isNot(hand.message));
    expect(
      recorder.steps.expand((step) => step.log),
      contains(hand.fullMessage),
    );
  });

  test('is the same when the match is played again', () {
    final recorder = MatchRecorder(catalog, states.first);
    states.skip(1).forEach((state) => recorder.acted(state, 0));
    final again = MatchRecorder.replay(catalog, record)!;
    expect(
      [for (final step in again.steps) step.toJson()],
      [for (final step in recorder.steps) step.toJson()],
    );

    // A log that was put away goes on where it was.
    final early = MatchRecorder(catalog, states.first);
    states.skip(1).take(20).forEach((state) => early.acted(state, 0));
    final late = MatchRecorder.resume(catalog, logOf(early), states[20]);
    states.skip(21).forEach((state) => late.acted(state, 0));
    expect(
      [for (final step in late.steps) step.toJson()],
      [for (final step in again.steps) step.toJson()],
    );
  });

  test('a copy of a replay has the same checksum, and another one has not', () {
    final sum = replayChecksum(record);
    final copy = jsonDecode(
      jsonEncode(record.withCheckpoints([1]).toJson()),
    ) as Map<String, Object?>;
    expect(replayChecksum(ReplayRecord.fromJson(copy)), sum);
    final shorter = {
      ...copy,
      'checkpoints': null,
      'actions': (copy['actions']! as List<Object?>).skip(1).toList(),
    };
    expect(replayChecksum(ReplayRecord.fromJson(shorter)), isNot(sum));
  });

  test('knows whether it still goes the same', () {
    final log = logOf(MatchRecorder.replay(catalog, record)!);
    expect(log.goesTheSameWith(catalog), isTrue);

    MatchRecord changed(void Function(Map<String, Object?> json) change) {
      final json = jsonDecode(jsonEncode(log.toJson())) as Map<String, Object?>;
      change(json);
      return MatchRecord.fromJson(json);
    }

    // The last action led to something else.
    final otherEnd = changed(
      (json) => ((json['steps']! as List).last as Map)['check'] = 'other',
    );
    expect(otherEnd.goesTheSameWith(catalog), isFalse);
    // A card works in another way.
    final otherCards = changed((json) => json['cards'] = 'other');
    expect(otherCards.goesTheSameWith(catalog), isFalse);
    // Its cards are gone.
    expect(log.goesTheSameWith(buildStarterCatalog()), isFalse);
    // Steps are missing.
    final short = changed((json) => (json['steps']! as List).removeLast());
    expect(short.goesTheSameWith(catalog), isFalse);
  });

  test('keeps everything in JSON, also with others in one file', () {
    final recorder = MatchRecorder.replay(catalog, record)!
      ..failed(.refused, 'Not now.', action: const EndMainPhaseAction());
    final table = describeTable(catalog, states[30]);
    final log = logOf(recorder).withNote('It did nothing.', table);
    Map<String, Object?> sent(Map<String, Object?> json) =>
        jsonDecode(jsonEncode(json)) as Map<String, Object?>;

    final json = sent(log.toJson());
    expect(sent(MatchRecord.fromJson(json).toJson()), json);
    expect(json['note'], 'It did nothing.');
    expect(
      matchLogsFromJson(json).single.problems.single.kind,
      MatchProblemKind.refused,
    );
    final several = matchLogsFromJson(sent(matchLogsToJson([log, log])));
    expect(several, hasLength(2));
    expect(sent(several.last.toJson()), json);

    expect(
      () => MatchRecord.fromJson(record.toJson()),
      throwsA(isA<FormatException>()),
    );
    expect(
      () => MatchRecord.fromJson({...json, 'version': 2}),
      throwsA(isA<FormatException>()),
    );
  });

  test('describes the table with names, numbers, and what can be done', () {
    final state = states.firstWhere(
      (s) => s.phase == .main && s.pendingPrompt == null,
    );
    final table = describeTable(catalog, state);
    final active = table[state.activePlayer.name]! as Map<String, Object?>;
    final leader = catalog.require(
      state.boardOf(state.activePlayer).leader.cardId,
    );
    expect(active['leader'], startsWith(leader.nameWithId));
    expect(
      active['hand'],
      hasLength(state.boardOf(state.activePlayer).hand.length),
    );
    expect(active['options'], isNotEmpty);
    expect(jsonEncode(table), contains('active, '));
  });

  test('giving up while looking at a card is no problem', () {
    final state = [
      for (final color in [CardColor.red, CardColor.blue, CardColor.green])
        for (var seed = 1; seed < 6; seed++) ...play(color, seed).$1,
    ].firstWhere((s) => s.pendingPrompt is LifeTriggerPrompt);
    final seat = state.pendingPrompt!.player;
    final recorder = MatchRecorder(catalog, state)
      ..acted(
        engine.applyAction(state, seat, const ConcedeAction()).valueOrNull!,
        0,
      );
    expect(recorder.problems.map((p) => p.text), isEmpty);
  });

  test('many refused taps leave room for what matters', () {
    final recorder = MatchRecorder(catalog, states.first);
    for (var i = 0; i < 500; i++) {
      recorder.failed(.refused, '$i');
    }
    recorder.failed(.crashed, 'gone');
    expect(recorder.problems, hasLength(101));
    expect(recorder.problems.last.text, 'gone');
  });

  test('a match that cannot be checked is logged all the same', () {
    final state = states[30];
    final unknown = state.p1.copyWith(
      hand: [CardInstance(instanceId: 'x', cardId: 'NONE')],
    );
    final recorder = MatchRecorder(catalog, state)
      ..acted(
        state
            .withBoard(.p1, unknown)
            .withBoard(.p2, state.p2.copyWith(hand: unknown.hand)),
        0,
      );
    expect(recorder.steps, hasLength(2));
    expect(recorder.problems, isNotEmpty);
  });

  group('finds', () {
    final state = states[30];
    final board = state.p1;
    List<MatchProblemKind> after(GameState changed) => [
      for (final (kind, _) in findProblems(catalog, state, changed)) kind,
    ];

    test('nothing in the same match', () => expect(after(state), isEmpty));

    test('a lost card, a new one, and one in two places', () {
      final [first, ...deck] = board.deck;
      expect(after(state.withBoard(.p1, board.copyWith(deck: deck))), [
        MatchProblemKind.cards,
      ]);
      expect(
        after(
          state.withBoard(
            .p1,
            board.copyWith(
              deck: [
                ...board.deck,
                CardInstance(instanceId: 'new', cardId: first.cardId),
              ],
            ),
          ),
        ),
        [MatchProblemKind.cards],
      );
      expect(
        after(
          state.withBoard(.p1, board.copyWith(hand: [...board.hand, first])),
        ),
        [MatchProblemKind.cards],
      );
    });

    test('Energy that does not add up', () {
      expect(
        after(
          state.withBoard(
            .p1,
            board.copyWith(activeEnergy: board.activeEnergy + 1),
          ),
        ),
        [MatchProblemKind.energy],
      );
    });
  });
}
