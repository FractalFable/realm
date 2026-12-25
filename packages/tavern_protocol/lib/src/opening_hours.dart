import 'package:meta/meta.dart';
import 'package:tavern_core/tavern_core.dart';

import 'json_fields.dart';

/// Different hours on one date, such as a holiday. Replaces the whole weekday.
@immutable
class const SpecialDayDto._({
  /// The date, as midnight UTC.
  required final DateTime date,

  /// When the venue is open, in order. Empty means closed all day.
  required final List<OpeningPeriod> periods,

  /// Why, such as "Christmas".
  required final LocalizedText? note,
}) {
  /// Creates a validated [SpecialDayDto]. Only the date of [date] counts.
  factory SpecialDayDto({
    required DateTime date,
    List<OpeningPeriod> periods = const [],
    LocalizedText? note,
  }) {
    if (date.year < 2000 || date.year > 9999) {
      throw ArgumentError.value(date, 'date', 'Expected a year from 2000.');
    }
    return SpecialDayDto._(
      date: DateTime.utc(date.year, date.month, date.day),
      periods: _sorted(periods),
      note: note,
    );
  }

  /// Decodes and validates a [SpecialDayDto] from JSON.
  factory SpecialDayDto.fromJson(Map<String, Object?> json) => SpecialDayDto(
    date: dateField(json, 'date'),
    periods: listField(json, 'periods', _periodFromJson),
    note: switch (field<Map<String, Object?>?>(json, 'note')) {
      null => null,
      final text => LocalizedText.fromJson(text),
    },
  );

  /// Serializes this day to JSON, with a date such as `2026-12-25`.
  Map<String, Object?> toJson() => {
    'date': dateText(date),
    'periods': [for (final period in periods) _periodToJson(period)],
    'note': ?note?.toJson(),
  };

  /// Returns a copy with the given fields replaced.
  SpecialDayDto copyWith({
    DateTime? date,
    List<OpeningPeriod>? periods,
    LocalizedText? Function()? note,
  }) => SpecialDayDto(
    date: date ?? this.date,
    periods: periods ?? this.periods,
    note: note == null ? this.note : note(),
  );

  @override
  bool operator ==(Object other) =>
      other is SpecialDayDto &&
      other.date == date &&
      listEquals(other.periods, periods) &&
      other.note == note;

  @override
  int get hashCode => Object.hash(date, Object.hashAll(periods), note);

  @override
  String toString() => 'SpecialDayDto(${toJson()['date']}, $periods)';
}

