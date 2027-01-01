import 'package:corsair_core/corsair_core.dart';
import 'package:meta/meta.dart';

/// Starts to review what the player at a seat did in a match. Ends once
/// everything is reviewed, and stops the work when nobody listens any more.
typedef OpenReview = Stream<ReviewNews> Function(
  CardCatalog catalog,
  ReplayRecord record,
  PlayerSeat seat,
);

/// What a review has found out so far.
@immutable
class const ReviewNews({
  /// How many decisions there are in all.
  required final int total,

  /// The decision that was reviewed now, or `null` at the start.
  final ReviewedMove? move,
}) {
  /// Decodes what [toJson] wrote.
  factory ReviewNews.fromJson(Map<String, Object?> json) => ReviewNews(
    total: json['total']! as int,
    move: switch (json['move']) {
      final Map<Object?, Object?> move => ReviewedMove.fromJson(move.cast()),
      _ => null,
    },
  );

  /// Encodes this to JSON.
  Map<String, Object?> toJson() => {'total': total, 'move': ?move?.toJson()};
}

/// A share of the decisions of a match, for one thread.
@immutable
class const ReviewJob({
  required final ReplayRecord record,
  required final PlayerSeat seat,

  /// Which share this is, from 0 to [parts] - 1.
  final int part = 0,
  final int parts = 1,

  /// The [ReviewedMove.step] of the decisions to review, with more care, or
  /// `null` for all.
  final List<int>? steps,
}) {
  /// Decodes what [toJson] wrote.
  factory ReviewJob.fromJson(Map<String, Object?> json) => ReviewJob(
    record: ReplayRecord.fromJson((json['record']! as Map).cast()),
    seat: PlayerSeat.fromName(json['seat']! as String),
    part: json['part']! as int,
    parts: json['parts']! as int,
    steps: (json['steps'] as List<Object?>?)?.cast(),
  );

  /// Encodes this to JSON.
  Map<String, Object?> toJson() => {
    'record': record.toJson(),
    'seat': seat.name,
    'part': part,
    'parts': parts,
    'steps': ?steps,
  };

  /// Reviews one decision after the other, those of the first turns first.
  Iterable<ReviewNews> run(CardCatalog catalog) sync* {
    final reviewer = MatchReviewer(catalog, record, seat);
    final decisions = [
      for (final step in reviewer.decisions)
        if (steps?.contains(step) ?? true) step,
    ];
    yield ReviewNews(total: decisions.length);
    for (var i = part; i < decisions.length; i += parts) {
      yield ReviewNews(
        total: decisions.length,
        // For a few decisions there is time, and somebody compares them.
        move: reviewer.review(decisions[i], isCareful: steps != null),
      );
    }
  }
}
