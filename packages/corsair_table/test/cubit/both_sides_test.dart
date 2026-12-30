import 'dart:async';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:corsair_table/src/ui/match_end_dialog.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';

void main() {
  late MemoryAppStorage storage;
  final catalog = buildDefaultCorsairCatalog();
  final red = buildStarterDeck(.red);
  final blue = buildStarterDeck(.blue);

  setUp(() => storage = MemoryAppStorage());

  TableCubit open({Duration step = Duration.zero}) {
    final cubit = TableCubit(
      catalog: catalog,
      localMatches: LocalMatchStore(storage),
      matchLogs: MatchLogStore(storage),
      opponentStepInterval: step,
    );
    addTearDown(cubit.close);
    return cubit;
  }

  TableActive table(TableCubit cubit) => cubit.state as TableActive;

  GameState stateOf(TableCubit cubit) {
    final record = cubit.localReplayRecord!;
    return replayToStep(catalog, record, record.actions.length).valueOrNull!;
  }

  Future<void> start(TableCubit cubit, {int seed = 7}) => cubit.startBothSides(
    firstDeck: red,
    secondDeck: blue,
    firstHandle: 'Red',
    secondHandle: 'Blue',
    seed: seed,
  );

  /// Does what a bot would for whoever has to decide.
  Future<void> act(TableCubit cubit) async {
    final state = stateOf(cubit);
    final seat = state.waitsFor!;
    await cubit.submitAction(SoloBot(catalog).chooseAction(state, seat));
  }

  test('whoever has to decide sits at the bottom, to the very end', () async {
    final cubit = open();
    await start(cubit);
    expect(cubit.localReplayRecord!.terms.choosers, {...PlayerSeat.values});
    final actors = <PlayerSeat>{};
    final defenders = <PlayerSeat>{};
    while (!table(cubit).projectedState.isGameOver) {
      final state = stateOf(cubit);
      final shown = table(cubit);
      final seat = state.waitsFor!;
      expect(shown.mode, TableMode.bothSides);
      expect(shown.bottomSeat, seat);
      expect(shown.isInteractive, isTrue);
      expect(shown.ownSeat, isNull);
      expect(shown.bottomBoard.visibleHand, isNotNull);
      expect(
        shown.legalHints,
        TableLegalHints.fromLegalActions(
          GameEngine(catalog).legalActions(state, seat),
        ),
      );
      actors.add(seat);
      if (shown.isViewerDefending) defenders.add(seat);
      final count = cubit.localReplayRecord!.actions.length;
      await act(cubit);
      expect(table(cubit).errorBanner, isNull);
      // Nobody else does anything.
      final actions = cubit.localReplayRecord!.actions;
      expect(actions, hasLength(count + 1));
      expect(actions.last.actor, seat);
    }
    expect(actors, {...PlayerSeat.values});
    expect(defenders, {...PlayerSeat.values});
    expect(cubit.canPlayAgain, isTrue);
  });

  test('shows what was done before the table turns', () {
    fakeAsync((async) {
      final cubit = open(step: const Duration(seconds: 1));
      unawaited(start(cubit));
      async.flushMicrotasks();
      var turns = 0;
      for (var i = 0; i < 40; i++) {
        final before = table(cubit);
        unawaited(act(cubit));
        async.flushMicrotasks();
        final after = table(cubit);
        expect(after.bottomSeat, before.bottomSeat);
        final next = stateOf(cubit).waitsFor;
        expect(after.projectedState.sequence, stateOf(cubit).sequence);
        expect(after.opponentActing, next != before.bottomSeat);
        if (after.opponentActing) {
          turns++;
          expect(after.isInteractive, isFalse);
          // A tap that comes too late does nothing.
          final count = cubit.localReplayRecord!.actions.length;
          unawaited(act(cubit));
          async.flushMicrotasks();
          expect(cubit.localReplayRecord!.actions, hasLength(count));
          turns.isEven
              ? cubit.skipOpponentSteps()
              : async.elapse(const Duration(seconds: 1));
          expect(table(cubit).bottomSeat, next);
          expect(table(cubit).isInteractive, isTrue);
          expect(table(cubit).errorBanner, isNull);
        }
      }
      expect(turns, greaterThan(4));
      // No timer turns it again later.
      final seen = table(cubit);
      async.elapse(const Duration(seconds: 5));
      expect(table(cubit), seen);
    });
  });

  test('goes on after a reload, at any time', () async {
    await start(open());
    for (var i = 0; i < 30; i++) {
      final next = open();
      expect(next.canResumeLocalMatch(.soloBot), isFalse);
      expect(await next.resumeLocalMatch(.bothSides), isTrue);
      final shown = table(next);
      expect(shown.mode, TableMode.bothSides);
      expect(shown.p1Handle, 'Red');
      expect(shown.p2Handle, 'Blue');
      expect(shown.bottomSeat, stateOf(next).waitsFor);
      expect(next.localReplayRecord!.actions, hasLength(i));
      await act(next);
    }
  });

  test('leaves the unfinished match against the bot alone', () async {
    final cubit = open();
    await cubit.startSoloBot(playerDeck: red, seed: 3);
    await start(cubit);
    await act(cubit);
    expect(open().canResumeLocalMatch(.soloBot), isTrue);
    expect(open().canResumeLocalMatch(.bothSides), isTrue);
  });

  test('the side at the bottom concedes, and nobody gets a result', () async {
    for (final seat in PlayerSeat.values) {
      final cubit = open();
      await start(cubit);
      while (table(cubit).bottomSeat != seat) {
        await act(cubit);
      }
      await cubit.concede();
      final end = table(cubit);
      expect(end.projectedState.winner, seat.opponent);
      expect(end.bottomSeat, seat);
      expect(matchEndTitle(end), '${end.handleOf(seat.opponent)} won');
      expect(
        matchEndReason(end, catalog.words),
        '${end.handleOf(seat)} conceded.',
      );
      expect(cubit.canResumeLocalMatch(.bothSides), isFalse);
      // It says nothing about how good a player or a deck of theirs is.
      expect(PlayedResult.of(cubit.matchLog()!), isNull);
    }
  });

  test('another one has the same decks and names, and other cards', () async {
    final cubit = open();
    await start(cubit);
    await cubit.concede();
    await cubit.playAgain();
    final record = cubit.localReplayRecord!;
    expect(table(cubit).mode, TableMode.bothSides);
    expect(table(cubit).p1Handle, 'Red');
    expect(record.p1Deck.leaderId, red.leaderId);
    expect(record.p2Deck.leaderId, blue.leaderId);
    expect(record.seed, isNot(7));
    expect(record.actions, isEmpty);
  });

  test('its replay knows no "you", and goes on with both sides', () async {
    final cubit = open();
    await start(cubit);
    for (var i = 0; i < 12; i++) {
      await act(cubit);
    }
    final step = cubit.localReplayRecord!.actions.length;
    await cubit.concede();
    final log = cubit.matchLog()!;
    Future<void> check(TableCubit cubit) async {
      expect(table(cubit).mode, TableMode.replay);
      expect(table(cubit).ownSeat, isNull);
      cubit.seekReplay(step);
      expect(table(cubit).ownSeat, isNull);
      cubit.playFromHere();
      expect(table(cubit).mode, TableMode.bothSides);
      expect(table(cubit).p1Handle, 'Red');
      expect(table(cubit).p2Handle, 'Blue');
      expect(table(cubit).bottomSeat, stateOf(cubit).waitsFor);
    }

    await cubit.openLocalReplay();
    await check(cubit);
    // The same from the list of the matches that were played.
    final later = open();
    await later.loadReplay(
      record: log.record,
      p1Handle: log.p1Handle,
      p2Handle: log.p2Handle,
      viewer: .p1,
      hadBothSides: true,
    );
    await check(later);
    await later.backToReplay();

    // Or against the bot, from the log alone, as after an import.
    final imported = open();
    await imported.loadPlayedMatch(log);
    expect(table(imported).ownSeat, isNull);
    for (final cubit in [later, imported]) {
      cubit
        ..seekReplay(step)
        ..playFromHere(bothSides: false);
      expect(table(cubit).mode, TableMode.soloBot);
      expect(table(cubit).ownSeat, PlayerSeat.p1);
      expect(table(cubit).p1Handle, 'Red');
      expect(table(cubit).p2Handle, 'Blue (Bot)');
      expect(cubit.botDifficulty, BotDifficulty.planning);
      await cubit.backToReplay();
      expect(table(cubit).ownSeat, isNull);
    }
  });

  test('goes back to a checkpoint with both sides', () async {
    final cubit = open();
    await start(cubit);
    while (table(cubit).projectedState.turnNumber < 3 ||
        table(cubit).bottomSeat != PlayerSeat.p2) {
      await act(cubit);
    }
    final marked = table(cubit);
    expect(cubit.markMoment(), isTrue);
    await act(cubit);
    await cubit.concede();
    final checkpoint = cubit.checkpoints.single;
    expect(checkpoint.p1Life, marked.projectedState.p1.life.length);
    expect(checkpoint.p2Life, marked.projectedState.p2.life.length);

    cubit.backToCheckpoint(checkpoint);
    expect(table(cubit).isTry, isTrue);
    expect(table(cubit).mode, TableMode.bothSides);
    expect(table(cubit).p1Handle, 'Red');
    expect(table(cubit).p2Handle, 'Blue');
    expect(
      table(cubit).projectedState.toJson(),
      marked.projectedState.toJson(),
    );
    for (var i = 0; i < 20; i++) {
      if (table(cubit).projectedState.isGameOver) break;
      expect(table(cubit).bottomSeat, stateOf(cubit).waitsFor);
      await act(cubit);
    }
  });
}
