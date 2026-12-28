import 'package:flutter/widgets.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// This package's texts. They move to `realm_l10n` once that package exists.
enum StaffReservationsStrings {
  en(
    title: 'Reservations',
    loading: 'Loading the reservations',
    empty: 'Nobody has reserved a table. New ones show up here by themselves.',
    toAnswer: 'To answer',
    today: 'Today',
    tomorrow: 'Tomorrow',
    requested: 'Waiting for your answer',
    accepted: 'Confirmed',
    declined: 'Declined',
    cancelled: 'Cancelled by the guest',
    arrived: 'Here',
    noTable: 'No table yet',
    accept: 'Accept',
    decline: 'Decline',
    acceptAfterAll: 'Accept after all',
    changeTable: 'Change table',
    isHere: 'They are here',
    notHere: 'Not here yet',
    whichTable: 'Which table?',
    save: 'Save',
    back: 'Back',
    declineTitle: 'Decline this reservation?',
    declineHint:
        'The guest hears of it at once. Call them if they need to know why.',
    outdated: 'We cannot reach the server. This list may be out of date.',
    retry: 'Try again',
    changed: 'Something has changed meanwhile. Look again.',
    unreachable: 'We could not reach the server. Try again.',
    failed: 'Something went wrong. Try again.',
  ),
  sl(
    title: 'Rezervacije',
    loading: 'Nalaganje rezervacij',
    empty: 'Nihče še ni rezerviral mize. Nove rezervacije se tu pokažejo same.',
    toAnswer: 'Čakajo na odgovor',
    today: 'Danes',
    tomorrow: 'Jutri',
    requested: 'Čaka na vaš odgovor',
    accepted: 'Potrjeno',
    declined: 'Zavrnjeno',
    cancelled: 'Gost je odpovedal',
    arrived: 'Tukaj',
    noTable: 'Še brez mize',
    accept: 'Sprejmi',
    decline: 'Zavrni',
    acceptAfterAll: 'Vseeno sprejmi',
    changeTable: 'Zamenjaj mizo',
    isHere: 'Gostje so tu',
    notHere: 'Še jih ni',
    whichTable: 'Katera miza?',
    save: 'Shrani',
    back: 'Nazaj',
    declineTitle: 'Želite zavrniti rezervacijo?',
    declineHint: 'Gost to takoj izve. Pokličite ga, če mora vedeti, zakaj.',
    outdated: 'Strežnik ni dosegljiv. Ta seznam je morda zastarel.',
    retry: 'Poskusi znova',
    changed: 'Medtem se je nekaj spremenilo. Poglejte znova.',
    unreachable: 'Strežnik ni dosegljiv. Poskusite znova.',
    failed: 'Nekaj je šlo narobe. Poskusite znova.',
  );

  const StaffReservationsStrings({
    required this.title,
    required this.loading,
    required this.empty,
    required this.toAnswer,
    required this.today,
    required this.tomorrow,
    required this.requested,
    required this.accepted,
    required this.declined,
    required this.cancelled,
    required this.arrived,
    required this.noTable,
    required this.accept,
    required this.decline,
    required this.acceptAfterAll,
    required this.changeTable,
    required this.isHere,
    required this.notHere,
    required this.whichTable,
    required this.save,
    required this.back,
    required this.declineTitle,
    required this.declineHint,
    required this.outdated,
    required this.retry,
    required this.changed,
    required this.unreachable,
    required this.failed,
  });

  final String title;
  final String loading;
  final String empty;
  final String toAnswer;
  final String today;
  final String tomorrow;
  final String requested;
  final String accepted;
  final String declined;
  final String cancelled;
  final String arrived;
  final String noTable;
  final String accept;
  final String decline;
  final String acceptAfterAll;
  final String changeTable;
  final String isHere;
  final String notHere;
  final String whichTable;
  final String save;
  final String back;
  final String declineTitle;
  final String declineHint;
  final String outdated;
  final String retry;
  final String changed;
  final String unreachable;
  final String failed;

