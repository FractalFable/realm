import 'package:corsair_core/corsair_core.dart';
import 'package:meta/meta.dart';

/// How far a review is.
enum ReviewProgress { working, done, failed }

/// What is known about the decisions of one player in a match.
@immutable
class MatchReviewState {
  /// Sorts [moves].
  MatchReviewState({
    this.record,
    this.seat = .p1,
    this.progress = .working,
    this.total,
    Iterable<ReviewedMove> moves = const [],
  }) : moves = List.unmodifiable(
         moves.toList()..sort((a, b) => a.step.compareTo(b.step)),
       );

  /// The match, or `null` before there is one.
  final ReplayRecord? record;

  /// Whose decisions these are.
  final PlayerSeat seat;
  final ReviewProgress progress;

  /// How many decisions there are, or `null` while nobody knows.
  final int? total;

  /// The decisions that were reviewed, in the order of the match.
  final List<ReviewedMove> moves;

  /// Whether the player had nothing to decide at all.
  bool get isEmpty => progress == .done && moves.isEmpty;

  /// Whether there are decisions to show, or there may be some soon.
  bool get hasMoves => moves.isNotEmpty || progress == .working;

  /// The most moments, so that they stay few enough to learn from.
  static const maxMoments = 8;

  /// The decisions that cost the most, in the order of the match.
  late final List<ReviewedMove> moments = List.unmodifiable(
    (moves.where((move) => move.better != null).toList()..sort((a, b) {
          final byLoss = b.loss.compareTo(a.loss);
          return byLoss != 0 ? byLoss : a.step.compareTo(b.step);
        }))
        .take(maxMoments)
        .toList()
      ..sort((a, b) => a.step.compareTo(b.step)),
  );

  /// How many decisions the bot would have made in the same way or found as good.
  late final int agreed = moves.where((move) => move.better == null).length;

  /// The decision that the player had to make at [step], if there was one.
  ReviewedMove? at(int step) =>
      moves.where((move) => move.step == step).firstOrNull;
}