/// When the venue is open, in its own local time.
///
/// Periods of the normal week never overlap, and neither do those of special
/// days. A special day does not cut short a night that began the day before, so
/// where the two kinds meet they may overlap: the venue is open in both.
@immutable
class const OpeningHoursDto._({
  /// Hours of a normal week, in order. A day that is missing is closed.
  required final Map<Weekday, List<OpeningPeriod>> weekly,

  /// Dates with different hours, in order.
  required final List<SpecialDayDto> specialDays,
}) {
  /// Creates validated [OpeningHoursDto]. The default says nothing about when
  /// the venue is open; see [isEmpty].
  factory OpeningHoursDto({
    Map<Weekday, List<OpeningPeriod>> weekly = const {},
    List<SpecialDayDto> specialDays = const [],
  }) {
    final dates = {for (final day in specialDays) day.date};
    if (dates.length != specialDays.length) {
      throw ArgumentError.value(specialDays, 'specialDays', 'Duplicate date.');
    }
    final week = [
      for (final MapEntry(:key, :value) in weekly.entries)
        for (final period in value) (key.index, period),
    ];
    if (OpeningPeriod.overlap(week, cycleDays: 7)) {
      throw ArgumentError.value(weekly, 'weekly', 'Overlapping hours.');
    }
    final special = [
      for (final day in specialDays)
        for (final period in day.periods)
          (day.date.difference(_firstDate).inDays, period),
    ];
    if (OpeningPeriod.overlap(special)) {
      throw ArgumentError.value(
        specialDays,
        'specialDays',
        'Overlapping hours.',
      );
    }
    return OpeningHoursDto._(
      weekly: Map.unmodifiable({
        for (final day in Weekday.values)
          if (weekly[day] case final periods? when periods.isNotEmpty)
            day: _sorted(periods),
      }),
      specialDays: List.unmodifiable(
        specialDays.toList()..sort((a, b) => a.date.compareTo(b.date)),
      ),
    );
  }

  /// Decodes and validates [OpeningHoursDto] from JSON.
  factory OpeningHoursDto.fromJson(Map<String, Object?> json) {
    final weekly = field<Map<String, Object?>>(json, 'weekly');
    final days = Weekday.values.asNameMap();
    return OpeningHoursDto(
      weekly: {
        for (final name in weekly.keys)
          days[name] ??
                  (throw ArgumentError.value(name, 'weekly', 'Not a weekday.')):
              listField(weekly, name, _periodFromJson),
      },
      specialDays: listField(json, 'specialDays', SpecialDayDto.fromJson),
    );
  }

  static final _firstDate = DateTime.utc(2000);

  /// Whether the venue has not entered any hours. That is not the same as
  /// always closed, so show nothing.
  bool get isEmpty => weekly.isEmpty && specialDays.isEmpty;

  /// The special day on the date of [date], if there is one.
  SpecialDayDto? specialDayOn(DateTime date) {
    final day = DateTime.utc(date.year, date.month, date.day);
    return specialDays.where((special) => special.date == day).firstOrNull;
  }

  /// Periods that start on the date of [date]. Empty means closed.
  List<OpeningPeriod> periodsOn(DateTime date) =>
      specialDayOn(date)?.periods ?? weekly[Weekday.of(date)] ?? const [];

  /// Whether the venue is open at [time] on its own clock, or `null` if it has
  /// said nothing about that day.
  bool? isOpenAt(DateTime time) {
    if (weekly.isEmpty && specialDayOn(time) == null && !_runsLate(time)) {
      return null;
    }
    final minute = time.hour * 60 + time.minute;
    return _runsLate(time) ||
        periodsOn(time).any(
          (period) =>
              period.opensAt <= minute &&
              minute < period.opensAt + period.length,
        );
  }

  /// Whether a period that began the day before still runs at [time].
  bool _runsLate(DateTime time) =>
      periodsOn(DateTime.utc(time.year, time.month, time.day - 1)).any(
        (period) =>
            period.opensAt + period.length >
            OpeningPeriod.minutesPerDay + time.hour * 60 + time.minute,
      );

  /// Serializes these hours to JSON, without closed weekdays.
  Map<String, Object?> toJson() => {
    'weekly': {
      for (final MapEntry(:key, :value) in weekly.entries)
        key.name: [for (final period in value) _periodToJson(period)],
    },
    'specialDays': [for (final day in specialDays) day.toJson()],
  };

  /// Returns a copy with the given fields replaced.
  OpeningHoursDto copyWith({
    Map<Weekday, List<OpeningPeriod>>? weekly,
    List<SpecialDayDto>? specialDays,
  }) => OpeningHoursDto(
    weekly: weekly ?? this.weekly,
    specialDays: specialDays ?? this.specialDays,
  );

  @override
  bool operator ==(Object other) =>
      other is OpeningHoursDto &&
      other.weekly.length == weekly.length &&
      weekly.entries.every(
        (day) => listEquals(other.weekly[day.key] ?? const [], day.value),
      ) &&
      listEquals(other.specialDays, specialDays);

  @override
  int get hashCode => Object.hash(
    Object.hashAll([
      for (final day in Weekday.values) Object.hashAll(weekly[day] ?? const []),
    ]),
    Object.hashAll(specialDays),
  );

  @override
  String toString() => 'OpeningHoursDto($weekly, $specialDays)';
}

List<OpeningPeriod> _sorted(List<OpeningPeriod> periods) => List.unmodifiable(
  periods.toList()..sort((a, b) => a.opensAt.compareTo(b.opensAt)),
);

OpeningPeriod _periodFromJson(Map<String, Object?> json) => OpeningPeriod.parse(
  opens: field(json, 'opens'),
  closes: field(json, 'closes'),
);

Map<String, Object?> _periodToJson(OpeningPeriod period) => {
  'opens': period.opens,
  'closes': period.closes,
};
