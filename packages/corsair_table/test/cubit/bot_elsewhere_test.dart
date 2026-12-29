import 'dart:async';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:corsair_table/src/ui/table_effects.dart' show timeToRead;
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';

/// No timers, because those of a widget test do not run by themselves.
Future<void> _settle() async {
  for (var i = 0; i < 20; i++) {
    await null;
  }
}

/// A bot on another thread, which answers when the test lets it.
class _Elsewhere implements BotThinker {
  _Elsewhere(CardCatalog catalog) : _bot = MatchBot(catalog);

  final MatchBot _bot;
  final open = <(BotMove Function(), Completer<BotMove>)>[];
  int asked = 0;
  bool isClosed = false;

  @override
  Future<BotMove> decide(ReplayRecord record, PlayerSeat seat, BotKind kind) {
    asked++;
    final answer = Completer<BotMove>();
    open.add((() => _bot.decideIn(record, seat, kind), answer));
    return answer.future;
  }

  /// Answers the oldest question.
  Future<void> answer() async {
    final (move, answer) = open.removeAt(0);
    answer.complete(move());
    await _settle();
  }

  /// Answers until nobody asks any more.
  Future<void> finish() async {
    while (open.isNotEmpty) {
      await answer();
    }
  }

  Future<void> fail() async {
    open.removeAt(0).$2.completeError(StateError('lost'));
    await _settle();
  }

  @override
  void close() => isClosed = true;
}

