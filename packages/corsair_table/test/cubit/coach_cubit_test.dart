import 'dart:async';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:corsair_table/src/cubit/coach_cubit.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';

import '../fake_coach.dart';

void main() {
  final catalog = buildDefaultCorsairCatalog();
  final red = buildStarterDeck(.red);
  final blue = buildStarterDeck(.blue);
  late MemoryAppStorage storage;
  late List<FakeCoach> opened;
  late TableCubit table;

  setUp(() {
    storage = MemoryAppStorage();
    opened = [];
    table = TableCubit(catalog: catalog);
    addTearDown(table.close);
  });

  CoachCubit open({bool isOn = true, OpenCoach? how}) {
    if (isOn) storage.write('coach', 'on');
    final cubit = CoachCubit(
      table: table,
      storage: storage,
      open:
          how ??
          (_) {
            opened.add(FakeCoach());
            return opened.last;
          },
    );
    addTearDown(cubit.close);
    return cubit;
  }

  Future<void> start({int seed = 7}) => table.startSoloBot(
    playerDeck: red,
    botDeck: blue,
    difficulty: .tactical,
    seed: seed,
  );

  TableActive shown() => table.state as TableActive;

  Future<void> act() {
    final record = table.localReplayRecord!;
    final state = replayToStep(
      catalog,
      record,
      record.actions.length,
    ).valueOrNull!;
    return table.submitAction(
      SoloBot(catalog).chooseAction(state, state.waitsFor!),
    );
  }

  test('is off until the player wants it, and stays as they chose', () async {
    final coach = open(isOn: false);
    await start();
    await pumpEventQueue();
    expect(coach.state, isA<CoachOff>());
    expect(opened, isEmpty);

    coach.toggle();
    expect(coach.state, isA<CoachThinks>());
    opened.single.asked.single.answer.complete(adviceTo('wait'));
    await pumpEventQueue();
    expect(coach.state.adviceFor(shown())!.best.move, 'wait');
    expect(open(isOn: false).isOn, isTrue);

    coach.toggle();
    expect(coach.state, isA<CoachOff>());
    expect(opened.first.isClosed, isTrue);
    expect(open(isOn: false).isOn, isFalse);
  });

  test('asks once for each decision, with all that has happened', () async {
    open();
    await start();
    for (var i = 0; i < 6; i++) {
      await pumpEventQueue();
      final FakeCoach(:asked) = opened.single;
      expect(asked, hasLength(i + 1));
      expect(asked.last.seat, PlayerSeat.p1);
      expect(asked.last.record.toJson(), table.localReplayRecord!.toJson());
      asked.last.answer.complete(adviceTo('$i'));
      await pumpEventQueue();
      // Choosing a card is no decision yet.
      table
        ..selectHandCard(shown().bottomBoard.visibleHand!.first.instanceId)
        ..clearSelection();
      await pumpEventQueue();
      expect(asked, hasLength(i + 1));
      await act();
    }
  });

  test('says nothing about a decision that is over', () async {
    final coach = open();
    await start();
    await pumpEventQueue();
    final FakeCoach(:asked) = opened.single;
    // The player does two things before the first answer comes.
    await act();
    await act();
    await pumpEventQueue();
    expect(asked, hasLength(1));
    asked.first.answer.complete(adviceTo('too late'));
    await pumpEventQueue();
    expect(coach.state, isA<CoachThinks>());
    // It leaves out the one in the middle.
    expect(asked, hasLength(2));
    expect(asked.last.record.toJson(), table.localReplayRecord!.toJson());
    asked.last.answer.complete(adviceTo('now'));
    await pumpEventQueue();
    final before = shown();
    expect(coach.state.adviceFor(before)!.best.move, 'now');
    await act();
    expect(coach.state.adviceFor(shown()), isNull);
  });

  test('a late answer from before it was off counts no more', () async {
    final coach = open();
    await start();
    await pumpEventQueue();
    coach
      ..toggle()
      ..toggle();
    await pumpEventQueue();
    opened.first.asked.single.answer.complete(adviceTo('old'));
    await pumpEventQueue();
    expect(coach.state, isA<CoachThinks>());
    opened.last.asked.single.answer.complete(adviceTo('new'));
    await pumpEventQueue();
    expect(coach.state.adviceFor(shown())!.best.move, 'new');
  });

  test('goes on after it failed, or had nothing to say', () async {
    final coach = open();
    await start();
    await pumpEventQueue();
    final FakeCoach(:asked) = opened.single;
    asked.last.answer.completeError(StateError('broken'));
    await pumpEventQueue();
    expect(coach.state, isA<CoachFailed>());
    await act();
    await pumpEventQueue();
    asked.last.answer.complete(null);
    await pumpEventQueue();
    expect(coach.state, isA<CoachWaits>());
    await act();
    await pumpEventQueue();
    expect(coach.state, isA<CoachThinks>());

    final broken = open(how: (_) => throw UnsupportedError('no'));
    await pumpEventQueue();
    expect(broken.state, isA<CoachFailed>());
  });

  test('another match with as many actions is another decision', () async {
    open();
    await start();
    await pumpEventQueue();
    opened.single.asked.last.answer.complete(null);
    await pumpEventQueue();
    await start(seed: 8);
    await pumpEventQueue();
    expect(opened.single.asked, hasLength(2));
    expect(opened.single.asked.last.record.seed, 8);
  });

  test('helps whichever side has to decide', () async {
    final coach = open();
    await table.startBothSides(
      firstDeck: red,
      secondDeck: blue,
      firstHandle: 'Red',
      secondHandle: 'Blue',
      seed: 7,
    );
    final seats = <PlayerSeat>{};
    for (var i = 0; i < 8; i++) {
      await pumpEventQueue();
      final asked = opened.single.asked.last;
      expect(asked.seat, shown().bottomSeat);
      seats.add(asked.seat);
      asked.answer.complete(adviceTo('$i'));
      await pumpEventQueue();
      expect(coach.state.adviceFor(shown()), isNotNull);
      await act();
    }
    expect(seats, PlayerSeat.values.toSet());
  });

  test('waits until the steps of the bot were shown', () {
    fakeAsync((async) {
      table = TableCubit(
        catalog: catalog,
        opponentStepInterval: const Duration(seconds: 1),
      );
      final coach = open();
      unawaited(start());
      async.flushMicrotasks();
      while (!shown().opponentActing) {
        unawaited(act());
        async.flushMicrotasks();
      }
      final count = opened.single.asked.length;
      for (final one in opened.single.asked) {
        if (!one.answer.isCompleted) one.answer.complete(null);
        async.flushMicrotasks();
      }
      expect(coach.state, isA<CoachWaits>());
      expect(opened.single.asked, hasLength(count));
      table.skipOpponentSteps();
      async.flushMicrotasks();
      expect(coach.state, isA<CoachThinks>());
      expect(opened.single.asked, hasLength(count + 1));
      unawaited(table.close());
    });
  });

  test('has no say in a replay, and helps in a try from it', () async {
    final coach = open();
    await start();
    for (var i = 0; i < 12; i++) {
      await act();
    }
    await table.concede();
    await pumpEventQueue();
    for (final one in opened.single.asked) {
      if (!one.answer.isCompleted) one.answer.complete(null);
      await pumpEventQueue();
    }
    final count = opened.single.asked.length;
    expect(coach.state, isA<CoachWaits>());
    await table.openLocalReplay(initialStep: 8);
    await pumpEventQueue();
    expect(coach.canCoach(shown()), isFalse);
    expect(opened.single.asked, hasLength(count));

    table.playFromHere();
    await pumpEventQueue();
    expect(coach.canCoach(shown()), isTrue);
    expect(opened.single.asked, hasLength(count + 1));
    expect(
      opened.single.asked.last.record.actions,
      hasLength(greaterThanOrEqualTo(8)),
    );
  });

  test('the real coach follows a whole match', () async {
    final coach = open(how: LocalCoach.new);
    await start();
    var advised = 0;
    while (!shown().projectedState.isGameOver) {
      while (coach.state is CoachThinks) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(coach.state, isNot(isA<CoachFailed>()));
      switch (coach.state.adviceFor(shown())) {
        case final advice?:
          advised++;
          await table.submitAction(advice.best.action);
          expect(shown().errorBanner, isNull);
        case null:
          await act();
      }
      await pumpEventQueue();
    }
    expect(advised, greaterThan(10));
  });
}
