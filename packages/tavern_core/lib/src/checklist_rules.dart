import 'package:meta/meta.dart';

import 'one_line.dart';
import 'opening_period.dart';

/// The most characters that the name of a checklist can have.
const maxChecklistNameLength = 60;

/// The most tasks that a checklist can have.
const maxChecklistTasks = 60;

/// The most characters that a task can have.
const maxChecklistTaskLength = 200;

/// The shortest time between two rounds of a checklist, in minutes.
const minChecklistInterval = 15;

/// For this long after its end, a round that is not done counts as late, and
/// staff can still finish it, unless the next one has begun.
const checklistLateFor = Duration(hours: 24);

/// For this long after its end, staff can still be told that a round is late.
/// After a longer break, such as when the server was off, that is old news.
///
/// More than an hour, because the clock on the wall jumps by one in spring.
const checklistNoticeWithin = Duration(hours: 2);

/// After this long, nobody can look up any more who has done what.
const checklistHistory = Duration(days: 90);

/// [input] as it is stored as the name of a checklist, or `null` if it is too
/// long, looks blank, or has characters that could make it look like another
/// name.
String? normalizeChecklistName(String input) =>
    normalizeLine(input, maxLength: maxChecklistNameLength);

/// [lines] as they are stored as tasks, without blank ones. `null` if there are
/// none, or too many, if two are the same, or if one is not a proper line of
/// text.
List<String>? normalizeChecklistTasks(Iterable<String> lines) {
  final tasks = normalizeLines(
    lines,
    maxLines: maxChecklistTasks,
    maxLength: maxChecklistTaskLength,
  );
  return tasks == null || tasks.isEmpty || tasks.toSet().length != tasks.length
      ? null
      : tasks;
}

/// The time on the clock where [time] was read, as if it were UTC. So a day is
/// always 24 hours long, and the times of rounds can be compared with it.
DateTime wallClock(DateTime time) => DateTime.utc(
  time.year,
  time.month,
  time.day,
  time.hour,
  time.minute,
  time.second,
);

/// One time that a checklist has to be done.
@immutable
class const ChecklistRound({
  /// The date of the working day that it belongs to, as midnight UTC. After
  /// midnight, that is still the day before.
  required final DateTime day,

  /// When it begins, in minutes from the start of [day]. From 1440 on, that is
  /// after midnight.
  required final int startMinute,

  /// When it should be done, in minutes from the start of [day].
  required final int endMinute,
}) {
  /// When it begins, by the venue's [wallClock].
  DateTime get startsAt => day.add(Duration(minutes: startMinute));

  /// When it should be done, by the venue's [wallClock].
  DateTime get endsAt => day.add(Duration(minutes: endMinute));

  /// Whether staff can work on it at [now], a [wallClock] time. The caller has to
  /// check that no later round has begun, see [ChecklistSchedule.latestAt].
  bool isOpenAt(DateTime now) =>
      !startsAt.isAfter(now) && endsAt.add(checklistLateFor).isAfter(now);

  @override
  bool operator ==(Object other) =>
      other is ChecklistRound &&
      other.day == day &&
      other.startMinute == startMinute &&
      other.endMinute == endMinute;

  @override
  int get hashCode => Object.hash(day, startMinute, endMinute);

  @override
  String toString() => 'ChecklistRound($startsAt-$endsAt)';
}

/// When a checklist has to be done, in the venue's local time.
@immutable
class ChecklistSchedule({
  required Set<Weekday> days,

  /// From when to when. Ending at or before the start means the next day.
  required final OpeningPeriod hours,

  /// The minutes from one round to the next, or `null` for one round in all of
  /// [hours].
  required final int? everyMinutes,
}) {
  this {
    if (days.isEmpty) {
      throw ArgumentError.value(days, 'days', 'Expected a day.');
    }
    if (everyMinutes case final every?
        when every < minChecklistInterval || every >= hours.length) {
      throw ArgumentError.value(
        every,
        'everyMinutes',
        'Expected $minChecklistInterval or more, and less than all hours.',
      );
    }
  }

  /// The days on which [hours] start. At least one.
  final Set<Weekday> days = Set.unmodifiable(days);

  /// The rounds that belong to the date of [date], in order.
  List<ChecklistRound> roundsOn(DateTime date) {
    final day = DateTime.utc(date.year, date.month, date.day);
    if (!days.contains(Weekday.of(day))) {
      return const [];
    }
    final OpeningPeriod(:opensAt, :length) = hours;
    final every = everyMinutes ?? length;
    final end = opensAt + length;
    return [
      for (var start = opensAt; start < end; start += every)
        ChecklistRound(
          day: day,
          startMinute: start,
          endMinute: start + every < end ? start + every : end,
        ),
    ];
  }

  /// The round of [day] that begins at [startMinute], or `null`.
  ChecklistRound? roundAt(DateTime day, int startMinute) =>
      roundsOn(day)
          .where((round) => round.startMinute == startMinute)
          .firstOrNull;

  /// The newest round that has begun by [now], a [wallClock] time.
  ChecklistRound latestAt(DateTime now) => _around(
    now,
    from: -8,
    to: 0,
  ).lastWhere((round) => !round.startsAt.isAfter(now));

  /// The rounds that have ended by [now], a [wallClock] time, but no longer ago
  /// than [checklistNoticeWithin].
  Iterable<ChecklistRound> justEndedAt(DateTime now) =>
      _around(now, from: -2, to: 0).where(
        (round) =>
            !round.endsAt.isAfter(now) &&
            round.endsAt.add(checklistNoticeWithin).isAfter(now),
      );

  /// The first round that begins after [now], a [wallClock] time.
  ChecklistRound nextAfter(DateTime now) => _around(
    now,
    from: -1,
    to: 7,
  ).firstWhere((round) => round.startsAt.isAfter(now));

  /// Whether staff can work on [round], one of these rounds, anywhere on earth
  /// at the moment [now]. For a server that does not know the venue's time zone.
  bool canBeOpenAt(ChecklistRound round, DateTime now) {
    final utc = wallClock(now.toUtc());
    final first = utc.subtract(const Duration(hours: 12));
    final last = utc.add(const Duration(hours: 14));
    return !round.startsAt.isAfter(last) &&
        round.endsAt.add(checklistLateFor).isAfter(first) &&
        nextAfter(round.startsAt).startsAt.isAfter(first);
  }

  Iterable<ChecklistRound> _around(
    DateTime now, {
    required int from,
    required int to,
  }) => [
    for (var i = from; i <= to; i++)
      ...roundsOn(DateTime.utc(now.year, now.month, now.day + i)),
  ];

  @override
  bool operator ==(Object other) =>
      other is ChecklistSchedule &&
      other.days.length == days.length &&
      other.days.containsAll(days) &&
      other.hours == hours &&
      other.everyMinutes == everyMinutes;

  @override
  int get hashCode =>
      Object.hash(Object.hashAllUnordered(days), hours, everyMinutes);

  @override
  String toString() =>
      'ChecklistSchedule(${days.map((day) => day.name)}, $hours, $everyMinutes)';
}
