import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

void main() {
  final catalog = buildDefaultCorsairCatalog();
  final review = MatchLogReview(catalog);

  /// A match between two bots, up to [most] actions.
  MatchRecord play(
    int seed, {
    int most = 2000,
    BotDifficulty second = .tactical,
  }) {
    final engine = GameEngine(catalog);
    final (p1, p2) = (buildStarterDeck(.red), buildEx02StarterDeck());
    var state = engine
        .createMatch(matchId: 'm$seed', p1Deck: p1, p2Deck: p2, seed: seed)
        .valueOrNull!;
    final recorder = MatchRecorder(catalog, state);
    final actions = <ReplayActionEntry>[];
    while (!state.isGameOver && actions.length < most) {
      final seat = engine.legalActions(state, .p1).isNotEmpty
          ? PlayerSeat.p1
          : PlayerSeat.p2;
      final action = SoloBot(
        catalog,
        difficulty: seat == .p1 ? .novice : second,
      ).chooseAction(state, seat);
      state = engine.applyAction(state, seat, action).valueOrNull!;
      actions.add(
        ReplayActionEntry(seq: state.sequence, actor: seat, action: action),
      );
      recorder.acted(state, actions.length * 1500);
    }
    return MatchRecord(
      id: 'log-$seed',
      // Another part of the app gives its own name.
      mode: 'voyage',
      difficulty: 'tactical',
      p1Handle: 'Ann',
      p2Handle: 'Bot',
      startedAt: 0,
      cards: cardsChecksum(catalog, [p1, p2]),
      record: ReplayRecord(
        matchId: 'm$seed',
        packVersion: '1',
        seed: seed,
        p1Deck: p1,
        p2Deck: p2,
        actions: actions,
      ),
      steps: recorder.steps,
      problems: recorder.problems,
      result: .of(state),
    );
  }

  MatchRecord changed(MatchRecord log, Map<String, Object?> fields) =>
      MatchRecord.fromJson({...log.toJson(), ...fields});

  test('the transcript has each line with its step and time', () {
    final log = changed(play(1, most: 30), {
      'note': 'It is stuck.',
      'problems': [
        const MatchProblem(
          step: 3,
          kind: .refused,
          text: 'Not now.',
          action: EndMainPhaseAction(),
        ).toJson(),
      ],
    });
    final lines = MatchLogReview.transcript(log);
    expect(lines.first, 'log-1: P1 is Ann, P2 is Bot');
    expect(lines[1], 'Began 1970-01-01T00:00:00.000Z');
    expect(lines[2], 'The player says: It is stuck.');
    expect(lines, contains(startsWith('#30 0:45  ')));
    expect(
      lines,
      contains(
        allOf(startsWith('#3 0:04  !! refused: Not now.'), endsWith('}')),
      ),
    );
    expect(lines.length, 4 + log.steps.expand((step) => step.log).length);
  });

  test('the transcript has versions, marks, and what the bot compared', () {
    final log = play(1, most: 30);
    final steps = [for (final step in log.steps) step.toJson()];
    steps[4] = {
      ...steps[4],
      'bot': const BotThoughts(
        why: .compared,
        moves: [
          ConsideredMove('end the phase', chance: .6125, score: 15.3),
          ConsideredMove('go first', chance: .5, score: 12),
        ],
      ).toJson(),
    };
    final lines = MatchLogReview.transcript(
      changed(log, {
        'steps': steps,
        'versions': [
          const MatchVersions(
            step: 0,
            app: '1.0.0',
            pack: 'red',
            packVersion: '3',
            packRevision: 'abc',
          ).toJson(),
          const MatchVersions(
            step: 9,
            app: null,
            pack: 'red',
            packVersion: '3',
            packRevision: null,
          ).toJson(),
        ],
        'marks': [
          const MatchMark(step: 4, at: 6000, table: {'turn': 2}).toJson(),
        ],
      }),
    );
    expect(lines.sublist(2, 5), [
      'App 1.0.0, cards red 3 (abc)',
      'From #9: App of an unknown version, cards red 3',
      'The player marked #4 in turn 2 at 0:06.',
    ]);
    expect(
      lines,
      containsAllInOrder([
        '#4 0:06  ~ The bot compared:',
        '#4 0:06  ~   61.3% (15.30) end the phase',
        '#4 0:06  ~   50.0% (12.00) go first',
        '#4 0:06  ${log.steps[4].log.first}',
        '#4 0:06  >> The player marked this moment.',
      ]),
    );
  });

  test('the same rules give no problem, and others are noticed', () {
    final log = play(1);
    expect(review.problems([log, play(2, most: 0)]), isEmpty);
    expect(
      review.problems([
        changed(log, {'steps': const <Object?>[]}),
      ]).single,
      startsWith('log-1 #0: goes another way now.'),
    );

    final steps = [for (final step in log.steps) step.toJson()];
    steps[9] = {...steps[9], 'check': 'other'};
    final other = changed(log, {'steps': steps});
    expect(
      review.problems([other]).single,
      'log-1 #9: goes another way now. Its cards are the same, so the rules '
      'have changed.',
    );
    expect(
      review.problems([
        changed(other, {'cards': 'x'}),
      ]).single,
      endsWith(
        'A card of its decks has changed since then, or is missing here.',
      ),
    );
  });

  test('says where the bot plays otherwise', () {
    final log = play(1);
    final moves = review.otherMoves(log);
    expect(moves, isNotEmpty);
    for (final move in moves) {
      expect(move.seat, PlayerSeat.p1);
      expect(log.steps[move.step].log.first, move.played);
      expect(move.bot, isNotEmpty);
    }
    expect(review.otherMoves(log, seats: {.p2}), isEmpty);

    // Nothing is known after the match has gone another way.
    final steps = [for (final step in log.steps) step.toJson()];
    final cut = moves[moves.length ~/ 2].step;
    steps[cut] = {...steps[cut], 'check': 'other'};
    expect(
      review.otherMoves(changed(log, {'steps': steps})).map((m) => m.step),
      [
        for (final move in moves)
          if (move.step < cut) move.step,
      ],
    );

    // Two people play online, and a novice sits at both seats here.
    final online = play(1, second: .novice);
    expect(
      review.otherMoves(online).map((m) => m.seat),
      everyElement(PlayerSeat.p1),
    );
    expect(
      review
          .otherMoves(changed(online, {'mode': 'casual', 'difficulty': null}))
          .map((m) => m.seat)
          .toSet(),
      {...PlayerSeat.values},
    );
  });

  test('a chosen place for a Character is no other move', () {
    final log = play(1);
    final states = review.replay(log);
    final record = log.record.toJson();
    var chosen = 0;
    final placed = changed(log, {
      'record': {
        ...record,
        'actions': [
          for (final (i, entry) in log.record.actions.indexed)
            switch (entry.action) {
              PlayCardAction(:final handInstanceId)
                  when entry.actor == .p2 &&
                      states[i + 1].p2.characters.length >
                          states[i].p2.characters.length =>
                ReplayActionEntry(
                  seq: entry.seq,
                  actor: entry.actor,
                  action: PlayCardAction(
                    handInstanceId: handInstanceId,
                    spot: (chosen++).isEven
                        ? states[i].p2.firstFreeSpot
                        : [4, 3, 2, 1, 0].firstWhere(
                            (spot) => states[i].p2.characterOn(spot) == null,
                          ),
                  ),
                ).toJson(),
              _ => entry.toJson(),
            },
        ],
      },
    });
    expect(chosen, greaterThan(0));
    expect(review.replay(placed), hasLength(states.length));
    expect(review.otherMoves(placed, seats: {.p2}), isEmpty);
  });

  test('counts who wins, with which Leaders and cards', () {
    final logs = [for (var seed = 1; seed <= 6; seed++) play(seed)];
    final lines = review.statistics([...logs, play(7, most: 10)]);
    expect(lines.first, '7 matches, 6 finished');
    final wins = logs.where((log) => log.result!.winner == .p1).length;
    final red = catalog.require(logs.first.record.p1Deck.leaderId);
    expect(
      lines,
      contains(
        '  ${red.nameWithId}: won $wins of 6 (${(100 * wins / 6).round()}%)',
      ),
    );
    expect(lines, contains(startsWith('Who went first: won ')));
    final played = lines.sublist(
      lines.indexOf('Cards when played:') + 1,
      lines.indexOf('Cards when in the deck:'),
    );
    expect(played, isNotEmpty);
    expect(played, everyElement(matches(r' \(\w+-\d+\): won \d+ of \d+ ')));

    final old = changed(logs.first, {
      'steps': const <Object?>[
        {'at': 0, 'check': 'x', 'log': <String>[]},
      ],
    });
    expect(
      review.statistics([old]),
      contains('Only by deck and result, as they go another way today: 1'),
    );

    // The same match before and after its end, practice with nobody, a match of one
    // person with both sides, and a try from a moment of a replay.
    expect(
      review.statistics([
        ...logs,
        play(1, most: 10),
        logs.first,
        changed(play(8), {'mode': 'goldfish'}),
        changed(play(10), {'mode': 'bothSides'}),
        changed(play(9), {'mode': MatchRecord.tryMode}),
      ]),
      review.statistics(logs),
    );
    expect(review.statistics([play(7, most: 10)]), [
      '1 matches, none of them finished.',
    ]);
  });

  test('a log of a match that cannot be played any more still counts', () {
    final log = play(1);
    final record = log.record.toJson();
    Map<String, Object?> noTurns() => {...log.result!.toJson(), 'turns': 0};

    // A card of the deck is gone, so the match cannot even begin.
    final gone = changed(log, {
      'steps': const <Object?>[],
      'result': noTurns(),
      'record': {
        ...record,
        'p1Deck': {...log.record.p1Deck.toJson(), 'leaderId': 'GONE-001'},
      },
    });
    expect(MatchRecorder.replay(catalog, gone.record), isNull);
    expect(review.problems([gone]), hasLength(1));

    // The fourth action is refused.
    final actions = [...record['actions']! as List<Object?>];
    actions[3] = ReplayActionEntry(
      seq: 4,
      actor: log.record.actions[3].actor,
      action: const PlayCardAction(handInstanceId: 'nothing'),
    ).toJson();
    final refused = changed(log, {
      'record': {...record, 'actions': actions},
    });
    final again = MatchRecorder.replay(catalog, refused.record)!;
    expect(again.steps, hasLength(4));
    expect(again.problems.single.kind, MatchProblemKind.changed);
    expect(again.problems.single.step, 3);
    expect(again.problems.single.action, isA<PlayCardAction>());
    final cut = changed(refused, {
      'steps': [for (final step in again.steps) step.toJson()],
      'problems': [for (final p in again.problems) p.toJson()],
      'result': noTurns(),
    });
    expect(
      review.problems([cut]).last,
      'log-1 #4: goes another way now. It already did when this log was made.',
    );
    for (final log in [gone, cut]) {
      final lines = review.statistics([log]);
      expect(lines, contains(startsWith('Only by deck and result')));
      expect(lines, isNot(contains(startsWith('Turns on average'))));
    }

    // Plays through, but somebody else wins.
    final winner = log.result!.winner!;
    final other = changed(log, {
      'result': {...log.result!.toJson(), 'winner': winner.opponent.name},
    });
    expect(
      review.statistics([other]),
      contains(startsWith('Only by deck and result')),
    );
  });

  test('a damaged log is told apart from a mistake of the app', () {
    for (final damage in [
      {'steps': null},
      {
        'steps': [
          {
            'at': 0,
            'check': 'x',
            'log': [1],
          },
        ],
      },
      {
        'result': <String, Object?>{'winner': 'p9', 'turns': 1},
      },
      {'mode': 3},
    ]) {
      expect(
        () => matchLogsFromJson({...play(1, most: 3).toJson(), ...damage}),
        throwsFormatException,
      );
    }
  });
}
