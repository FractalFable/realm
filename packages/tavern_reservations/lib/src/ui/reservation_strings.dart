import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';

/// This package's texts. They move to `realm_l10n` once that package exists.
enum ReservationStrings {
  en(
    open: 'Reserve a table',
    title: 'Reservations',
    back: 'Back',
    waitingShort: 'Reservation sent',
    acceptedShort: 'Table reserved',
    yours: 'Your reservations',
    requested: 'Waiting for our staff to answer',
    accepted: 'Confirmed. See you then!',
    declined: 'Sorry, we have no table for you then',
    cancelled: 'Cancelled',
    arrived: 'You are here. Enjoy!',
    lost:
        'Your reservation may not have reached us. Please send it again, or '
        'call us.',
    follow:
        'The answer appears here, in this browser. If something is unclear, '
        'our staff will call you.',
    cancel: 'Cancel',
    cancelTitle: 'Cancel this reservation?',
    cancelYes: 'Cancel it',
    cancelNo: 'Keep it',
    another: 'Reserve another table',
    loading: 'Loading the times',
    noDays: 'You cannot reserve a table right now. Please call us.',
    day: 'Day',
    time: 'Time',
    guests: 'Number of people',
    more: 'More than $maxReservationGuests? Please call us.',
    name: 'Your name',
    phone: 'Phone number',
    note: 'Anything we should know?',
    noteHelp: 'Such as a high chair. You can leave it empty.',
    privacy:
        'Only our staff see your name and phone number. We delete them soon '
        'after your visit.',
    choose: 'Please choose.',
    badName: 'Please enter a short name.',
    badPhone: 'Please enter a phone number, such as +1 555 010 0123.',
    badNote: 'Please write up to $maxOrderNoteLength characters.',
    send: 'Ask for a table',
    sending: 'Sending',
    retry: 'Try again',
    notThen: 'This time is no longer free. Please choose another one.',
    busy: 'We cannot take more reservations here right now. Please call us.',
    tooOften: 'That was a lot at once. Please try again in a minute.',
    cannotCancel: 'You can no longer cancel here. Please call us.',
    cancelUnreachable: 'We could not reach the server. Please try again.',
    unreachable:
        'We could not reach the server. Send it again; we never get it twice.',
    failed: 'Something went wrong. Please try again.',
  ),
  sl(
    open: 'Rezervirajte mizo',
    title: 'Rezervacije',
    back: 'Nazaj',
    waitingShort: 'Rezervacija poslana',
    acceptedShort: 'Miza rezervirana',
    yours: 'Vaše rezervacije',
    requested: 'Čaka na odgovor osebja',
    accepted: 'Potrjeno. Se vidimo!',
    declined: 'Žal takrat za vas nimamo mize',
    cancelled: 'Odpovedano',
    arrived: 'Tu ste. Dobrodošli!',
    lost:
        'Rezervacija nas morda ni dosegla. Pošljite jo še enkrat ali nas '
        'pokličite.',
    follow:
        'Odgovor se pokaže tukaj, v tem brskalniku. Če bo kaj nejasno, vas '
        'pokličemo.',
    cancel: 'Odpovej',
    cancelTitle: 'Želite odpovedati rezervacijo?',
    cancelYes: 'Odpovej',
    cancelNo: 'Obdrži',
    another: 'Rezervirajte še eno mizo',
    loading: 'Nalaganje terminov',
    noDays: 'Mize trenutno ni mogoče rezervirati. Pokličite nas.',
    day: 'Dan',
    time: 'Ura',
    guests: 'Število oseb',
    more: 'Vas je več kot $maxReservationGuests? Pokličite nas.',
    name: 'Vaše ime',
    phone: 'Telefonska številka',
    note: 'Naj še kaj vemo?',
    noteHelp: 'Na primer otroški stolček. Lahko pustite prazno.',
    privacy:
        'Vaše ime in telefonsko številko vidi samo naše osebje. Kmalu po '
        'obisku ju izbrišemo.',
    choose: 'Izberite.',
    badName: 'Vnesite kratko ime.',
    badPhone: 'Vnesite telefonsko številko, na primer +1 555 010 0123.',
    badNote: 'Napišite največ $maxOrderNoteLength znakov.',
    send: 'Pošlji rezervacijo',
    sending: 'Pošiljanje',
    retry: 'Poskusi znova',
    notThen: 'Ta termin ni več na voljo. Izberite drugega.',
    busy: 'Tu trenutno ne sprejemamo več rezervacij. Pokličite nas.',
    tooOften: 'To je bilo veliko naenkrat. Poskusite znova čez minuto.',
    cannotCancel: 'Tu odpoved ni več mogoča. Pokličite nas.',
    cancelUnreachable: 'Strežnik ni dosegljiv. Poskusite znova.',
    unreachable:
        'Strežnik ni dosegljiv. Pošljite znova; rezervacije ne bomo dobili '
        'dvakrat.',
    failed: 'Nekaj je šlo narobe. Poskusite znova.',
  );

