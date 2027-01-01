import 'package:meta/meta.dart';

import '../findings/habit.dart';
import '../findings/weak_spots.dart';

/// Which moments the player wants to see: all, those of a habit, or those
/// against a Leader.
typedef MomentFilter = ({Habit? habit, String? leaderId});

/// Shows every moment.
const MomentFilter everyMoment = (habit: null, leaderId: null);

/// What is known about the weak spots of the player.
@immutable
class TrainingState {
  /// Creates a [TrainingState].
  TrainingState({
    required this.spots,
    this.played = 0,
    this.reviewed = 0,
    this.waiting = 0,
    this.changed = 0,
    this.failed = 0,
    this.decisions = 0,
    this.isWorking = true,
    this.filter = everyMoment,
  });

  final WeakSpots spots;

  /// How many matches there are in all.
  final int played;

  /// In how many of them the bot has looked for better moves.
  final int reviewed;

  /// How many it will still look at.
  final int waiting;

  /// How many would go another way with the cards and rules of today.
  final int changed;

  /// How many could not be looked at because of a mistake in the app.
  final int failed;

  /// How many decisions there were in the [reviewed] ones.
  final int decisions;

  /// Whether the bot is still looking.
  final bool isWorking;
  final MomentFilter filter;

  /// The moments that fit the [filter], those to solve first.
  late final List<Moment> moments = _shown();

  List<Moment> _shown() {
    final fitting = [
      for (final moment in spots.moments)
        if ((filter.habit ?? moment.habit) == moment.habit &&
            (filter.leaderId ?? moment.opponentId) == moment.opponentId)
          moment,
    ];
    return List.unmodifiable([
      ...fitting.where((moment) => !moment.isSolved),
      ...fitting.where((moment) => moment.isSolved),
    ]);
  }

  /// The same with another [filter].
  TrainingState withFilter(MomentFilter filter) => TrainingState(
    spots: spots,
    played: played,
    reviewed: reviewed,
    waiting: waiting,
    changed: changed,
    failed: failed,
    decisions: decisions,
    isWorking: isWorking,
    filter: filter,
  );
}
