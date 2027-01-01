import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_review/corsair_review.dart';
import 'package:corsair_review/src/reviewers/review_job.dart';
import 'package:corsair_review/src/thread/review_thread.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_web_worker/background.dart';

import '../support.dart';

void main() {
  final record = playedMatch(actions: 24);
  final expected = [
    for (final news in ReviewJob(record: record, seat: .p1).run(catalog))
      ?news.move,
  ];

  test('reviews one match after the other on the same threads', () async {
    var opened = 0;
    final reviews = MatchReviews(
      catalog,
      threads: 2,
      openThread: (cards) {
        opened++;
        return openReviewThread(cards);
      },
    );
    addTearDown(reviews.close);
    expect(opened, 0);
    expect(expected.length, greaterThan(2));
    final step = expected[1].step;
    // Asked at the same time, too.
    final answers = await Future.wait([
      reviews.review(record, .p1),
      // The first is none of this player.
      reviews.review(record, .p1, steps: [-1, step]),
    ]);
    expect(answers, [
      expected,
      [expected[1]],
    ]);
    expect(await reviews.review(record, .p1), expected);
    expect(opened, 2);
  });

  test('does the work itself without threads', () async {
    final reviews = MatchReviews(
      catalog,
      threads: 2,
      openThread: (cards) => BackgroundThread(
        ({required onText, required onLost}) => throw StateError('none'),
        start: cards,
      ),
    );
    addTearDown(reviews.close);
    expect(await reviews.review(record, .p1), expected);
  });

  test('starts another thread for a lost one, but not forever', () async {
    var opened = 0;
    BackgroundThread lost(Iterable<String> cards) => BackgroundThread(
      ({required onText, required onLost}) => throw StateError('none'),
      start: cards,
    );
    final once = MatchReviews(
      catalog,
      threads: 1,
      openThread: (cards) =>
          opened++ == 0 ? lost(cards) : openReviewThread(cards),
    );
    addTearDown(once.close);
    for (var i = 0; i < 3; i++) {
      expect(await once.review(record, .p1), expected);
    }
    expect(opened, 2);

    opened = 0;
    final never = MatchReviews(
      catalog,
      threads: 1,
      openThread: (cards) {
        opened++;
        return lost(cards);
      },
    );
    addTearDown(never.close);
    for (var i = 0; i < 6; i++) {
      expect(await never.review(record, .p1, steps: [expected[1].step]), [
        expected[1],
      ]);
    }
    expect(opened, 4);
  });

  test('answers nothing any more once it is closed', () async {
    final reviews = MatchReviews(catalog, threads: 1);
    var answers = 0;
    void count(List<ReviewedMove> _) => answers++;
    final _ = reviews.review(record, .p1).then(count);
    reviews.close();
    final _ = reviews.review(record, .p1).then(count);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(answers, 0);
  });
}