  const ReservationStrings({
    required this.open,
    required this.title,
    required this.back,
    required this.waitingShort,
    required this.acceptedShort,
    required this.yours,
    required this.requested,
    required this.accepted,
    required this.declined,
    required this.cancelled,
    required this.arrived,
    required this.lost,
    required this.follow,
    required this.cancel,
    required this.cancelTitle,
    required this.cancelYes,
    required this.cancelNo,
    required this.another,
    required this.loading,
    required this.noDays,
    required this.day,
    required this.time,
    required this.guests,
    required this.more,
    required this.name,
    required this.phone,
    required this.note,
    required this.noteHelp,
    required this.privacy,
    required this.choose,
    required this.badName,
    required this.badPhone,
    required this.badNote,
    required this.send,
    required this.sending,
    required this.retry,
    required this.notThen,
    required this.busy,
    required this.tooOften,
    required this.cannotCancel,
    required this.cancelUnreachable,
    required this.unreachable,
    required this.failed,
  });

  final String open;
  final String title;
  final String back;
  final String waitingShort;
  final String acceptedShort;
  final String yours;
  final String requested;
  final String accepted;
  final String declined;
  final String cancelled;
  final String arrived;
  final String lost;
  final String follow;
  final String cancel;
  final String cancelTitle;
  final String cancelYes;
  final String cancelNo;
  final String another;
  final String loading;
  final String noDays;
  final String day;
  final String time;
  final String guests;
  final String more;
  final String name;
  final String phone;
  final String note;
  final String noteHelp;
  final String privacy;
  final String choose;
  final String badName;
  final String badPhone;
  final String badNote;
  final String send;
  final String sending;
  final String retry;
  final String notThen;
  final String busy;
  final String tooOften;
  final String cannotCancel;
  final String cancelUnreachable;
  final String unreachable;
  final String failed;

  /// The texts for [languageCode], or the English ones.
  static ReservationStrings fromCode(String languageCode) =>
      values.asNameMap()[languageCode] ?? en;

  static const _days = {
    en: ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'],
    sl: ['pon.', 'tor.', 'sre.', 'čet.', 'pet.', 'sob.', 'ned.'],
  };
  static const _months = [
    ...['January', 'February', 'March', 'April', 'May', 'June', 'July'],
    ...['August', 'September', 'October', 'November', 'December'],
  ];

  /// Such as `Fri 19 June`.
  String date(DateTime date) {
    final day = _days[this]![date.weekday - 1];
    return switch (this) {
      en => '$day ${date.day} ${_months[date.month - 1]}',
      sl => '$day ${date.day}. ${date.month}.',
    };
  }

  /// Such as `Fri 19 June, 19:30`.
  String moment(DateTime at) =>
      '${date(at)}, ${OpeningPeriod.formatTime(at.hour * 60 + at.minute)}';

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

  /// What became of a reservation.
  String status(ReservationStatus status) => switch (status) {
    .requested => requested,
    .accepted => accepted,
    .declined => declined,
    .cancelled => cancelled,
    .arrived => arrived,
  };

  /// What to tell guests about [error] after they have sent a wish.
  String explain(ApiError error) => switch (error) {
    ApiError(fieldErrors: {'at': _}) => notThen,
    ApiError(fieldErrors: {'reservations': _}) => busy,
    ApiError(code: .rateLimited) => tooOften,
    ApiError(code: .networkError || .serviceUnavailable) => unreachable,
    _ => failed,
  };

  /// What to tell guests about [error] after they have tried to cancel.
  String explainCancel(ApiError error) => switch (error.code) {
    .conflict || .notFound => cannotCancel,
    .rateLimited => tooOften,
    .networkError || .serviceUnavailable => cancelUnreachable,
    _ => failed,
  };
}