void main() {
  final catalog = buildDefaultCorsairCatalog();
  final (red, blue) = (buildStarterDeck(.red), buildStarterDeck(.blue));
  late MemoryAppStorage storage;
  late List<_Elsewhere> threads;

  setUp(() {
    storage = MemoryAppStorage();
    threads = [];
  });

  TableActive table(TableCubit cubit) => cubit.state as TableActive;
  Map<String, Object?> played(TableCubit cubit) =>
      cubit.localReplayRecord!.toJson();

  TableCubit open({
    Duration interval = Duration.zero,
    bool isElsewhere = true,
  }) {
    final cubit = TableCubit(
      catalog: catalog,
      localMatches: isElsewhere ? LocalMatchStore(storage) : null,
      matchLogs: isElsewhere ? MatchLogStore(storage) : null,
      opponentStepInterval: interval,
      openBotThinker: isElsewhere
          ? (catalog) {
              final thread = _Elsewhere(catalog);
              threads.add(thread);
              return thread;
            }
          : null,
    );
    addTearDown(cubit.close);
    return cubit;
  }

  Future<void> begin(TableCubit cubit, {int seed = 5}) => cubit.startSoloBot(
    playerDeck: red,
    botDeck: blue,
    difficulty: .planning,
    seed: seed,
  );

  /// What the player does next: attack and play like a bot, or end the turn.
  GameAction next(TableCubit cubit) {
    final record = cubit.localReplayRecord!;
    final state = replayToStep(
      catalog,
      record,
      record.actions.length,
    ).valueOrNull!;
    return SoloBot(catalog).chooseAction(state, state.waitsFor!);
  }

  /// Plays until the bot has something to think about in its own turn.
  Future<void> untilBotTurn(TableCubit cubit) async {
    await threads.last.finish();
    for (var i = 0; i < 200; i++) {
      if (table(cubit).opponentActing &&
          table(cubit).projectedState.activePlayer == .p2 &&
          table(cubit).projectedState.pendingPrompt == null) {
        return;
      }
      await threads.last.finish();
      cubit.skipOpponentSteps();
      if (table(cubit).isInteractive) await cubit.submitAction(next(cubit));
    }
    fail('The bot had no turn.');
  }

  test('a match goes as if the bot thought at the table', () async {
    final direct = open(isElsewhere: false);
    final cubit = open();
    await begin(direct);
    await begin(cubit);
    await threads.single.finish();
    for (var i = 0; i < 120; i++) {
      expect(played(cubit), played(direct), reason: 'action $i');
      expect(
        table(cubit).projectedState.toJson(),
        table(direct).projectedState.toJson(),
      );
      expect(table(cubit).opponentActing, isFalse);
      if (table(direct).projectedState.isGameOver) break;
      final action = next(direct);
      await direct.submitAction(action);
      await cubit.submitAction(action);
      await threads.single.finish();
    }
    // The private log says the same about the thoughts of the bot, too.
    final (log, other) = (cubit.matchLog()!, direct.matchLog()!);
    expect(log.steps.length, greaterThan(100));
    expect(
      [for (final step in log.steps) step.bot?.toJson()],
      [for (final step in other.steps) step.bot?.toJson()],
    );
    expect(log.problems, isEmpty);
  });

  test('the player sees what they did while the bot thinks', () async {
    final cubit = open();
    await begin(cubit);
    await untilBotTurn(cubit);
    final before = played(cubit);
    expect(table(cubit).isInteractive, isFalse);
    // Nothing that the player does counts now.
    await cubit.submitAction(const EndMainPhaseAction());
    expect(played(cubit), before);
    await threads.single.finish();
    expect(table(cubit).opponentActing, isFalse);
    expect(played(cubit), isNot(before));
  });

  test('a player who gives up does not wait, and no move comes late', () async {
    final cubit = open();
    await begin(cubit);
    await untilBotTurn(cubit);
    await cubit.submitAction(const ConcedeAction());
    expect(table(cubit).projectedState.winner, PlayerSeat.p2);
    final end = played(cubit);
    await threads.single.finish();
    expect(played(cubit), end);
    expect(cubit.canResumeLocalMatch(.soloBot), isFalse);
    expect(cubit.matchLog()!.problems, isEmpty);
  });

  test('a late move does nothing to another match', () async {
    final cubit = open();
    await begin(cubit);
    await untilBotTurn(cubit);
    final late = threads.single.open.length;
    await begin(cubit, seed: 9);
    final fresh = played(cubit);
    for (var i = 0; i < late; i++) {
      await threads.single.answer();
    }
    expect(played(cubit), fresh);
    await threads.single.finish();
    expect(cubit.localReplayRecord!.seed, 9);
    expect(threads, hasLength(1));
  });

  test('the bot makes the same moves after a reload', () async {
    final cubit = open();
    await begin(cubit);
    await untilBotTurn(cubit);
    // One move is made, and the page closes before the next.
    await threads.single.answer();
    expect(threads.single.open, isNotEmpty);

    final again = open();
    expect(await again.resumeLocalMatch(.soloBot), isTrue);
    expect(table(again).opponentActing, isTrue);
    await threads.last.finish();
    await threads.first.finish();
    expect(played(again), played(cubit));
    expect(table(again).isInteractive, isTrue);
  });

  test('the player can have the other side in a try', () async {
    final direct = open(isElsewhere: false);
    final cubit = open();
    for (final table in [direct, cubit]) {
      await begin(table);
      if (threads.isNotEmpty) await threads.single.finish();
      await table.submitAction(next(table));
      if (threads.isNotEmpty) await threads.single.finish();
      await table.openLocalReplay(viewer: .p2);
      table.playFromHere();
    }
    await threads.last.finish();
    for (var i = 0; i < 12; i++) {
      expect(table(cubit).bottomSeat, PlayerSeat.p2);
      expect(table(cubit).isInteractive, isTrue);
      final action = next(direct);
      await direct.submitAction(action);
      await cubit.submitAction(action);
      await threads.last.finish();
      expect(played(cubit), played(direct), reason: 'action $i');
    }
    expect(threads.last.asked, greaterThan(5));
    // The replay needs no thread, so it closed the first.
    expect([for (final thread in threads) thread.isClosed], [true, false]);
  });

  test('leaving the table closes the thread', () async {
    final cubit = open();
    await begin(cubit);
    await untilBotTurn(cubit);
    await cubit.reset();
    expect(threads.single.isClosed, isTrue);
    await threads.single.finish();
    expect(cubit.state, isA<TableIdle>());
    await begin(cubit);
    expect(threads, hasLength(2));
    await cubit.close();
    expect(threads.last.isClosed, isTrue);
    await threads.last.finish();
  });

  test('the bot thinks at the table if the thread fails', () async {
    final direct = open(isElsewhere: false);
    final cubit = open();
    final errors = <Object>[];
    unawaited(
      runZonedGuarded(() async {
        await begin(direct);
        await begin(cubit);
      }, (error, _) => errors.add(error)),
    );
    await _settle();
    while (threads.single.open.isNotEmpty) {
      await threads.single.fail();
    }
    expect(played(cubit), played(direct));
    expect(cubit.matchLog()!.problems, isEmpty);
  });

  test('the player gets their hand before the thread is ready', () async {
    var chose = 0;
    for (var seed = 1; seed < 9; seed++) {
      final direct = open(isElsewhere: false);
      final cubit = open();
      await begin(direct, seed: seed);
      await begin(cubit, seed: seed);
      final first = cubit.localReplayRecord!.actions.firstOrNull;
      if (first?.actor != PlayerSeat.p2) continue;
      chose++;
      expect(first!.action, isA<ChooseTurnOrderAction>());
      expect(table(cubit).bottomBoard.handCount, greaterThan(0));
      await threads.last.finish();
      expect(played(cubit), played(direct));
    }
    expect(chose, greaterThan(0));
  });

  test('other levels need no thread', () async {
    final cubit = open();
    await cubit.startSoloBot(playerDeck: red, botDeck: blue);
    expect(threads, isEmpty);
    expect(table(cubit).opponentActing, isFalse);
  });

  group('step by step', () {
    const interval = Duration(milliseconds: 900);

    testWidgets('a move is shown when it is there, but not too soon', (
      tester,
    ) async {
      final cubit = open(interval: interval);
      await begin(cubit);
      await untilBotTurn(cubit);
      final thread = threads.single;
      int shown() => table(cubit).projectedState.sequence;
      final own = shown();
      // The bot is slower than the steps.
      await tester.pump(interval * 3);
      expect(shown(), own);
      await thread.answer();
      final first = shown();
      expect(first, greaterThan(own));
      // And now it is faster.
      await thread.finish();
      expect(shown(), first);
      await tester.pump(interval - const Duration(milliseconds: 1));
      expect(shown(), first);
      // Cards that it reveals take longer to read.
      var waits = 0;
      for (var i = 0; i < 60 && table(cubit).opponentActing; i++) {
        final before = shown();
        final state = table(cubit).projectedState;
        await tester.pump(interval * (1 + waits));
        waits = 0;
        final toRead = timeToRead(state, table(cubit).projectedState);
        if (toRead > Duration.zero) {
          waits = (toRead.inMilliseconds / interval.inMilliseconds).ceil() - 1;
        }
        expect(shown() > before || !table(cubit).opponentActing, isTrue);
      }
      expect(table(cubit).isInteractive, isTrue);
      expect(shown(), cubit.localReplayRecord!.actions.last.seq);
    });

    /// A turn of the bot, in which it makes some moves and then one that ends
    /// the match. Says for each new state of the table whether it is over.
    Future<List<bool>> untilOver(
      WidgetTester tester,
      TableCubit cubit, {
      required bool skips,
    }) async {
      await begin(cubit);
      final thread = threads.single;
      // Three moves in a row, and it still thinks about another.
      for (var made = 0; made < 3 || thread.open.isEmpty;) {
        if (thread.open.isNotEmpty) {
          await thread.answer();
          made++;
        } else {
          cubit.skipOpponentSteps();
          await cubit.submitAction(next(cubit));
          made = 0;
        }
      }
      if (skips) cubit.skipOpponentSteps();
      // The next step is not due yet.
      await tester.pump(const Duration(milliseconds: 100));
      final heard = <bool>[];
      final watch = cubit.stream.listen(
        (_) => heard.add(cubit.localOutcome!.projectedState.isGameOver),
      );
      addTearDown(watch.cancel);
      expect(cubit.canResumeLocalMatch(.soloBot), isTrue);
      thread.open.removeAt(0).$2.complete(const BotMove(ConcedeAction()));
      await _settle();
      return heard;
    }

    testWidgets('a mode hears at once that the bot has ended the match', (
      tester,
    ) async {
      final cubit = open(interval: interval);
      expect(await untilOver(tester, cubit, skips: false), [true]);
      expect(cubit.canResumeLocalMatch(.soloBot), isFalse);
      // That was one step, and the others take their time.
      var steps = 0;
      while (table(cubit).opponentActing) {
        final shown = table(cubit).projectedState.sequence;
        await tester.pump(interval - const Duration(milliseconds: 1));
        expect(table(cubit).projectedState.sequence, shown);
        await tester.pump(const Duration(milliseconds: 1));
        expect(table(cubit).projectedState.sequence, greaterThan(shown));
        steps++;
      }
      expect(steps, greaterThan(1));
      expect(table(cubit).projectedState.winner, PlayerSeat.p1);
    });

    testWidgets('also after the player has skipped', (tester) async {
      final cubit = open(interval: interval);
      expect(await untilOver(tester, cubit, skips: true), [true]);
      expect(table(cubit).opponentActing, isFalse);
      expect(table(cubit).projectedState.winner, PlayerSeat.p1);
      expect(cubit.canResumeLocalMatch(.soloBot), isFalse);
    });

    testWidgets('skipping while it thinks shows the outcome at once', (
      tester,
    ) async {
      final cubit = open(interval: interval);
      await begin(cubit);
      await untilBotTurn(cubit);
      await threads.single.answer();
      cubit.skipOpponentSteps();
      expect(table(cubit).opponentActing, isTrue);
      expect(
        table(cubit).projectedState.sequence,
        cubit.localReplayRecord!.actions.last.seq,
      );
      await threads.single.finish();
      expect(table(cubit).isInteractive, isTrue);
    });
  });
}
