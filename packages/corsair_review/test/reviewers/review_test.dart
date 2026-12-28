import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_review/src/reviewers/open_review.dart';
import 'package:corsair_review/src/reviewers/review_job.dart';
import 'package:flutter_test/flutter_test.dart';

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
          : Stream.error(const ReviewThreadLost('gone')),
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

  test('uses some of the cores, and at least one', () {
    expect([1, 2, 4, 32].map(reviewThreads), [1, 1, 3, 4]);
  });
}