  /// The texts in the language of the device, or in English.
  static StaffReservationsStrings of(BuildContext context) =>
      values.asNameMap()[View.of(context)
          .platformDispatcher
          .locale
          .languageCode] ??
      en;

  static const _days = {
    en: ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'],
    sl: ['pon.', 'tor.', 'sre.', 'čet.', 'pet.', 'sob.', 'ned.'],
  };
  static const _months = [
    ...['January', 'February', 'March', 'April', 'May', 'June', 'July'],
    ...['August', 'September', 'October', 'November', 'December'],
  ];

  /// The day of [at], such as `Today`, or `Fri 19 June`. The venue's clock shows
  /// [now].
  String day(DateTime at, {required DateTime now}) {
    final days = DateTime.utc(
      at.year,
      at.month,
      at.day,
    ).difference(DateTime.utc(now.year, now.month, now.day)).inDays;
    final name = _days[this]![at.weekday - 1];
    return switch (days) {
      0 => today,
      1 => tomorrow,
      _ => switch (this) {
        en => '$name ${at.day} ${_months[at.month - 1]}',
        sl => '$name ${at.day}. ${at.month}.',
      },
    };
  }

  /// Such as `19:30`.
  String time(DateTime at) =>
      OpeningPeriod.formatTime(at.hour * 60 + at.minute);

  /// Such as `4 people`.
  String people(int count) => switch (this) {
    en => count == 1 ? '1 person' : '$count people',
    sl => switch (count % 100) {
      1 => '$count oseba',
      2 => '$count osebi',
      3 || 4 => '$count osebe',
      _ => '$count oseb',
    },
  };

  /// Such as `Table 12 · Terrace`.
  String table(GuestTableDto table) => [
    switch (this) {
      en => 'Table ${table.name}',
      sl => 'Miza ${table.name}',
    },
    ?table.zone,
  ].join(' · ');

  /// Says that [others] have the table around the same time.
  String alsoAt(List<ReservationDto> others) {
    final names = [for (final one in others) '${time(one.at)} ${one.name}']
        .join(', ');
    return switch (this) {
      en => 'Also reserved: $names',
      sl => 'Rezervirano tudi: $names',
    };
  }

  /// Where a reservation stands.
  String status(ReservationStatus status) => switch (status) {
    .requested => requested,
    .accepted => accepted,
    .declined => declined,
    .cancelled => cancelled,
    .arrived => arrived,
  };

  /// What became of the [message] about the answer.
  String told(ReservationMessageDto message) => switch (this) {
    en => switch ((message.channel, message.state)) {
      (.email, .waiting) => 'The email to the guest is on its way',
      (.email, .sent) => 'Email sent to the guest',
      (.email, .failed) =>
        'The email to the guest may not have arrived. Please call them.',
      (.sms, .waiting) => 'The text message to the guest is on its way',
      (.sms, .sent) => 'Text message sent to the guest',
      (.sms, .failed) =>
        'The text message to the guest may not have arrived. Please call them.',
    },
    sl => switch ((message.channel, message.state)) {
      (.email, .waiting) => 'E-pošta gostu je na poti',
      (.email, .sent) => 'E-pošta gostu je poslana',
      (.email, .failed) => 'E-pošta gosta morda ni dosegla. Pokličite ga.',
      (.sms, .waiting) => 'Sporočilo SMS gostu je na poti',
      (.sms, .sent) => 'Sporočilo SMS gostu je poslano',
      (.sms, .failed) => 'Sporočilo SMS gosta morda ni doseglo. Pokličite ga.',
    },
  };

  /// What to tell people about [error].
  String explain(ApiError error) => switch (error.code) {
    .notFound || .conflict || .validationFailed => changed,
    .networkError || .serviceUnavailable => unreachable,
    _ => failed,
  };
}
