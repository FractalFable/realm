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
  ),
  de(
    open: 'Musikwunsch',
    back: 'Zurück',
    hint:
        'Unser Personal sieht Ihren Wunsch und entscheidet, was gespielt '
        'wird.',
    song: 'Lied',
    artist: 'Interpret, falls bekannt',
    badText: 'Bitte geben Sie einen kurzen Text ohne Zeilenumbrüche ein.',
    noSong: 'Bitte geben Sie den Titel des Liedes ein.',
    venueCode: 'Code des Lokals',
    codeUse:
        'Er steht hier auf der Tafel und zeigt uns, dass Sie bei uns sind.',
    badCode: 'Bitte geben Sie die vier Zeichen von der Tafel im Lokal ein.',
    send: 'An das Personal senden',
    sending: 'Wird gesendet',
    sent: 'Unser Personal hat Ihren Wunsch bekommen.',
    yours: 'Musikwünsche von Ihrem Tisch',
    waiting: 'Wartet',
    played: 'Gespielt',
    declined: 'Diesmal nicht',
    tooMany:
        'Ihr Tisch wartet auf $maxWaitingSongs Lieder. Sie können sich ein '
        'weiteres wünschen, sobald unser Personal eines gespielt hat.',
    wrongCode:
        'Dieser Code ist falsch, oder es gibt einen neuen. Bitte schauen Sie '
        'auf die Tafel oder fragen Sie unser Personal.',
    codeBlocked:
        'Es gab zu viele falsche Codes. Bitte fragen Sie unser Personal, oder '
        'versuchen Sie es in zehn Minuten noch einmal.',
    tooOften:
        'Das war sehr viel auf einmal. Bitte versuchen Sie es in einer Minute '
        'noch einmal.',
    tableGone:
        'Der Code Ihres Tisches gilt nicht mehr. Bitte fragen Sie unser '
        'Personal.',
    unreachable:
        'Der Server ist nicht erreichbar. Senden Sie den Wunsch noch einmal; '
        'er kommt nie doppelt an.',
    failed: 'Etwas ist schiefgegangen. Bitte versuchen Sie es noch einmal.',
  ),
  it(
    open: 'Chiedi una canzone',
    back: 'Indietro',
    hint: 'Il personale vede la tua richiesta e decide che cosa suonare.',
    song: 'Canzone',
    artist: 'Artista, se lo conosci',
    badText: 'Inserisci un testo breve, senza andare a capo.',
    noSong: 'Inserisci il titolo della canzone.',
    venueCode: 'Codice del locale',
    codeUse: 'È sulla lavagna del locale e ci conferma che sei qui da noi.',
    badCode: 'Inserisci i quattro caratteri scritti sulla lavagna del locale.',
    send: 'Invia al personale',
    sending: 'Invio in corso',
    sent: 'Il personale ha ricevuto la tua richiesta.',
    yours: 'Canzoni richieste dal tuo tavolo',
    waiting: 'In attesa',
    played: 'Suonata',
    declined: 'Non questa volta',
    tooMany:
        'Il tuo tavolo aspetta già $maxWaitingSongs canzoni. Potrai chiederne '
        'un’altra quando il personale ne avrà suonata una.',
    wrongCode:
        'Questo codice è sbagliato oppure ce n’è uno nuovo. Guarda la lavagna '
        'o chiedi al personale.',
    codeBlocked:
        'Troppi codici sbagliati. Chiedi al personale oppure riprova tra '
        'dieci minuti.',
    tooOften: 'Troppe richieste in una volta. Riprova tra un minuto.',
    tableGone:
        'Il codice del tuo tavolo non è più valido. Chiedi al personale.',
    unreachable:
        'Il server non è raggiungibile. Invia di nuovo: non riceveremo mai la '
        'richiesta due volte.',
    failed: 'Qualcosa è andato storto. Riprova.',
  ),
  hr(
    open: 'Zaželite pjesmu',
    back: 'Natrag',
    hint: 'Osoblje vidi vašu želju i odlučuje što će pustiti.',
    song: 'Pjesma',
    artist: 'Izvođač, ako ga znate',
    badText: 'Unesite kratak tekst bez prijeloma redaka.',
    noSong: 'Unesite naziv pjesme.',
    venueCode: 'Kod lokala',
    codeUse: 'Napisan je na ploči u lokalu, da znamo da ste kod nas.',
    badCode: 'Unesite četiri znaka s ploče u lokalu.',
    send: 'Pošalji osoblju',
    sending: 'Slanje',
    sent: 'Osoblje je primilo vašu želju.',
    yours: 'Želje vašeg stola',
    waiting: 'Čeka',
    played: 'Puštena',
    declined: 'Ovaj put ne',
    tooMany:
        'Vaš stol već čeka najveći mogući broj pjesama: $maxWaitingSongs. '
        'Novu možete zaželjeti kad osoblje jednu pusti.',
    wrongCode:
        'Kod nije točan ili već postoji novi. Pogledajte na ploču ili pitajte '
        'osoblje.',
    codeBlocked:
        'Bilo je previše netočnih kodova. Pitajte osoblje ili pokušajte '
        'ponovno za deset minuta.',
    tooOften: 'To je bilo previše odjednom. Pokušajte ponovno za minutu.',
    tableGone: 'Kod vašeg stola više ne vrijedi. Obratite se osoblju.',
    unreachable:
        'Poslužitelj nije dostupan. Pošaljite ponovno; želju nikad nećemo '
        'dobiti dvaput.',
    failed: 'Nešto je pošlo po zlu. Pokušajte ponovno.',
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
