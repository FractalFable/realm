import 'package:tavern_core/tavern_core.dart';

import '../repositories/reservation_repository.dart' show GuestReservation;

/// What a guest reads about their [reservation] in an email from [venueName].
/// They can change their mind at [website], if the server knows its address.
({String subject, String text}) reservationEmail(
  GuestReservation reservation, {
  required String venueName,
  required GuestLanguage language,
  required Uri? website,
}) {
  final words = _words[language]!;
  final isAccepted = reservation.status == .accepted;
  return (
    subject: '$venueName: ${isAccepted ? words.confirmed : words.refused}',
    text: [
      if (isAccepted) words.confirmedLong else words.refusedLong,
      [
        language.reservationMoment(reservation.at),
        language.reservationPeople(reservation.guests),
      ].join('\n'),
      if (website != null)
        '${isAccepted ? words.cancelHere : words.tryAgainHere}\n$website',
      venueName,
    ].join('\n\n'),
  );
}

/// The same as a text message, which costs more the longer it is.
String reservationSms(
  GuestReservation reservation, {
  required String venueName,
  required GuestLanguage language,
}) {
  final words = _words[language]!;
  return '$venueName: '
      '${reservation.status == .accepted ? words.confirmed : words.refused}: '
      '${language.reservationMoment(reservation.at)}, '
      '${language.reservationPeople(reservation.guests)}.';
}

typedef _Words = ({
  String confirmed,
  String refused,
  String confirmedLong,
  String refusedLong,
  String cancelHere,
  String tryAgainHere,
});

/// They address nobody by name. Anybody can enter another person's address, and
/// could write to them that way.
const Map<GuestLanguage, _Words> _words = {
  .en: (
    confirmed: 'your table is reserved',
    refused: 'sorry, we have no table for you',
    confirmedLong: 'Your table is reserved. See you then!',
    refusedLong: 'Sorry, we have no table for you at this time.',
    cancelHere:
        'If you cannot come, please cancel on our website, in the browser in '
        'which you reserved:',
    tryAgainHere: 'You can ask for another time on our website:',
  ),
  .sl: (
    confirmed: 'vaša miza je rezervirana',
    refused: 'žal za vas nimamo mize',
    confirmedLong: 'Vaša miza je rezervirana. Se vidimo!',
    refusedLong: 'Žal ob tem času za vas nimamo mize.',
    cancelHere:
        'Če ne morete priti, rezervacijo odpovejte na naši spletni strani, v '
        'brskalniku, v katerem ste rezervirali:',
    tryAgainHere: 'Na naši spletni strani lahko izberete drug termin:',
  ),
  .de: (
    confirmed: 'Ihr Tisch ist reserviert',
    refused: 'leider haben wir keinen Tisch für Sie',
    confirmedLong: 'Ihr Tisch ist reserviert. Bis dann!',
    refusedLong: 'Leider haben wir zu dieser Zeit keinen Tisch für Sie.',
    cancelHere:
        'Wenn Sie nicht kommen können, stornieren Sie bitte auf unserer '
        'Website, in dem Browser, in dem Sie reserviert haben:',
    tryAgainHere: 'Auf unserer Website können Sie eine andere Zeit wählen:',
  ),
  .it: (
    confirmed: 'il vostro tavolo è prenotato',
    refused: 'purtroppo non abbiamo un tavolo per voi',
    confirmedLong: 'Il vostro tavolo è prenotato. A presto!',
    refusedLong: "Purtroppo a quell'ora non abbiamo un tavolo per voi.",
    cancelHere:
        'Se non potete venire, annullate sul nostro sito, nel browser con cui '
        'avete prenotato:',
    tryAgainHere: 'Sul nostro sito potete scegliere un altro orario:',
  ),
  .hr: (
    confirmed: 'vaš stol je rezerviran',
    refused: 'nažalost nemamo stol za vas',
    confirmedLong: 'Vaš stol je rezerviran. Vidimo se!',
    refusedLong: 'Nažalost u to vrijeme nemamo stol za vas.',
    cancelHere:
        'Ako ne možete doći, otkažite na našoj web stranici, u pregledniku u '
        'kojem ste rezervirali:',
    tryAgainHere: 'Na našoj web stranici možete odabrati drugi termin:',
  ),
};
