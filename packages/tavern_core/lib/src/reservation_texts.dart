import 'guest_language.dart';
import 'opening_period.dart';

const _days = {
  GuestLanguage.en: ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'],
  GuestLanguage.sl: ['pon.', 'tor.', 'sre.', 'čet.', 'pet.', 'sob.', 'ned.'],
  GuestLanguage.de: ['Mo.', 'Di.', 'Mi.', 'Do.', 'Fr.', 'Sa.', 'So.'],
  GuestLanguage.it: ['lun', 'mar', 'mer', 'gio', 'ven', 'sab', 'dom'],
  GuestLanguage.hr: ['pon.', 'uto.', 'sri.', 'čet.', 'pet.', 'sub.', 'ned.'],
};
const _months = [
  ...['January', 'February', 'March', 'April', 'May', 'June', 'July'],
  ...['August', 'September', 'October', 'November', 'December'],
];

/// How the guest app and the messages to guests write about a reservation.
extension ReservationTexts on GuestLanguage {
  /// Such as `Fri 19 June`.
  String reservationDate(DateTime date) {
    final day = _days[this]![date.weekday - 1];
    return switch (this) {
      .en => '$day ${date.day} ${_months[date.month - 1]}',
      .sl => '$day ${date.day}. ${date.month}.',
      .de => '$day, ${date.day}.${date.month}.',
      .it => '$day ${date.day}/${date.month}',
      .hr => '$day, ${date.day}. ${date.month}.',
    };
  }

  /// Such as `Fri 19 June, 19:30`.
  String reservationMoment(DateTime at) =>
      '${reservationDate(at)}, '
      '${OpeningPeriod.formatTime(at.hour * 60 + at.minute)}';

  /// Such as `4 people`.
  String reservationPeople(int count) => switch (this) {
    .en => count == 1 ? '1 person' : '$count people',
    .sl => switch (count % 100) {
      1 => '$count oseba',
      2 => '$count osebi',
      3 || 4 => '$count osebe',
      _ => '$count oseb',
    },
    .de => count == 1 ? '1 Person' : '$count Personen',
    .it => count == 1 ? '1 persona' : '$count persone',
    .hr => switch ((count % 10, count % 100)) {
      (_, 12 || 13 || 14) => '$count osoba',
      (2 || 3 || 4, _) => '$count osobe',
      _ => '$count osoba',
    },
  };
}
