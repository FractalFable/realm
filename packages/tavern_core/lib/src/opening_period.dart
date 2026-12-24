import 'package:meta/meta.dart';

/// Days of the week, in the order of [DateTime.weekday].
enum Weekday {
  monday,
  tuesday,
  wednesday,
  thursday,
  friday,
  saturday,
  sunday;

  /// The weekday of [date].
  static Weekday of(DateTime date) => values[date.weekday - 1];
}

/// One stretch of opening time that starts on some day, such as 17:00 to 02:00.
///
/// Closing at or before the opening time means the next day, so 00:00 to 00:00
/// is open around the clock.
@immutable
class const OpeningPeriod._({
  /// Minutes from midnight to opening, 0 to 1439.
  required final int opensAt,

  /// Minutes from midnight to closing, 0 to 1439.
  required final int closesAt,
}) {
  /// Creates a validated [OpeningPeriod] from minutes after midnight.
  factory OpeningPeriod({required int opensAt, required int closesAt}) {
    for (final (name, value) in [
      ('opensAt', opensAt),
      ('closesAt', closesAt),
    ]) {
      if (value < 0 || value >= minutesPerDay) {
        throw ArgumentError.value(value, name, 'Expected 0 to 1439 minutes.');
      }
    }
    return OpeningPeriod._(opensAt: opensAt, closesAt: closesAt);
  }

  /// Creates an [OpeningPeriod] from times such as `09:30`.
  factory OpeningPeriod.parse({
    required String opens,
    required String closes,
  }) => OpeningPeriod._(
    opensAt: parseTime(opens, 'opens'),
    closesAt: parseTime(closes, 'closes'),
  );

  /// Minutes in a day.
  static const minutesPerDay = 24 * 60;

  static final _time = RegExp(r'^([01]\d|2[0-3]):([0-5]\d)$');

  /// Opening time, such as `09:30`.
  String get opens => formatTime(opensAt);

  /// Closing time, such as `02:00`.
  String get closes => formatTime(closesAt);

  /// How long the venue stays open, 1 to 1440 minutes.
  int get length => closesAt > opensAt
      ? closesAt - opensAt
      : closesAt - opensAt + minutesPerDay;

  /// Whether any two of [periods] are open at the same time. Each comes with
  /// the number of the day it starts on.
  ///
  /// With [cycleDays], the days repeat, so the end of the last day can run into
  /// the first.
  static bool overlap(
    Iterable<(int day, OpeningPeriod period)> periods, {
    int? cycleDays,
  }) {
    final spans = [
      for (final (day, period) in periods)
        (
          start: day * minutesPerDay + period.opensAt,
          end: day * minutesPerDay + period.opensAt + period.length,
        ),
    ]..sort((a, b) => a.start.compareTo(b.start));
    for (var i = 1; i < spans.length; i++) {
      if (spans[i].start < spans[i - 1].end) {
        return true;
      }
    }
    return cycleDays != null &&
        spans.isNotEmpty &&
        spans.last.end - cycleDays * minutesPerDay > spans.first.start;
  }

  /// The minutes from midnight to a time such as `09:30`. The [ArgumentError]
  /// for anything else says that [name] is wrong.
  static int parseTime(String text, String name) =>
      switch (_time.firstMatch(text)) {
        final match? => int.parse(match[1]!) * 60 + int.parse(match[2]!),
        null => throw ArgumentError.value(
          text,
          name,
          'Expected a time from 00:00 to 23:59.',
        ),
      };

  /// Such as `09:30` for that many [minutes] from midnight.
  static String formatTime(int minutes) =>
      '${'${minutes ~/ 60}'.padLeft(2, '0')}:'
      '${'${minutes % 60}'.padLeft(2, '0')}';

  @override
  bool operator ==(Object other) =>
      other is OpeningPeriod &&
      other.opensAt == opensAt &&
      other.closesAt == closesAt;

  @override
  int get hashCode => Object.hash(opensAt, closesAt);

  @override
  String toString() => 'OpeningPeriod($opens-$closes)';
}

/// The minutes from midnight to a typed time, such as `16:00`, `16.00`, `1600`
/// or `16`, or `null` if it is not one.
int? parseTypedTime(String text) {
  final match = _typedTime.firstMatch(text.trim());
  if (match == null) {
    return null;
  }
  final hour = int.parse(match[1]!);
  final minute = int.parse(match[2] ?? '0');
  return hour < 24 && minute < 60 ? hour * 60 + minute : null;
}

final _typedTime = RegExp(r'^(\d{1,2})(?:[:.]?(\d{2}))?$');
