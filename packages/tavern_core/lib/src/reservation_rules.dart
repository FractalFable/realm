import 'one_line.dart';

/// The most people that guests can ask for a table for. Larger groups have to
/// talk to the staff.
const maxReservationGuests = 20;

/// How many days ahead guests can ask for a table, after today.
const maxReservationDaysAhead = 60;

/// How long before guests come they have to ask, so that staff can answer.
const minReservationNotice = Duration(hours: 1);

/// The minutes between two times that guests can choose.
const reservationStep = 30;

/// How many minutes before the venue closes guests can come at the latest.
const lastReservationBeforeClosing = 60;

/// How long a table is likely taken after guests come. Staff see what else is
/// planned there in that time. It never refuses anything.
const reservationLength = Duration(hours: 2);

/// How long after the time of a reservation everything about it goes away, with
/// the guest's name and phone number.
const reservationKeptAfter = Duration(days: 1);

/// How long after a refusal or a cancellation everything about it goes away, if
/// that is earlier.
const closedReservationKept = Duration(days: 7);

/// The most characters that the name of a guest who wants a table can have.
const maxReservationNameLength = 60;

/// [input] as it is stored for a guest who wants a table, or `null` if it is
/// too long, looks blank, or has characters that could make it look like
/// another name.
String? normalizeReservationName(String input) {
  final name = normalizeLine(input, maxLength: maxReservationNameLength);
  return name == null || name.contains(_halfCharacter) ? null : name;
}

/// Half of an emoji, which Postgres refuses.
final _halfCharacter = RegExp(r'[\ud800-\udfff]', unicode: true);

/// [input] as a phone number is stored, such as `+15550100123`, or `null` if it
/// is not one. People can type spaces and the usual signs in between.
String? normalizePhone(String input) {
  final text = input.trim();
  final digits = text.replaceAll(_phoneSigns, '');
  return _phone.hasMatch(digits) ? digits : null;
}

final _phoneSigns = RegExp(r'[\s()./\-\u2010-\u2013]');
final _phone = RegExp(r'^\+?[0-9]{6,15}$');

/// Where a guest's wish for a table stands.
enum ReservationStatus {
  /// Staff have not answered yet.
  requested,

  /// Staff keep a table free.
  accepted,

  /// Staff have no table, or had to take back their word.
  declined,

  /// The guest does not come after all.
  cancelled,

  /// The guests are here.
  arrived;

  /// Parses a [ReservationStatus] from its [name].
  static ReservationStatus fromName(String name) =>
      values.asNameMap()[name] ??
      (throw ArgumentError.value(name, 'status', 'Unknown ReservationStatus.'));

  /// Whether the guests may still come.
  bool get isOpen => this == requested || this == accepted;

  /// Whether staff can say [next] now. They can correct themselves, but only
  /// the guest cancels, and that is final.
  bool canBecome(ReservationStatus next) => switch (next) {
    accepted || declined => this != cancelled,
    arrived => this == accepted || this == arrived,
    requested || cancelled => false,
  };
}
