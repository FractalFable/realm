import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';

/// Refuses every move from [refusesFrom] on.
class _BrokenEngine(super.catalog, final int refusesFrom) extends GameEngine {
  @override
  EngineResult<GameState> applyAction(
    GameState state,
    PlayerSeat player,
    GameAction action,
  ) => state.sequence >= refusesFrom
      ? throw StateError('broken')
      : super.applyAction(state, player, action);
}

void main() {
  final catalog = buildDefaultCorsairCatalog();
  final red = BotPlayer(deck: buildStarterDeck(.red));
  final blue = BotPlayer(deck: buildStarterDeck(.blue), difficulty: .tactical);

  TableCubit open({AppStorage? storage, GameEngine? engine}) {
    final cubit = TableCubit(
      catalog: catalog,
      engine: engine,
      localMatches: storage == null ? null : LocalMatchStore(storage),
      matchLogs: storage == null ? null : MatchLogStore(storage),
    );
    addTearDown(cubit.close);
    return cubit;
  }

  TableActive table(TableCubit cubit) => cubit.state as TableActive;

  Future<void> watch(TableCubit cubit, {int seed = 7}) => cubit.watchBots(
    p1: red,
    p2: blue,
    p1Handle: 'Red',
    p2Handle: 'Blue',
    seed: seed,
  );

  /// Opens a match that waits at its beginning.
  Future<TableCubit> paused({GameEngine? engine}) async {
    final cubit = open(engine: engine);
    await watch(cubit);
    cubit.pauseReplay();
    return cubit;
  }

  void playToTheEnd(TableCubit cubit) {
    while (table(cubit).replayGoesOn) {
      cubit.stepReplay(1);
    }
  }

  test('begins to play at once, and only as far as it is shown', () async {
    final cubit = open();
    await watch(cubit);
    expect(table(cubit).mode, TableMode.replay);
    expect(table(cubit).projectedState.viewer, ViewerRole.spectator);
    expect(table(cubit).replayPlaying, isTrue);
    expect(table(cubit).replayGoesOn, isTrue);
    expect(table(cubit).replayStep, 0);
    expect(table(cubit).replayTotalSteps, 0);
    cubit.pauseReplay();

    fakeAsync((async) {
      cubit.toggleReplayAutoPlay();
      async.elapse(cubit.replayStepInterval * 3);
      expect(table(cubit).replayStep, 3);
      expect(table(cubit).replayTotalSteps, 3);

      cubit.pauseReplay();
      async.elapse(cubit.replayStepInterval * 5);
      expect(table(cubit).replayStep, 3);
      expect(table(cubit).replayPlaying, isFalse);

      cubit.toggleReplayAutoPlay();
      async.elapse(cubit.replayStepInterval);
      expect(table(cubit).replayStep, 4);
      cubit.pauseReplay();
    });
  });

  test('plays to the end by itself, and then stops', () async {
    final cubit = await paused();
    fakeAsync((async) {
      cubit.toggleReplayAutoPlay();
      async.elapse(cubit.replayStepInterval * maxSimulatedActions);
      final end = table(cubit);
      expect(end.projectedState.isGameOver, isTrue);
      expect(end.replayGoesOn, isFalse);
      expect(end.replayPlaying, isFalse);
      expect(end.replayStep, end.replayTotalSteps);
      expect(end.errorBanner, isNull);
      // It is a whole replay now.
      final again = replayToStep(
        catalog,
        end.replayRecord!,
        end.replayTotalSteps!,
      ).valueOrNull!;
      expect(again.winner, end.projectedState.winner);
      expect(async.periodicTimerCount, 0);
    });
  });

  test('goes back and forward by one step', () async {
    final cubit = await paused();
    for (var i = 0; i < 12; i++) {
      cubit.stepReplay(1);
    }
    final newest = table(cubit);
    expect(newest.replayStep, 12);
    cubit.stepReplay(-1);
    expect(table(cubit).replayStep, 11);
    expect(table(cubit).replayTotalSteps, 12);
    cubit.stepReplay(1);
    // The same move again, not another one.
    expect(
      table(cubit).projectedState.toJson(),
      newest.projectedState.toJson(),
    );
    expect(table(cubit).replayRecord, same(newest.replayRecord));
    // A jump makes no new moves.
    cubit.seekReplay(500);
    expect(table(cubit).replayTotalSteps, 12);
  });

  test('goes back and forward by one turn', () async {
    final cubit = await paused();
    int turn() => table(cubit).projectedState.turnNumber;
    final starts = [0];
    for (var i = 1; i <= 4; i++) {
      cubit.stepReplayTurn();
      expect(turn(), i);
      starts.add(table(cubit).replayStep!);
    }
    cubit.stepReplay(1);
    // First to the beginning of this turn, then to the turns before.
    for (final start in starts.reversed) {
      cubit.stepReplayTurn(isBack: true);
      expect(table(cubit).replayStep, start);
    }
    cubit.stepReplayTurn(isBack: true);
    expect(table(cubit).replayStep, 0);
    // Forward again over what is known, to the same places.
    final total = table(cubit).replayTotalSteps;
    for (final start in starts.skip(1)) {
      cubit.stepReplayTurn();
      expect(table(cubit).replayStep, start);
    }
    expect(table(cubit).replayTotalSteps, total);
  });

  test('the last turn leads to the end, also in a normal replay', () async {
    final cubit = await paused();
    for (var i = 0; i < 200 && table(cubit).replayGoesOn; i++) {
      cubit.stepReplayTurn();
    }
    final end = table(cubit);
    expect(end.projectedState.isGameOver, isTrue);
    cubit.stepReplayTurn();
    expect(table(cubit).replayStep, end.replayStep);

    final other = open();
    await other.loadReplay(record: end.replayRecord!);
    other.setReplayViewer(.spectator, openHands: true);
    expect(table(other).replayGoesOn, isFalse);
    var turns = 0;
    while (table(other).replayStep != table(other).replayTotalSteps) {
      other.stepReplayTurn();
      turns++;
    }
    expect(turns, greaterThan(3));
    expect(table(other).projectedState.toJson(), end.projectedState.toJson());
    other.stepReplayTurn(isBack: true);
    expect(
      table(other).projectedState.turnNumber,
      end.projectedState.turnNumber,
    );
  });

  test('the same seed gives the same match', () async {
    final records = <ReplayRecord>[];
    for (final seed in [7, 7, 8]) {
      final cubit = open();
      await watch(cubit, seed: seed);
      playToTheEnd(cubit);
      records.add(table(cubit).replayRecord!);
    }
    expect(records[0].toJson(), records[1].toJson());
    expect(records[0].toJson(), isNot(records[2].toJson()));
  });

  test('leaves the unfinished match of the player alone', () async {
    final storage = MemoryAppStorage();
    final cubit = open(storage: storage);
    await cubit.startSoloBot(playerDeck: red.deck, seed: 3);
    final logs = cubit.matchLogIds.length;
    await watch(cubit);
    playToTheEnd(cubit);
    expect(cubit.matchLogIds, hasLength(logs));
    await cubit.reset();
    expect(await cubit.resumeLocalMatch(.soloBot), isTrue);
    expect(table(cubit).projectedState.matchId, 'solo_3');
  });

  test('says so when a move fails, and what was played stays', () async {
    final cubit = await paused(engine: _BrokenEngine(catalog, 4));
    playToTheEnd(cubit);
    final stuck = table(cubit);
    expect(stuck.errorBanner, contains('mistake in the app'));
    expect(stuck.replayPlaying, isFalse);
    expect(stuck.replayTotalSteps, greaterThan(0));
    cubit.stepReplay(-1);
    expect(table(cubit).replayStep, stuck.replayTotalSteps! - 1);
  });

  test('the player can take the place of a bot and come back', () async {
    final cubit = await paused();
    for (var i = 0; i < 3; i++) {
      cubit.stepReplayTurn();
    }
    final step = table(cubit).replayStep!;
    cubit
      ..setReplayViewer(.p1)
      ..playFromHere();
    expect(table(cubit).isTry, isTrue);
    expect(cubit.botDifficulty, BotDifficulty.tactical);
    expect(table(cubit).p1Handle, 'Red');
    expect(table(cubit).p2Handle, 'Blue (Bot)');

    await cubit.backToReplay();
    expect(table(cubit).replayStep, step);
    expect(table(cubit).replayGoesOn, isTrue);
    cubit.stepReplay(1);
    expect(table(cubit).replayStep, step + 1);

    cubit
      ..setReplayViewer(.p2)
      ..playFromHere();
    expect(cubit.botDifficulty, BotDifficulty.standard);
    expect(table(cubit).p1Handle, 'Red (Bot)');
  });

  test('shows both hands, one of them, or none', () async {
    final cubit = await paused();
    void expectHands({required bool p1, required bool p2}) {
      final ProjectedGameState(p1: red, p2: blue) = table(cubit).projectedState;
      expect(red.visibleHand?.length, p1 ? red.handCount : null);
      expect(blue.visibleHand?.length, p2 ? blue.handCount : null);
      expect(table(cubit).hasOpenHands, p1 && p2);
    }

    expectHands(p1: true, p2: true);
    for (final (viewer, isOpen, p1, p2) in const [
      (ViewerRole.p1, false, true, false),
      (ViewerRole.p2, false, false, true),
      (ViewerRole.spectator, false, false, false),
      (ViewerRole.spectator, true, true, true),
    ]) {
      cubit.setReplayViewer(viewer, openHands: isOpen);
      expectHands(p1: p1, p2: p2);
      // It stays so with new moves, back, and by turn.
      cubit.stepReplayTurn();
      expectHands(p1: p1, p2: p2);
      cubit.stepReplay(-1);
      expectHands(p1: p1, p2: p2);
      cubit
        ..seekReplay(0)
        ..stepReplayTurn();
      expectHands(p1: p1, p2: p2);
      cubit.playFromHere();
      expect(table(cubit).isTry, isTrue);
      expect(table(cubit).hasOpenHands, isFalse);
      await cubit.backToReplay();
      expectHands(p1: p1, p2: p2);
    }
  });

  test('another replay begins with closed hands', () async {
    final cubit = await paused();
    cubit.stepReplayTurn();
    await cubit.loadReplay(record: table(cubit).replayRecord!);
    expect(table(cubit).projectedState.p1.visibleHand, isNull);
    expect(table(cubit).projectedState.p2.visibleHand, isNull);
  });

  test('a match that begins afterwards has nothing of it', () async {
    final cubit = await paused();
    await cubit.startSoloBot(playerDeck: red.deck, seed: 3);
    expect(table(cubit).replayGoesOn, isFalse);
    cubit
      ..stepReplay(1)
      ..stepReplayTurn();
    expect(table(cubit).mode, TableMode.soloBot);
  });
}
