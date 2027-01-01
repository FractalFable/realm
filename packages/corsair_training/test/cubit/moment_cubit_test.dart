import 'dart:async';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_training/corsair_training.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';

import '../support.dart';

void main() {
  final match = playedMatch.record;
  const step = 30;
  final moments = WeakSpots(
    [result('m')],
    {
      'm': findings([move(step, kind: .giveUp)]),
    },
  ).moments;
  late FindingsStore store;
  late FakeReviewer reviewer;
  late MomentCubit cubit;
  setUp(() {
    store = FindingsStore(MemoryAppStorage())
      ..save({
        'm': findings([move(step, kind: .giveUp)]),
      });
    reviewer = FakeReviewer();
    cubit = MomentCubit(
      moment: moments.single,
      match: match,
      reviewer: reviewer.open(catalog),
      store: store,
    );
    addTearDown(cubit.close);
  });

  final before = match.actions.take(step).toList();
  List<ReplayActionEntry> then(GameAction action) => [
    ...before,
    ReplayActionEntry(seq: step + 1, actor: .p1, action: action),
  ];

  test('judges the first new move, and looks at the old one once', () async {
    unawaited(cubit.played(before));
    expect(cubit.state, isA<MomentOpen>());
    final tried = then(const EndMainPhaseAction());
    unawaited(cubit.played(tried));
    expect(cubit.state, isA<MomentJudging>());
    await pumpEventQueue();
    expect(reviewer.asked.single.steps, [step]);
    expect(reviewer.asked.single.record.actions, match.actions);
    reviewer.answers.last.complete([move(step)]);
    await pumpEventQueue();
    // What comes after it does not matter.
    unawaited(cubit.played([...tried, tried.last]));
    expect(reviewer.asked.last.record.actions, tried);
    reviewer.answers.last.complete([move(step, loss: 0)]);
    await pumpEventQueue();
    final judged = cubit.state as MomentJudged;
    expect((judged.isSolved, judged.isSame), (true, false));
    expect(store.load()['m']!.solved, {step});

    unawaited(cubit.played(before));
    expect(cubit.state, isA<MomentOpen>());
    unawaited(cubit.played(then(const ConcedeAction())));
    await pumpEventQueue();
    expect(reviewer.asked, hasLength(3));
    reviewer.answers.last.complete([move(step)]);
    await pumpEventQueue();
    final again = cubit.state as MomentJudged;
    expect(
      (again.isSolved, again.isSame, again.isBetter),
      (false, true, false),
    );
  });

  test('drops a verdict that comes after the player began again', () async {
    unawaited(cubit.played(then(const EndMainPhaseAction())));
    await pumpEventQueue();
    reviewer.answers.last.complete([move(step)]);
    await pumpEventQueue();
    final late = reviewer.answers.last;
    unawaited(cubit.played(before));
    late.complete([move(step, loss: 0)]);
    await pumpEventQueue();
    expect(cubit.state, isA<MomentOpen>());
    expect(store.load()['m']!.solved, isEmpty);
  });

  test('says when it cannot judge, and can the next time', () async {
    final errors = <Object>[];
    await runZonedGuarded(() async {
      unawaited(cubit.played(then(const EndMainPhaseAction())));
      await pumpEventQueue();
      reviewer.answers.last.completeError(StateError('broken'));
      await pumpEventQueue();
      expect(cubit.state, isA<MomentUnjudged>());
      unawaited(cubit.played(before));
      unawaited(cubit.played(then(const EndMainPhaseAction())));
      await pumpEventQueue();
      expect(reviewer.asked, hasLength(2));
    }, (error, _) => errors.add(error));
  });

  test('asks again if the first answer fails after a new beginning', () async {
    unawaited(cubit.played(then(const EndMainPhaseAction())));
    await pumpEventQueue();
    unawaited(cubit.played(before));
    reviewer.answers.last.completeError(StateError('broken'));
    await pumpEventQueue();
    expect(cubit.state, isA<MomentOpen>());
    unawaited(cubit.played(then(const EndMainPhaseAction())));
    await pumpEventQueue();
    expect(reviewer.asked, hasLength(2));
  });

  test('never counts giving up as solved', () async {
    unawaited(cubit.played(then(const ConcedeAction())));
    await pumpEventQueue();
    reviewer.answers.last.complete([move(step, kind: .giveUp)]);
    await pumpEventQueue();
    reviewer.answers.last.complete([move(step, loss: 0, kind: .giveUp)]);
    await pumpEventQueue();
    expect((cubit.state as MomentJudged).isSolved, isFalse);
    expect(store.load()['m']!.solved, isEmpty);
  });

  test('lets its thread go, and hears nothing any more', () async {
    unawaited(cubit.played(then(const EndMainPhaseAction())));
    await pumpEventQueue();
    await cubit.close();
    expect(reviewer.closed, 1);
    reviewer.answers.last.complete([move(step)]);
    await pumpEventQueue();
    expect(cubit.state, isA<MomentJudging>());
  });
}
