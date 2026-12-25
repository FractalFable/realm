import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// When guests can come who ask at [now] by the venue's own clock.
///
/// A venue that has said nothing about its hours takes them at any time. After
/// midnight, nobody can come to a night that began the day before, because
/// guests would take "Saturday, 00:30" for the wrong night.
List<ReservationDayDto> reservationDays(OpeningHoursDto hours, DateTime now) {
  final earliest = now.add(minReservationNotice);
  final days = <ReservationDayDto>[];
  for (var ahead = 0; ahead <= maxReservationDaysAhead; ahead++) {
    final date = DateTime.utc(now.year, now.month, now.day + ahead);
    final times = [
      for (final minutes in _timesOn(hours, date))
        if (!date.add(Duration(minutes: minutes)).isBefore(earliest)) minutes,
    ];
    if (times.isNotEmpty) {
      days.add(ReservationDayDto(date: date, times: times));
    }
  }
  return days;
}

Iterable<int> _timesOn(OpeningHoursDto hours, DateTime date) sync* {
  const day = OpeningPeriod.minutesPerDay;
  final isUnknown = hours.weekly.isEmpty && hours.specialDayOn(date) == null;
  final today = [
    for (final period in hours.periodsOn(date))
      (opens: period.opensAt, closes: period.opensAt + period.length),
  ];
  final tomorrow = [
    for (final period in hours.periodsOn(date.add(const Duration(days: 1))))
      (
        opens: day + period.opensAt,
        closes: day + period.opensAt + period.length,
      ),
  ];

  /// Whether the venue stays open for long enough after [minutes]. Where one
  /// period ends, another one can begin.
  bool isLongEnough(int minutes) {
    var closes = minutes;
    while (closes < minutes + lastReservationBeforeClosing) {
      final next = [
        // The rest of the night before does not count.
        ...today,
        if (closes > minutes) ...tomorrow,
      ].where((span) => span.opens <= closes && closes < span.closes);
      if (next.isEmpty) {
        return false;
      }
      closes = next.first.closes;
    }
    return true;
  }

  for (var minutes = 0; minutes < day; minutes += reservationStep) {
    if (isUnknown || isLongEnough(minutes)) {
      yield minutes;
    }
  }
}
