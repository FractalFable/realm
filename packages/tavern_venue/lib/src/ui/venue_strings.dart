import 'package:material_ui/material_ui.dart';
import 'package:tavern_core/tavern_core.dart';

/// This package's texts. They move to `realm_l10n` once that package exists.
enum VenueStrings {
  en(
    loading: 'Loading',
    failed: 'We could not reach the server.',
    retry: 'Try again',
    title: 'Opening hours',
    specialDays: 'Special days',
    today: 'Open today',
    openUntil: 'Open until',
    closedToday: 'Closed today',
    closed: 'Closed',
    allDay: '24 hours',
    done: 'Close',
    weekdays: [
      ...['Monday', 'Tuesday', 'Wednesday', 'Thursday'],
      ...['Friday', 'Saturday', 'Sunday'],
    ],
  ),
  sl(
    loading: 'Nalaganje',
    failed: 'Strežnik ni dosegljiv.',
    retry: 'Poskusi znova',
    title: 'Delovni čas',
    specialDays: 'Posebni dnevi',
    today: 'Danes odprto',
    openUntil: 'Odprto do',
    closedToday: 'Danes zaprto',
    closed: 'Zaprto',
    allDay: '24 ur',
    done: 'Zapri',
    weekdays: [
      ...['Ponedeljek', 'Torek', 'Sreda', 'Četrtek'],
      ...['Petek', 'Sobota', 'Nedelja'],
    ],
  );

  const VenueStrings({
    required this.loading,
    required this.failed,
    required this.retry,
    required this.title,
    required this.specialDays,
    required this.today,
    required this.openUntil,
    required this.closedToday,
    required this.closed,
    required this.allDay,
    required this.done,
    required this.weekdays,
  });

  /// Read aloud while the app starts.
  final String loading;

  /// Shown when the app cannot start.
  final String failed;

  /// Label of the retry button.
  final String retry;

  /// Title of the opening hours.
  final String title;

  /// Title above dates with different hours.
  final String specialDays;

  /// Before today's hours.
  final String today;

  /// Before the closing time of a night that began yesterday.
  final String openUntil;

  /// In place of today's hours.
  final String closedToday;

  /// In place of a day's hours.
  final String closed;

  /// In place of the times when open around the clock.
  final String allDay;

  /// Label of the button that closes the opening hours.
  final String done;

  /// Names of the days, from Monday.
  final List<String> weekdays;

  /// The texts for a [languageCode], or English.
  static VenueStrings fromCode(String languageCode) =>
      values.asNameMap()[languageCode] ?? en;

  /// The name of [day].
  String weekday(Weekday day) => weekdays[day.index];

  /// Writes [date] the way this language does.
  String date(DateTime date) => switch (this) {
    .en => const DefaultMaterialLocalizations().formatShortDate(date),
    .sl => '${date.day}. ${date.month}. ${date.year}',
  };

  /// Writes [periods] of one day, such as `10:00–14:00, 17:00–02:00`.
  String periods(List<OpeningPeriod> periods) => periods.isEmpty
      ? closed
      : [
          for (final period in periods)
            if (period.length == OpeningPeriod.minutesPerDay)
              allDay
            else
              '${period.opens}–${period.closes}',
        ].join(', ');
}
