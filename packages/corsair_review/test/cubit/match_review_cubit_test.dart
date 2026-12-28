import 'dart:async';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_review/corsair_review.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support.dart';

void main() {
  final record = playedMatch(actions: 4);
  late List<(PlayerSeat, StreamController<ReviewNews>)> opened;
  late MatchReviewCubit cubit;

  setUp(() {
    opened = [];
    cubit = MatchReviewCubit(
      open: (_, _, seat) {
        // The tests end it.
        // ignore: close_sinks
        final work = StreamController<ReviewNews>();
        opened.add((seat, work));
        return work.stream;
      },
    );
  });
  tearDown(() => cubit.close());

  test('collects the decisions in order, and counts none twice', () async {
    await cubit.review(catalog, record, .p1);
    final work = opened.single.$2..add(const ReviewNews(total: 2));
    await pumpEventQueue();
    expect(cubit.state.total, 2);
    expect(cubit.state.progress, ReviewProgress.working);

    for (final step in [7, 3, 7]) {
      work.add(ReviewNews(total: 2, move: decision(step)));
    }
    await work.close();
    await pumpEventQueue();
    expect(cubit.state.moves.map((move) => move.step), [3, 7]);
    expect(cubit.state.progress, ReviewProgress.done);
    expect(cubit.state.agreed, 2);
  });

  test('keeps what is finished, and stops what nobody wants', () async {
    await cubit.review(catalog, record, .p1);
    // As with each step of the replay.
    await cubit.review(catalog, record, .p1);
    expect(opened, hasLength(1));
    await opened.first.$2.close();
    await pumpEventQueue();

    await cubit.review(catalog, record, .p2);
    expect(cubit.state.seat, PlayerSeat.p2);
    await cubit.review(catalog, record, .p1);
    expect(opened, hasLength(2));
    expect(opened.last.$2.hasListener, isFalse);
    expect(cubit.state.seat, PlayerSeat.p1);
    expect(cubit.state.progress, ReviewProgress.done);

    // Another match starts anew.
    await cubit.review(catalog, playedMatch(actions: 4), .p1);
    expect(opened, hasLength(3));
    expect(cubit.state.progress, ReviewProgress.working);
  });

  test('only follows the last of several quick calls', () async {
    unawaited(cubit.review(catalog, record, .p1));
    unawaited(cubit.review(catalog, record, .p2));
    await pumpEventQueue();
    expect(opened.map((work) => work.$1), [PlayerSeat.p2]);
  });

  test('says when it failed, and keeps what it has', () async {
    await cubit.review(catalog, record, .p1);
    opened.single.$2
      ..add(ReviewNews(total: 2, move: decision(3)))
      ..addError(StateError('broken'));
    await pumpEventQueue();
    expect(cubit.state.progress, ReviewProgress.failed);
    expect(cubit.state.moves, hasLength(1));

    // Not with each step of the replay, only if the player asks.
    await cubit.review(catalog, record, .p1);
    expect(opened, hasLength(1));
    await cubit.review(catalog, record, .p1, again: true);
    expect(opened, hasLength(2));
    expect(cubit.state.progress, ReviewProgress.working);
  });

  test('stops when it is closed', () async {
    await cubit.review(catalog, record, .p1);
    await cubit.close();
    expect(opened.single.$2.hasListener, isFalse);
  });

  test('shows the costliest decisions in the order of the match', () {
    final state = MatchReviewState(
      moves: [
        for (var i = 0; i < 12; i++)
          decision(i, loss: i == 11 ? 0 : 0.05 + i / 100),
      ],
    );
    expect(state.moments.map((move) => move.step), [3, 4, 5, 6, 7, 8, 9, 10]);
    expect(state.at(11)?.better, isNull);
    expect(state.at(12), isNull);
  });
}
