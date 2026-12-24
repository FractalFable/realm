import 'package:meta/meta.dart';

import 'localized_text.dart';
import 'menu_rules.dart';
import 'opening_period.dart';

/// The most events that a venue can keep, past ones included.
const maxEvents = 500;

/// The most photo galleries that a venue can have.
const maxGalleries = 50;

/// The most photos in one gallery.
const maxGalleryPhotos = 60;

/// The most photos of a venue altogether. They are in the database, and so in
/// every backup of it.
const maxVenuePhotos = 300;

/// The most bytes that a photo can have.
const maxPhotoBytes = 1024 * 1024;

/// The most bytes that the small version of a photo can have.
const maxSmallPhotoBytes = 100 * 1024;

/// The most pixels that a photo can have on its longer side.
const maxPhotoSide = 1600;

/// The most pixels that the small version can have on its longer side.
const maxSmallPhotoSide = 480;

/// Whether [text] can be the title of an event or a gallery: one line, not too
/// long. The same rules as for a name on the menu.
bool isEventTitle(LocalizedText text) => isMenuName(text);

/// Whether [text] can describe an event. It can have line breaks.
bool isEventDescription(LocalizedText text) => isMenuDescription(text);

/// When an event is, in the venue's local time.
@immutable
class const EventTime._({
  /// The date it starts on, as midnight UTC.
  required final DateTime day,

  /// Minutes from midnight to the start, 0 to 1439.
  required final int startsAt,

  /// Minutes from midnight to the end, or `null` if nobody knows. At or before
  /// the start means the next day.
  required final int? endsAt,
}) {
  /// Creates a validated [EventTime]. Only the date of [day] counts.
  factory EventTime({
    required DateTime day,
    required int startsAt,
    int? endsAt,
  }) {
    if (day.year < 2000 || day.year > 9999) {
      throw ArgumentError.value(day, 'day', 'Expected a year from 2000.');
    }
    for (final (name, value) in [('startsAt', startsAt), ('endsAt', endsAt)]) {
      if (value != null &&
          (value < 0 || value >= OpeningPeriod.minutesPerDay)) {
        throw ArgumentError.value(value, name, 'Expected 0 to 1439 minutes.');
      }
    }
    return EventTime._(
      day: DateTime.utc(day.year, day.month, day.day),
      startsAt: startsAt,
      endsAt: endsAt,
    );
  }

  /// How long an event counts as going on if nobody said when it ends.
  static const _usualMinutes = 6 * 60;

  /// The start, such as `20:00`.
  String get starts => OpeningPeriod.formatTime(startsAt);

  /// The end, such as `02:00`, or `null`.
  String? get ends => switch (endsAt) {
    null => null,
    final minutes => OpeningPeriod.formatTime(minutes),
  };

  /// Whether it is over at [now], which is the venue's local time.
  bool isOverAt(DateTime now) {
    final minutes = switch (endsAt) {
      null => _usualMinutes,
      final end => OpeningPeriod(opensAt: startsAt, closesAt: end).length,
    };
    // Both as UTC, so that no clock change comes in between.
    final end = day.add(Duration(minutes: startsAt + minutes));
    return !DateTime.utc(
      now.year,
      now.month,
      now.day,
      now.hour,
      now.minute,
    ).isBefore(end);
  }

  @override
  bool operator ==(Object other) =>
      other is EventTime &&
      other.day == day &&
      other.startsAt == startsAt &&
      other.endsAt == endsAt;

  @override
  int get hashCode => Object.hash(day, startsAt, endsAt);

  @override
  String toString() => 'EventTime($day, $starts, $ends)';
}
