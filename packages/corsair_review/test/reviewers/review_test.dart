import 'dart:async';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_review/src/reviewers/open_review.dart';
import 'package:corsair_review/src/reviewers/review_job.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_web_worker/background.dart';

import '../support.dart';

void main() {
  final record = playedMatch();
  final expected = {
    for (final news in ReviewJob(record: record, seat: .p1).run(catalog))
      if (news.move case final move?) ...{move.step: move},
  };

  Future<Map<int, ReviewedMove>> movesOf(Stream<ReviewNews> review) async => {
    await for (final news in review)
      if (news.move case final move?) ...{move.step: move},
  };

  test('other threads find the same', () async {
    expect(expected, isNotEmpty);
    expect(await movesOf(openReview(catalog, record, .p1)), expected);
  });

  test('says when a match cannot be reviewed at all', () async {
    final broken = ReplayRecord(
      matchId: 'm',
      packVersion: '1',
      seed: 1,
      p1Deck: DeckList(
        name: 'Broken',
        leaderId: 'EX01-999',
        mainDeck: const [],
      ),
      p2Deck: record.p2Deck,
      actions: record.actions,
    );
    final news = await openReview(catalog, broken, .p1).toList();
    expect(news.map((news) => news.total), everyElement(0));
  });

  test('does the work of lost threads itself', () async {
    final review = shareReview(
      catalog,
      record,
      .p1,
      threads: 3,
      openThread: (job) => job.part == 1
          ? Stream.fromIterable(job.run(catalog))
          : Stream.error(const BackgroundLost('gone')),
    );
    expect(await movesOf(review), expected);
  });

  test('passes on that the work itself failed', () {
    final review = shareReview(
      catalog,
      record,
      .p1,
      threads: 2,
      openThread: (job) => Stream.error(StateError('broken')),
    );
    expect(review, emitsError(isStateError));
  });

  test('starts nothing more once nobody listens', () async {
    final threads = [
      for (var i = 0; i < 2; i++) StreamController<ReviewNews>(),
    ];
    final late = StreamController<void>();
    // The first one takes a moment to stop, and meanwhile the other is lost.
    threads.first.onCancel = () => late.done;
    final heard = <ReviewNews>[];
    final listener = shareReview(
      catalog,
      record,
      .p1,
      threads: 2,
      openThread: (job) => threads[job.part].stream,
    ).listen(heard.add);
    await pumpEventQueue();
    threads.last.addError(const BackgroundLost('gone'));
    final cancelled = listener.cancel();
    late.stream.listen((_) {});
    await late.close();
    await cancelled;
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(heard, isEmpty);
    for (final thread in threads) {
      expect(thread.hasListener, isFalse);
      await thread.close();
    }
  });

  test('uses some of the cores, and at least one', () {
    expect([1, 2, 4, 32].map(reviewThreads), [1, 1, 3, 4]);
  });
}
