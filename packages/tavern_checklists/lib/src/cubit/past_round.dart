import 'package:flutter/foundation.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// What became of one round of a checklist.
@immutable
class PastRound {
  const PastRound._(this.name, this.startsAt, this.tasks);

  /// What the checklist is called now.
  final String name;

  /// When it began, by the venue's [wallClock].
  final DateTime startsAt;

  /// Each task, with who has done it, or `null` if nobody has.
  final List<(String task, ChecklistTickDto? tick)> tasks;

  /// The rounds in [all] that belong to [day] and have begun by [now], the
  /// venue's [wallClock]. Those that began first are at the top.
  ///
  /// Nobody knows what was on a checklist before it last changed. So of rounds
  /// from before that, there is only what was done.
  static List<PastRound> on(
    DateTime day,
    ChecklistsDto all, {
    required DateTime now,
  }) {
    final rounds = <PastRound>[];
    for (final checklist in all.checklists) {
      final changedAt = wallClock(checklist.changedAt.toLocal());
      final done = <int, Map<String, ChecklistTickDto>>{};
      for (final tick in all.ticks) {
        if (tick.checklistId == checklist.id && tick.day == day) {
          (done[tick.startMinute] ??= {})[tick.task] = tick;
        }
      }
      final known = {
        for (final round in checklist.schedule.roundsOn(day))
          if (!round.startsAt.isBefore(changedAt) &&
              !round.startsAt.isAfter(now))
            round.startMinute,
      };
      for (final start in {...known, ...done.keys}) {
        final ticks = done[start] ?? const <String, ChecklistTickDto>{};
        rounds.add(
          PastRound._(
            checklist.name,
            day.add(Duration(minutes: start)),
            List.unmodifiable([
              if (known.contains(start))
                for (final task in checklist.tasks) (task, ticks[task]),
              for (final MapEntry(key: task, value: tick) in ticks.entries)
                if (!known.contains(start) || !checklist.tasks.contains(task))
                  (task, tick),
            ]),
          ),
        );
      }
    }
    return rounds..sort((a, b) => a.startsAt.compareTo(b.startsAt));
  }
}
