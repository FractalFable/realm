import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';

void main() {
  late MemoryAppStorage storage;
  final catalog = buildDefaultCorsairCatalog();
  final red = buildStarterDeck(.red);

  setUp(() => storage = MemoryAppStorage());

  TableCubit open() {
    final cubit = TableCubit(
      catalog: catalog,
      localMatches: LocalMatchStore(storage),
      matchLogs: MatchLogStore(storage),
    );
    addTearDown(cubit.close);
    return cubit;
  }

  TableActive table(TableCubit cubit) => cubit.state as TableActive;

  GameState stateOf(ReplayRecord record, [int? step]) =>
      replayToStep(catalog, record, step ?? record.actions.length).valueOrNull!;

  /// Plays [count] actions of [seat] the way a bot would.
  Future<void> play(
    TableCubit cubit,
    int count, {
    PlayerSeat seat = .p1,
  }) async {
    for (var i = 0; i < count; i++) {
      final state = stateOf(cubit.localReplayRecord!);
      if (state.isGameOver) return;
      await cubit.submitAction(SoloBot(catalog).chooseAction(state, seat));
      expect(table(cubit).errorBanner, isNull);
    }
  }

  /// A finished match against the bot, and a step in the middle where [seat]
  /// has to do something in their turn.
  Future<(ReplayRecord, int)> playedMatch(
    TableCubit cubit, {
    PlayerSeat seat = .p1,
  }) async {
    await cubit.startSoloBot(
      playerDeck: red,
      botDeck: buildEx02StarterDeck(),
      difficulty: .tactical,
      seed: 5,
      playerHandle: 'Ana',
      botHandle: 'Solo Bot (Tactical)',
    );
    await play(cubit, 30);
    await cubit.concede();
    final record = cubit.localReplayRecord!;
    final step = [
      for (final (i, entry) in record.actions.indexed)
        if (i > 20 && entry.actor == seat && entry.action is EndMainPhaseAction)
          i,
    ].first;
    return (record, step);
  }

  test('goes on from the step that is shown, and back to it', () async {
    final cubit = open();
    final (record, step) = await playedMatch(cubit);
    await cubit.openLocalReplay(initialStep: step);
    final replay = table(cubit);
    expect(cubit.canPlayFromHere, isTrue);

    cubit.playFromHere();
    final begun = table(cubit);
    expect(begun.mode, TableMode.soloBot);
    expect(begun.isTry, isTrue);
    expect(begun.triedFrom, step);
    expect(begun.isInteractive, isTrue);
    expect(begun.p2Handle, 'Solo Bot (Tactical)');
    expect(cubit.botDifficulty, BotDifficulty.tactical);
    // The same cards, also those that nobody sees.
    expect(
      matchChecksum(stateOf(cubit.localReplayRecord!)),
      matchChecksum(stateOf(record, step)),
    );
    expect(begun.projectedState.toJson(), replay.projectedState.toJson());

    await play(cubit, 4);
    final tried = cubit.localReplayRecord!;
    expect(tried.actions.length, greaterThan(step));
    expect(
      [for (final entry in tried.actions.take(step)) entry.toJson()],
      [for (final entry in record.actions.take(step)) entry.toJson()],
    );
    expect(table(cubit).triedFrom, step);

    cubit.tryAgain();
    expect(table(cubit).triedFrom, step);
    expect(table(cubit).projectedState.toJson(), begun.projectedState.toJson());

    await cubit.backToReplay();
    expect(table(cubit).mode, TableMode.replay);
    expect(table(cubit).isTry, isFalse);
    expect(table(cubit).replayStep, step);
    expect(
      table(cubit).projectedState.toJson(),
      replay.projectedState.toJson(),
    );
    // The review of the match knows it by this.
    expect(table(cubit).replayRecord, same(replay.replayRecord));
    expect(cubit.canPlayFromHere, isTrue);
  });

  test('goes on with both sides, and against the bot the next time', () async {
    final cubit = open();
    final (record, step) = await playedMatch(cubit);
    await cubit.openLocalReplay(initialStep: step);
    final (red, blue) = soloSideNames(record.p1Deck, record.p2Deck);

    void expectBothSides() {
      final shown = table(cubit);
      expect(shown.mode, TableMode.bothSides);
      expect(shown.triedFrom, step);
      expect(shown.ownSeat, isNull);
      // "Ana" and "Solo Bot" would say who plays.
      expect((shown.p1Handle, shown.p2Handle), (red, blue));
      expect(
        matchChecksum(stateOf(cubit.localReplayRecord!)),
        matchChecksum(stateOf(record, step)),
      );
    }

    cubit.playFromHere(bothSides: true);
    expectBothSides();
    // The other side waits for the player.
    final seats = <PlayerSeat>{};
    for (var i = 0; i < 25; i++) {
      final state = stateOf(cubit.localReplayRecord!);
      if (state.isGameOver) break;
      final seat = table(cubit).bottomSeat;
      expect(seat, state.waitsFor);
      seats.add(seat);
      final before = cubit.localReplayRecord!.actions.length;
      await cubit.submitAction(SoloBot(catalog).chooseAction(state, seat));
      expect(cubit.localReplayRecord!.actions.length, before + 1);
    }
    expect(seats, {PlayerSeat.p1, PlayerSeat.p2});
    cubit.tryAgain();
    expectBothSides();
    expect(cubit.markMoment(), isTrue);
    cubit.backToCheckpoint(cubit.checkpoints.single);
    expectBothSides();

    await cubit.backToReplay();
    expect(table(cubit).ownSeat, isNotNull);
    expect(table(cubit).p1Handle, 'Ana');
    cubit.playFromHere(bothSides: false);
    expect(table(cubit).mode, TableMode.soloBot);
    expect(table(cubit).p2Handle, 'Solo Bot (Tactical)');
    expect(cubit.botDifficulty, BotDifficulty.tactical);
    // Who plays now decides, also at a checkpoint of the other try.
    cubit.backToCheckpoint(cubit.checkpoints.single);
    expect(table(cubit).mode, TableMode.soloBot);
  });

  test('two people keep their names when one plays both sides', () async {
    final (record, step) = await playedMatch(open(), seat: .p2);
    final cubit = open();
    await cubit.loadReplay(
      record: record,
      p1Handle: 'Ana',
      p2Handle: 'Bo',
      viewer: .p2,
      initialStep: step,
    );
    cubit.playFromHere(bothSides: true);
    expect(table(cubit).mode, TableMode.bothSides);
    expect(table(cubit).bottomHandle, 'Bo');
    expect(table(cubit).topHandle, 'Ana');
  });

  test('goldfish only passes again, unless one plays both sides', () async {
    final cubit = open();
    await cubit.startGoldfish(playerDeck: red, seed: 5);
    await play(cubit, 6);
    await cubit.concede();
    final log = cubit.matchLog()!;
    await cubit.loadPlayedMatch(log);
    expect(cubit.replayIsGoldfish, isTrue);
    cubit
      ..seekReplay(4)
      ..playFromHere(bothSides: false);
    expect(table(cubit).mode, TableMode.goldfish);
    expect(table(cubit).p1Handle, 'You');
    expect(table(cubit).p2Handle, 'Goldfish');
    await cubit.backToReplay();
    cubit.playFromHere(bothSides: true);
    expect(table(cubit).mode, TableMode.bothSides);
  });

  test('goes on from a step of a kept match at once', () async {
    final cubit = open();
    await cubit.startGoldfish(playerDeck: red, seed: 5);
    await play(cubit, 6);
    await cubit.concede();
    final log = cubit.matchLog()!;
    for (var i = 0; i < 2; i++) {
      await cubit.tryPlayedMatch(log, 4);
      expect(table(cubit).isTry, isTrue);
      expect(table(cubit).triedFrom, 4);
      // The opponent may already have passed after them.
      expect(
        cubit.localReplayRecord!.actions.take(4),
        log.record.actions.take(4),
      );
      expect(table(cubit).mode, TableMode.goldfish);
    }
  });

  test('the bot keeps its style in a try, and in the next one', () async {
    final (record, step) = await playedMatch(open());
    final cubit = open();
    await cubit.loadReplay(
      record: record,
      viewer: .p1,
      initialStep: step,
      difficulty: .planning,
      style: .aggressive,
    );
    for (var i = 0; i < 2; i++) {
      cubit.playFromHere();
      expect(table(cubit).isTry, isTrue);
      expect(cubit.botStyle, BotStyle.aggressive);
      await cubit.backToReplay();
    }

    // It is gone with the next replay, whose bot has none.
    await cubit.loadReplay(record: record, viewer: .p1, initialStep: step);
    cubit.playFromHere();
    expect(cubit.botStyle, BotStyle.balanced);
  });

  test('a try leaves nothing behind, and keeps what was there', () async {
    final (record, step) = await playedMatch(open());
    // An unfinished match waits while an older one is looked at.
    final waiting = open();
    await waiting.startSoloBot(playerDeck: red, seed: 8);
    await play(waiting, 3);
    final kept = {...storage.texts};

    final cubit = open();
    await cubit.loadReplay(
      record: record,
      viewer: .p1,
      initialStep: step,
      difficulty: .standard,
    );
    cubit.playFromHere();
    await play(cubit, 3);
    expect(cubit.markMoment(), isTrue);
    // A report is still possible.
    expect(cubit.matchLog(note: 'Odd')?.mode, MatchRecord.tryMode);
    await cubit.concede();
    expect(table(cubit).projectedState.isGameOver, isTrue);
    expect(table(cubit).isTry, isTrue);
    expect(cubit.canPlayAgain, isFalse);
    expect(storage.texts, kept);
    expect(await open().resumeLocalMatch(.soloBot), isTrue);
  });

  test('the next match is a normal one again', () async {
    final cubit = open();
    final (_, step) = await playedMatch(cubit);
    await cubit.openLocalReplay(initialStep: step);
    cubit.playFromHere();
    await cubit.startSoloBot(playerDeck: red, seed: 9);
    expect(table(cubit).isTry, isFalse);
    await play(cubit, 2);
    expect(cubit.matchLog()?.mode, 'soloBot');
    expect(LocalMatchStore(storage).load(.soloBot)?.record.seed, 9);
    // There is nothing to go back to.
    final now = cubit.state;
    cubit.tryAgain();
    await cubit.backToReplay();
    expect(cubit.state, now);
  });

  test('Player 2 of a match between people plays against a bot', () async {
    final (record, step) = await playedMatch(open(), seat: .p2);
    final cubit = open();
    await cubit.loadReplay(
      record: record,
      p1Handle: 'Ana',
      p2Handle: 'Ben',
      viewer: .p2,
      initialStep: step,
    );
    cubit.playFromHere();
    expect(table(cubit).bottomHandle, 'Ben');
    expect(table(cubit).topHandle, 'Ana (Bot)');
    expect(table(cubit).isInteractive, isTrue);
    expect(cubit.botDifficulty, BotDifficulty.planning);
    await play(cubit, 3, seat: .p2);
    final actors = {
      for (final entry in cubit.localReplayRecord!.actions.skip(step))
        entry.actor,
    };
    expect(actors, {PlayerSeat.p1, PlayerSeat.p2});
    await cubit.concede();
    expect(table(cubit).projectedState.winner, PlayerSeat.p1);
    await cubit.backToReplay();
    expect(table(cubit).p1Handle, 'Ana');
    expect(table(cubit).projectedState.viewer, ViewerRole.p2);
  });

  test('whoever takes the side of the bot changes places with it', () async {
    final cubit = open();
    final (_, step) = await playedMatch(cubit, seat: .p2);
    await cubit.openLocalReplay(viewer: .p2, initialStep: step);
    cubit.playFromHere();
    expect(table(cubit).bottomSeat, PlayerSeat.p2);
    expect(table(cubit).bottomHandle, 'Ana');
    expect(table(cubit).topHandle, 'Solo Bot (Tactical)');
    await cubit.backToReplay();
    expect(table(cubit).p1Handle, 'Ana');
  });

  test('from a step of the opponent, the bot goes on first', () async {
    final cubit = open();
    final (record, _) = await playedMatch(cubit);
    final step = record.actions.lastIndexWhere((entry) => entry.actor == .p2);
    await cubit.openLocalReplay(initialStep: step);
    cubit.playFromHere();
    expect(table(cubit).isInteractive, isTrue);
    expect(cubit.localReplayRecord!.actions.length, greaterThan(step));
  });

  test('practice goes on as practice', () async {
    final cubit = open();
    await cubit.startGoldfish(playerDeck: red, seed: 7);
    await play(cubit, 6);
    await cubit.openLocalReplay(initialStep: 3);
    cubit.playFromHere();
    expect(table(cubit).mode, TableMode.goldfish);
    expect(table(cubit).p2Handle, 'Goldfish');
  });

  test(
    'a checkpoint leads back once the match is over, which counts',
    () async {
      final cubit = open();
      await cubit.startSoloBot(playerDeck: red, seed: 5, playerHandle: 'Ana');
      await play(cubit, 12);
      expect(cubit.markMoment(), isTrue);
      expect(cubit.markMoment(), isTrue);
      final point = cubit.checkpoints.single;
      final before = table(cubit).projectedState.toJson();
      expect(
        point.lifeOf(table(cubit).bottomSeat),
        table(cubit).bottomBoard.life.length,
      );

      // Not while the match that counts goes on.
      expect(cubit.canGoBackToCheckpoint, isFalse);
      final now = cubit.state;
      cubit.backToCheckpoint(point);
      expect(cubit.state, now);

      await play(cubit, 5);
      await cubit.concede();
      final played = cubit.localReplayRecord!.toJson();
      final kept = {...storage.texts};
      expect(cubit.canGoBackToCheckpoint, isTrue);
      cubit.backToCheckpoint(point);
      expect(table(cubit).isTry, isTrue);
      expect(table(cubit).projectedState.toJson(), before);

      // One more in the try, and back to each of them, at any time.
      await play(cubit, 3);
      expect(cubit.markMoment(), isTrue);
      final second = table(cubit).projectedState.toJson();
      expect(cubit.checkpoints, hasLength(2));
      await play(cubit, 2);
      cubit.backToCheckpoint(cubit.checkpoints.last);
      expect(table(cubit).projectedState.toJson(), second);
      await cubit.concede();
      cubit.backToCheckpoint(cubit.checkpoints.first);
      expect(table(cubit).projectedState.toJson(), before);

      // The match is as it was, and so is its replay.
      expect(storage.texts, kept);
      await cubit.backToReplay();
      expect(table(cubit).replayRecord!.toJson(), played);
      expect(table(cubit).replayStep, point.replayStep);
      cubit.playFromHere();
      expect(cubit.checkpoints, hasLength(2));

      await cubit.startSoloBot(playerDeck: red, seed: 6);
      expect(cubit.checkpoints, isEmpty);
    },
  );

  test('the bot keeps its style after a checkpoint, and in a replay', () async {
    final cubit = open();
    await cubit.startSoloBot(
      playerDeck: red,
      difficulty: .planning,
      style: .careful,
      seed: 5,
    );
    await play(cubit, 2);
    cubit.markMoment();
    await cubit.concede();
    cubit.backToCheckpoint(cubit.checkpoints.first);
    expect(table(cubit).isTry, isTrue);
    expect(cubit.botStyle, BotStyle.careful);

    await cubit.backToReplay();
    cubit.playFromHere();
    expect(table(cubit).isTry, isTrue);
    expect(cubit.botDifficulty, BotDifficulty.planning);
    expect(cubit.botStyle, BotStyle.careful);
  });

  test('a checkpoint is for the side on which it was set', () async {
    final cubit = open();
    await cubit.startSoloBot(playerDeck: red, seed: 5, playerHandle: 'Ana');
    await play(cubit, 12);
    cubit.markMoment();
    await play(cubit, 5);
    await cubit.concede();
    await cubit.openLocalReplay(viewer: .p2, initialStep: 9);
    cubit.playFromHere();
    expect(table(cubit).bottomSeat, PlayerSeat.p2);
    cubit.markMoment();

    cubit.backToCheckpoint(cubit.checkpoints.first);
    expect(table(cubit).bottomSeat, PlayerSeat.p1);
    expect(table(cubit).bottomHandle, 'Ana');
    cubit.backToCheckpoint(cubit.checkpoints.last);
    expect(table(cubit).bottomSeat, PlayerSeat.p2);
    expect(table(cubit).bottomHandle, 'Ana');
  });

  test('checkpoints are still there after a reload', () async {
    final before = open();
    await before.startSoloBot(playerDeck: red, seed: 5);
    expect(before.markMoment(), isTrue);
    await play(before, 9);
    expect(before.markMoment(), isTrue);
    await play(before, 2);

    final after = open();
    expect(await after.resumeLocalMatch(.soloBot), isTrue);
    expect(
      [for (final point in after.checkpoints) point.start.toJson()],
      [for (final point in before.checkpoints) point.start.toJson()],
    );
    expect(after.checkpoints, hasLength(2));
    // Marked again, it is still the same one.
    expect(after.markMoment(), isTrue);
    expect(after.markMoment(), isTrue);
    expect(after.checkpoints, hasLength(3));
    await after.concede();
    // The end is for a report only.
    expect(after.markMoment(), isTrue);
    expect(after.checkpoints, hasLength(3));
    after.backToCheckpoint(after.checkpoints.first);
    expect(table(after).isPlaying, isTrue);
  });

  test('nothing goes on from the end of a match', () async {
    final cubit = open();
    expect(cubit.canPlayFromHere, isFalse);
    final (record, _) = await playedMatch(cubit);
    expect(cubit.canPlayFromHere, isFalse);
    await cubit.openLocalReplay(initialStep: record.actions.length);
    expect(cubit.canPlayFromHere, isFalse);
    final now = cubit.state;
    cubit.playFromHere();
    expect(cubit.state, now);
  });
}
