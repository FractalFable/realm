import 'dart:async';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_training/corsair_training.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';

import '../support.dart';

void main() {
  late FindingsStore store;
  late FakeReviewer reviewer;
  setUp(() {
    store = FindingsStore(MemoryAppStorage());
    reviewer = FakeReviewer();
  });

  TrainingCubit open(FakeMatches matches) {
    final cubit = TrainingCubit(
      catalog: catalog,
      matches: matches,
      store: store,
      openReviewer: reviewer.open,
    );
    addTearDown(cubit.close);
    return cubit;
  }

  Future<void> answer(List<ReviewedMove> moves) async {
    await pumpEventQueue();
    reviewer.answers.last.complete(moves);
    await pumpEventQueue();
  }

  test('looks at new matches only, and keeps what it finds', () async {
    store.save({
      'known': findings([move(1)]),
      'gone': findings([move(1)]),
    });
    final cubit = open(
      FakeMatches(
        {'known': playedMatch, 'new': playedMatch},
        [result('known'), result('without a log'), result('new')],
      ),
    );
    unawaited(cubit.look());
    expect(cubit.state.isWorking, isTrue);
    expect(cubit.state.reviewed, 1);
    expect(cubit.state.waiting, 1);
    await answer([move(3, loss: 0), move(8, loss: 0.5)]);
    final state = cubit.state;
    expect((state.played, state.reviewed, state.waiting), (3, 2, 0));
    expect(state.isWorking, isFalse);
    expect(state.decisions, 22);
    expect([for (final m in state.moments) m.name], ['new_8', 'known_1']);
    expect(store.load().keys, {'known', 'new'});
    expect(store.load()['new']!.moves, [move(8, loss: 0.5)]);
    expect((reviewer.opened, reviewer.closed), (1, 1));
  });

  test('opens nothing if it knows every match', () async {
    store.save({'m': findings(const [])});
    final cubit = open(FakeMatches({'m': playedMatch}));
    await cubit.look();
    expect(cubit.state.isWorking, isFalse);
    expect(reviewer.opened, 0);
  });

  test('leaves out a match that goes another way now', () async {
    final json = playedMatch.toJson();
    final changed = MatchRecord.fromJson({...json, 'cards': 'other'});
    final cubit = open(FakeMatches({'m': changed}));
    await cubit.look();
    expect((cubit.state.changed, cubit.state.reviewed), (1, 0));
    expect(store.load(), isEmpty);
  });

  test('keeps what was solved meanwhile', () async {
    store.save({
      'known': findings([move(1)]),
    });
    final cubit = open(FakeMatches({'known': playedMatch, 'new': playedMatch}));
    unawaited(cubit.look());
    store.solve(cubit.state.moments.single);
    await answer([move(2)]);
    expect(store.load()['known']!.solved, {1});
    expect(store.load().keys, {'known', 'new'});
    expect(cubit.state.moments.last.isSolved, isTrue);
  });

  test('brings nothing back of a match that goes away', () async {
    store.save({'old': findings(const [])});
    final matches = FakeMatches({
      'old': playedMatch,
      'next': playedMatch,
      'new': playedMatch,
    });
    final cubit = open(matches);
    unawaited(cubit.look());
    await pumpEventQueue();
    // As when the player signs out in another tab.
    matches.logs.clear();
    store.forgetAll();
    await answer([move(2)]);
    expect(store.load(), isEmpty);
    expect((cubit.state.changed, cubit.state.failed), (0, 0));
    expect(cubit.state.isWorking, isFalse);
    expect(reviewer.answers, hasLength(1));
  });

  test('goes on with the next match after a failure', () async {
    final errors = <Object>[];
    await runZonedGuarded(() async {
      final cubit = open(FakeMatches({'a': playedMatch, 'b': playedMatch}));
      unawaited(cubit.look());
      await pumpEventQueue();
      reviewer.answers.last.completeError(StateError('broken'));
      await answer([move(2)]);
      expect((cubit.state.failed, cubit.state.reviewed), (1, 1));
      // The newest comes first, so the older one is there now.
      expect(store.load().keys, ['a']);
      expect(cubit.state.isWorking, isFalse);
    }, (error, _) => errors.add(error));
  });

  test('keeps nothing after it was closed', () async {
    final cubit = open(FakeMatches({'m': playedMatch}));
    final looking = cubit.look();
    await pumpEventQueue();
    await cubit.close();
    expect(reviewer.closed, 1);
    reviewer.answers.single.complete([move(2)]);
    await looking;
    expect(store.load(), isEmpty);
  });

  test(
    'shows the moments of a habit or a Leader, those to solve first',
    () async {
      store.save({
        'a': findings([move(1), move(2, loss: 0.4)], solved: {2}),
        'b': findings([move(3, kind: .endTurn)]),
      });
      final cubit = open(
        FakeMatches(
          {'a': playedMatch, 'b': playedMatch},
          [result('a'), result('b', opponent: 2)],
        ),
      );
      await cubit.look();
      List<String> shown() => [for (final m in cubit.state.moments) m.name];
      expect(shown(), ['a_1', 'b_3', 'a_2']);
      cubit.choose((habit: .endedTurn, leaderId: null));
      expect(shown(), ['b_3']);
      final leader = normalizeBaseCardId(leaders[1]);
      cubit.choose((habit: null, leaderId: leader));
      expect(shown(), ['a_1', 'a_2']);
      // The same again takes it back.
      cubit.choose((habit: null, leaderId: leader));
      expect(cubit.state.filter, everyMoment);
    },
  );
}
