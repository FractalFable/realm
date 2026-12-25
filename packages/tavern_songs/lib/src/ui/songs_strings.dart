import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';

/// This package's texts. They move to `realm_l10n` once that package exists.
enum SongsStrings {
  en(
    open: 'Ask for a song',
    back: 'Back',
    hint: 'Our staff see your wish and decide what they play.',
    song: 'Song',
    artist: 'Artist, if you know',
    badText: 'Please enter a short text, without line breaks.',
    noSong: 'Please enter the name of the song.',
    venueCode: 'Code of the venue',
    codeUse: 'It is on the board here, and shows us that you are in.',
    badCode: 'Please enter the four characters from the board here.',
    send: 'Send to the staff',
    sending: 'Sending',
    sent: 'Our staff have your wish.',
    yours: 'Songs your table asked for',
    waiting: 'Waiting',
    played: 'Played',
    declined: 'Not this time',
    tooMany:
        'Your table is waiting for $maxWaitingSongs songs. You can ask for '
        'another one when our staff have played one.',
    wrongCode:
        'This code is wrong, or there is a new one. Please look at the board, '
        'or ask our staff.',
    codeBlocked:
        'There were too many wrong codes. Please ask our staff, or try again '
        'in ten minutes.',
    tooOften: 'That was a lot at once. Please try again in a minute.',
    tableGone:
        'The code of your table is no longer valid. Please ask our staff.',
    unreachable:
        'We could not reach the server. Send it again; we never get it twice.',
    failed: 'Something went wrong. Please try again.',
  ),
  sl(
    open: 'Zaželite si pesem',
    back: 'Nazaj',
    hint: 'Osebje vidi vašo željo in odloči, kaj bo predvajalo.',
    song: 'Pesem',
    artist: 'Izvajalec, če ga poznate',
    badText: 'Vnesite kratko besedilo brez prelomov vrstic.',
    noSong: 'Vnesite naslov pesmi.',
    venueCode: 'Koda lokala',
    codeUse: 'Napisana je na tabli v lokalu, da vemo, da ste pri nas.',
    badCode: 'Vnesite štiri znake s table v lokalu.',
    send: 'Pošlji osebju',
    sending: 'Pošiljanje',
    sent: 'Osebje je prejelo vašo željo.',
    yours: 'Želje vaše mize',
    waiting: 'Čaka',
    played: 'Predvajano',
    declined: 'Tokrat ne',
    tooMany:
        'Vaša miza že čaka na toliko pesmi, kot jih lahko: $maxWaitingSongs. '
        'Novo si lahko zaželite, ko osebje eno predvaja.',
    wrongCode:
        'Koda ni prava ali pa je že nova. Poglejte na tablo ali vprašajte '
        'osebje.',
    codeBlocked:
        'Preveč napačnih kod. Vprašajte osebje ali poskusite znova čez deset '
        'minut.',
    tooOften: 'To je bilo veliko naenkrat. Poskusite znova čez minuto.',
    tableGone: 'Koda vaše mize ne velja več. Vprašajte osebje.',
    unreachable:
        'Strežnik ni dosegljiv. Pošljite znova; želje ne bomo dobili dvakrat.',
    failed: 'Nekaj je šlo narobe. Poskusite znova.',
  );

  const SongsStrings({
    required this.open,
    required this.back,
    required this.hint,
    required this.song,
    required this.artist,
    required this.badText,
    required this.noSong,
    required this.venueCode,
    required this.codeUse,
    required this.badCode,
    required this.send,
    required this.sending,
    required this.sent,
    required this.yours,
    required this.waiting,
    required this.played,
    required this.declined,
    required this.tooMany,
    required this.wrongCode,
    required this.codeBlocked,
    required this.tooOften,
    required this.tableGone,
    required this.unreachable,
    required this.failed,
  });

  final String open;
  final String back;
  final String hint;
  final String song;
  final String artist;
  final String badText;
  final String noSong;
  final String venueCode;
  final String codeUse;
  final String badCode;
  final String send;
  final String sending;
  final String sent;
  final String yours;
  final String waiting;
  final String played;
  final String declined;
  final String tooMany;
  final String wrongCode;
  final String codeBlocked;
  final String tooOften;
  final String tableGone;
  final String unreachable;
  final String failed;

  /// The texts for [languageCode], or the English ones.
  static SongsStrings fromCode(String languageCode) =>
      values.asNameMap()[languageCode] ?? en;

  /// What became of a song.
  String status(SongRequestStatus status) => switch (status) {
    .waiting => waiting,
    .played => played,
    .declined => declined,
  };

  /// What to tell guests about [error].
  String explain(ApiError error) => switch (error) {
    ApiError(fieldErrors: {'venueCode': 'missing'}) => badCode,
    ApiError(fieldErrors: {'venueCode': 'blocked'}) => codeBlocked,
    ApiError(fieldErrors: {'venueCode': _}) => wrongCode,
    ApiError(code: .conflict) => tooMany,
    ApiError(code: .rateLimited) => tooOften,
    ApiError(code: .notFound) => tableGone,
    ApiError(code: .networkError || .serviceUnavailable) => unreachable,
    _ => failed,
  };
}
