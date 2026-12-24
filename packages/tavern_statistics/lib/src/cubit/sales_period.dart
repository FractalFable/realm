import 'package:meta/meta.dart';
import 'package:tavern_core/tavern_core.dart';

/// How long a [SalesPeriod] is.
enum PeriodLength {
  /// One day.
  day,

  /// Monday to Sunday.
  week,

  /// A calendar month.
  month,
}

/// The days that the statistics are about.
///
/// A day starts at [startHour], so that the hours after midnight belong to the
/// evening before.
@immutable
class const SalesPeriod._({
  required final PeriodLength length,

  /// The date of the first day, as midnight UTC.
  required final DateTime firstDay,
}) {
  /// The period of [length] that has the date of [day] in it.
  factory SalesPeriod(PeriodLength length, DateTime day) => SalesPeriod._(
    length: length,
    firstDay: switch (length) {
      .day => DateTime.utc(day.year, day.month, day.day),
      .week => mondayOf(day),
      .month => DateTime.utc(day.year, day.month),
    },
  );

  /// The hour in which every day starts.
  static const startHour = 5;

  /// The date of the day that [now] belongs to, as midnight UTC.
  static DateTime dayOf(DateTime now) => DateTime.utc(
    now.year,
    now.month,
    now.hour < startHour ? now.day - 1 : now.day,
  );

  /// The first date after this period.
  DateTime get end => switch (length) {
    .day => _date(1),
    .week => _date(7),
    .month => DateTime.utc(firstDay.year, firstDay.month + 1),
  };

  /// The dates in this period, as midnight UTC.
  List<DateTime> get days => [
    for (var i = 0; _date(i).isBefore(end); i++) _date(i),
  ];

  /// When each day starts on this device, and when the last one is over.
  List<DateTime> get dayStarts => [
    for (final day in [...days, end])
      DateTime(day.year, day.month, day.day, startHour),
  ];

  /// The period before this one.
  SalesPeriod get previous => SalesPeriod(length, _date(-1));

  /// The period after this one.
  SalesPeriod get next => SalesPeriod(length, end);

  /// Whether [day], a date as midnight UTC, is in this period.
  bool contains(DateTime day) => !day.isBefore(firstDay) && day.isBefore(end);

  DateTime _date(int offset) => firstDay.add(Duration(days: offset));

  @override
  bool operator ==(Object other) =>
      other is SalesPeriod &&
      other.length == length &&
      other.firstDay == firstDay;

  @override
  int get hashCode => Object.hash(length, firstDay);

  @override
  String toString() => 'SalesPeriod(${length.name}, $firstDay)';
}
