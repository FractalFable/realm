import 'package:flutter/foundation.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// Names one task in one round: the checklist, the day, the minute that the
/// round begins, and the task.
typedef TaskKey = (String checklistId, DateTime day, int startMinute, String);

/// The round of a checklist that staff can work on now.
@immutable
class CurrentRound {
  /// Creates the [round] of [checklist] as it is at [now], the venue's
  /// [wallClock].
  CurrentRound._(this.checklist, this.round, this.ticks, DateTime now)
    : isDone = checklist.tasks.every(ticks.containsKey),
      _hasEnded = !round.endsAt.isAfter(now);

  /// The round of [checklist] that is open at [now], the venue's [wallClock],
  /// with what is done of it in [ticks]. `null` if there is none.
  static CurrentRound? of(
    ChecklistDto checklist,
    Iterable<ChecklistTickDto> ticks,
    DateTime now,
  ) {
    final round = checklist.schedule.latestAt(now);
    // Nobody could have done it if the checklist was not there yet.
    final wasThere = round.endsAt.isAfter(
      wallClock(checklist.changedAt.toLocal()),
    );
    if (!round.isOpenAt(now) || !wasThere) {
      return null;
    }
    return CurrentRound._(checklist, round, {
      for (final tick in ticks)
        if (tick.checklistId == checklist.id &&
            tick.day == round.day &&
            tick.startMinute == round.startMinute)
          tick.task: tick,
    }, now);
  }

  /// What to do.
  final ChecklistDto checklist;

  /// When to do it.
  final ChecklistRound round;

  /// What is done, by task. It can have tasks that are no longer on the
  /// checklist.
  final Map<String, ChecklistTickDto> ticks;

  /// Whether every task is done.
  final bool isDone;

  final bool _hasEnded;

  /// Whether it should have been done by now.
  bool get isLate => _hasEnded && !isDone;

  /// How many of the tasks on the checklist are done.
  int get doneTasks => checklist.tasks.where(ticks.containsKey).length;

  /// Names [task] in this round.
  TaskKey keyOf(String task) =>
      (checklist.id, round.day, round.startMinute, task);
}
