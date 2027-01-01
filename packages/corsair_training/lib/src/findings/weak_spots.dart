import 'dart:math' as math;

import 'package:corsair_core/corsair_core.dart';
import 'package:meta/meta.dart';

import 'habit.dart';

/// What the bot found in one match.
@immutable
class const MatchFindings({
  /// How many decisions the player had.
  required final int decisions,

  /// Those for which there was something clearly better.
  required final List<ReviewedMove> moves,

  /// The [ReviewedMove.step] of those for which the player has found something
  /// as good since then.
  final Set<int> solved = const {},
}) {
  /// Decodes what [toJson] wrote.
  /// Fails for findings of an older [_review], so that the match is looked at
  /// again.
  factory MatchFindings.fromJson(Map<String, Object?> json) => MatchFindings(
    decisions: json['review'] == _review
        ? json['decisions']! as int
        : throw const FormatException('An older review.'),
    moves: [
      for (final move in json['moves']! as List<Object?>)
        ReviewedMove.fromJson((move! as Map).cast()),
    ],
    solved: {...?(json['solved'] as List<Object?>?)?.cast()},
  );

  /// Goes up when the review gets so much better that what it found before is
  /// wrong. Version 1 called moves bad that had left the win open.
  static const _review = 2;

  /// Encodes this to JSON.
  Map<String, Object?> toJson() => {
    'review': _review,
    'decisions': decisions,
    'moves': [for (final move in moves) move.toJson()],
    if (solved.isNotEmpty) 'solved': solved.toList(),
  };
}

/// A decision of a match to play again.
@immutable
class const Moment({
  required final PlayedResult match,
  required final ReviewedMove move,
  required final bool isSolved,
}) {
  /// Tells it apart from all others.
  String get name => '${match.id}_${move.step}';

  /// What the move is an example of.
  Habit get habit => Habit.of(move);

  /// The Leader of the opponent, whichever printing it is.
  String get opponentId => normalizeBaseCardId(match.opponentLeaderId);
}

/// How much one [habit] cost.
@immutable
class const HabitCost({
  required final Habit habit,

  /// How often there was something better.
  required final int count,

  /// In how many matches.
  required final int matches,

  /// How many wins that gave away, as far as the bot can tell: all lost chances
  /// together. What the moves of one match cost is never more than one win: the
  /// chance can come back, and be lost again.
  required final double wins,
}) {
  /// In fewer matches, it can be a one-off.
  static const enough = 3;

  /// Whether it came up often enough to say something about the player.
  bool get isHabit => matches >= enough;
}

/// How the player does against one Leader.
@immutable
class const MatchupCost({
  required final String leaderId,
  required final WinCount count,

  /// How many more matches the player lost than they would have with the win
  /// rate of all their matches.
  required final double extraLosses,

  /// How likely so few wins are if this Leader is no harder than the others.
  required final double luck,
}) {
  /// Whether this is hardly luck.
  bool get isClear => luck < 0.05;
}

/// Where a player gave away the most, from their results and what the bot found.
@immutable
class WeakSpots {
  /// Works it out from all [results], and the [findings] in some of them, by
  /// their [PlayedResult.id].
  WeakSpots(List<PlayedResult> results, Map<String, MatchFindings> findings)
    : matchups = _matchupsOf(results),
      moments = List.unmodifiable(
        <Moment>[
          for (final result in results)
            if (findings[result.id] case final found?)
              for (final move in found.moves)
                Moment(
                  match: result,
                  move: move,
                  isSolved: found.solved.contains(move.step),
                ),
        ]..sort((a, b) {
          final byLoss = b.move.loss.compareTo(a.move.loss);
          return byLoss != 0 ? byLoss : a.name.compareTo(b.name);
        }),
      );

  /// Those with more lost matches than usual, the worst first.
  final List<MatchupCost> matchups;

  /// Every moment with something better, the most expensive first.
  final List<Moment> moments;

  /// What the [moments] have in common, the most expensive first.
  late final List<HabitCost> habits = _habitsOf(moments);

  static List<HabitCost> _habitsOf(List<Moment> moments) {
    final groups = <Habit, List<Moment>>{};
    final lost = <String, double>{};
    for (final moment in moments) {
      (groups[moment.habit] ??= []).add(moment);
      lost[moment.match.id] = (lost[moment.match.id] ?? 0) + moment.move.loss;
    }
    double winsOf(Moment moment) =>
        moment.move.loss / math.max(1, lost[moment.match.id]!);
    return List.unmodifiable(
      <HabitCost>[
        for (final MapEntry(:key, :value) in groups.entries)
          HabitCost(
            habit: key,
            count: value.length,
            matches: {for (final moment in value) moment.match.id}.length,
            wins: value.fold(0, (sum, moment) => sum + winsOf(moment)),
          ),
      ]..sort((a, b) {
        final byWins = b.wins.compareTo(a.wins);
        return byWins != 0 ? byWins : a.habit.index.compareTo(b.habit.index);
      }),
    );
  }

  static List<MatchupCost> _matchupsOf(List<PlayedResult> results) {
    final all = WinCount.of(results);
    final matchups = [
      for (final (leaderId, ResultTally(all: count)) in talliesByOpponent(
        results,
      ))
        MatchupCost(
          leaderId: leaderId,
          count: count,
          extraLosses: count.matches * all.rate! - count.wins,
          luck: chanceOfSoFew(count, all),
        ),
    ];
    return List.unmodifiable(
      matchups.where((matchup) => matchup.extraLosses > 0.05).toList()
        ..sort((a, b) {
          final byLosses = b.extraLosses.compareTo(a.extraLosses);
          return byLosses != 0 ? byLosses : a.leaderId.compareTo(b.leaderId);
        }),
    );
  }
}

/// How likely at most `some.wins` of `some.matches` are won if they are drawn by
/// chance from [all] (the one-sided exact test of Fisher).
@visibleForTesting
double chanceOfSoFew(WinCount some, WinCount all) {
  double ways(int of, int chosen) {
    var sum = 0.0;
    for (var i = 1; i <= chosen; i++) {
      sum += math.log((of - chosen + i) / i);
    }
    return sum;
  }

  final losses = all.matches - all.wins;
  final total = ways(all.matches, some.matches);
  var chance = 0.0;
  for (
    var wins = math.max(0, some.matches - losses);
    wins <= some.wins;
    wins++
  ) {
    chance += math.exp(
      ways(all.wins, wins) + ways(losses, some.matches - wins) - total,
    );
  }
  return math.min(chance, 1);
}
