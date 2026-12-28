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
    phoneHelp: 'You get our answer here and as a text message.',
    email: 'Email address',
    emailHelp: 'We send our answer there too. You can leave it empty.',
    emailOrTextHelp:
        'We send our answer there too. If you leave it empty, you get a '
        'text message.',
    note: 'Anything we should know?',
    noteHelp: 'Such as a high chair. You can leave it empty.',
    privacy:
        'Only our staff see your name and phone number. We delete them soon '
        'after your visit.',
    privacySent:
        'Only our staff see what you enter here. The service that delivers '
        'our answer gets your email address or phone number, the date, the '
        'time and the number of people, but not your name. We delete '
        'everything soon after your visit.',
    choose: 'Please choose.',
    badName: 'Please enter a short name.',
    badPhone: 'Please enter a phone number, such as +1 555 010 0123.',
    badEmail:
        'Please enter an address such as name@example.com, or leave it '
        'empty.',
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
    phoneHelp: 'Odgovor dobite tukaj in s sporočilom SMS.',
    email: 'E-poštni naslov',
    emailHelp: 'Tja vam pošljemo tudi odgovor. Lahko pustite prazno.',
    emailOrTextHelp:
        'Tja vam pošljemo tudi odgovor. Če pustite prazno, dobite '
        'sporočilo SMS.',
    note: 'Naj še kaj vemo?',
    noteHelp: 'Na primer otroški stolček. Lahko pustite prazno.',
    privacy:
        'Vaše ime in telefonsko številko vidi samo naše osebje. Kmalu po '
        'obisku ju izbrišemo.',
    privacySent:
        'Kar vnesete tukaj, vidi samo naše osebje. Storitev, ki dostavi naš '
        'odgovor, dobi vaš e-poštni naslov ali telefonsko številko, datum, '
        'uro in število oseb, imena pa ne. Vse izbrišemo kmalu po obisku.',
    choose: 'Izberite.',
    badName: 'Vnesite kratko ime.',
    badPhone: 'Vnesite telefonsko številko, na primer +1 555 010 0123.',
    badEmail: 'Vnesite naslov, na primer name@example.com, ali pustite prazno.',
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
  ),
  de(
    open: 'Tisch reservieren',
    title: 'Reservierungen',
    back: 'Zurück',
    waitingShort: 'Reservierung gesendet',
    acceptedShort: 'Tisch reserviert',
    yours: 'Ihre Reservierungen',
    requested: 'Wartet auf die Antwort unseres Personals',
    accepted: 'Bestätigt. Bis dann!',
    declined: 'Leider haben wir zu dieser Zeit keinen Tisch frei',
    cancelled: 'Storniert',
    arrived: 'Sie sind da. Willkommen!',
    lost:
        'Ihre Reservierung ist vielleicht nicht angekommen. Bitte senden Sie '
        'sie noch einmal, oder rufen Sie uns an.',
    follow:
        'Die Antwort erscheint hier, in diesem Browser. Wenn etwas unklar '
        'ist, rufen wir Sie an.',
    cancel: 'Stornieren',
    cancelTitle: 'Diese Reservierung stornieren?',
    cancelYes: 'Stornieren',
    cancelNo: 'Behalten',
    another: 'Noch einen Tisch reservieren',
    loading: 'Zeiten werden geladen',
    noDays:
        'Sie können gerade keinen Tisch reservieren. Bitte rufen Sie uns an.',
    day: 'Tag',
    time: 'Uhrzeit',
    guests: 'Anzahl der Personen',
    more: 'Mehr als $maxReservationGuests? Bitte rufen Sie uns an.',
    name: 'Ihr Name',
    phone: 'Telefonnummer',
    phoneHelp: 'Sie bekommen unsere Antwort hier und als SMS.',
    email: 'E-Mail-Adresse',
    emailHelp:
        'Wir senden unsere Antwort auch dorthin. Sie können das Feld leer '
        'lassen.',
    emailOrTextHelp:
        'Wir senden unsere Antwort auch dorthin. Wenn Sie das Feld leer '
        'lassen, bekommen Sie eine SMS.',
    note: 'Sollten wir noch etwas wissen?',
    noteHelp: 'Zum Beispiel ein Hochstuhl. Sie können das Feld leer lassen.',
    privacy:
        'Nur unser Personal sieht Ihren Namen und Ihre Telefonnummer. Wir '
        'löschen beides bald nach Ihrem Besuch.',
    privacySent:
        'Nur unser Personal sieht, was Sie hier eingeben. Der Dienst, der '
        'unsere Antwort zustellt, bekommt Ihre E-Mail-Adresse oder '
        'Telefonnummer, Tag, Uhrzeit und Anzahl der Personen, aber nicht '
        'Ihren Namen. Wir löschen alles bald nach Ihrem Besuch.',
    choose: 'Bitte auswählen.',
    badName: 'Bitte geben Sie einen kurzen Namen ein.',
    badPhone:
        'Bitte geben Sie eine Telefonnummer ein, zum Beispiel '
        '+1 555 010 0123.',
    badEmail:
        'Bitte geben Sie eine Adresse wie name@example.com ein, oder '
        'lassen Sie das Feld leer.',
    badNote: 'Bitte schreiben Sie höchstens $maxOrderNoteLength Zeichen.',
    send: 'Reservierung senden',
    sending: 'Wird gesendet',
    retry: 'Noch einmal versuchen',
    notThen: 'Diese Zeit ist nicht mehr frei. Bitte wählen Sie eine andere.',
    busy:
        'Wir nehmen hier gerade keine weiteren Reservierungen an. Bitte rufen '
        'Sie uns an.',
    tooOften:
        'Das war sehr viel auf einmal. Bitte versuchen Sie es in einer Minute '
        'noch einmal.',
    cannotCancel:
        'Sie können hier nicht mehr stornieren. Bitte rufen Sie uns an.',
    cancelUnreachable:
        'Der Server ist nicht erreichbar. Bitte versuchen Sie es noch einmal.',
    unreachable:
        'Der Server ist nicht erreichbar. Senden Sie die Reservierung noch '
        'einmal; wir bekommen sie nie doppelt.',
    failed: 'Etwas ist schiefgegangen. Bitte versuchen Sie es noch einmal.',
  ),
  it(
    open: 'Prenota un tavolo',
    title: 'Prenotazioni',
    back: 'Indietro',
    waitingShort: 'Prenotazione inviata',
    acceptedShort: 'Tavolo prenotato',
    yours: 'Le tue prenotazioni',
    requested: 'In attesa di risposta dal nostro personale',
    accepted: 'Confermata. A presto!',
    declined: 'Purtroppo per quell’ora non abbiamo un tavolo',
    cancelled: 'Annullata',
    arrived: 'Sei qui. Ti diamo il benvenuto!',
    lost:
        'Forse la tua prenotazione non ci è arrivata. Inviala di nuovo o '
        'chiamaci.',
    follow:
        'La risposta appare qui, in questo browser. Se qualcosa non è chiaro, '
        'ti chiamiamo noi.',
    cancel: 'Annulla',
    cancelTitle: 'Annullare questa prenotazione?',
    cancelYes: 'Annulla la prenotazione',
    cancelNo: 'Mantienila',
    another: 'Prenota un altro tavolo',
    loading: 'Caricamento degli orari',
    noDays: 'Al momento non puoi prenotare un tavolo. Chiamaci.',
    day: 'Giorno',
    time: 'Ora',
    guests: 'Numero di persone',
    more: 'Più di $maxReservationGuests persone? Chiamaci.',
    name: 'Il tuo nome',
    phone: 'Numero di telefono',
    phoneHelp: 'Ricevi la nostra risposta qui e con un SMS.',
    email: 'Indirizzo email',
    emailHelp: 'Inviamo la risposta anche lì. Puoi lasciarlo vuoto.',
    emailOrTextHelp:
        'Inviamo la risposta anche lì. Se lo lasci vuoto, ricevi un SMS.',
    note: 'C’è altro che dobbiamo sapere?',
    noteHelp: 'Per esempio un seggiolone. Puoi lasciarlo vuoto.',
    privacy:
        'Solo il nostro personale vede il tuo nome e il tuo numero di '
        'telefono. Li cancelliamo poco dopo la tua visita.',
    privacySent:
        'Solo il nostro personale vede ciò che inserisci qui. Il servizio '
        'che consegna la nostra risposta riceve il tuo indirizzo email o '
        'numero di telefono, la data, l’ora e il numero di persone, ma non '
        'il tuo nome. Cancelliamo tutto poco dopo la tua visita.',
    choose: 'Scegli un’opzione.',
    badName: 'Inserisci un nome breve.',
    badPhone: 'Inserisci un numero di telefono, per esempio +1 555 010 0123.',
    badEmail: 'Inserisci un indirizzo come name@example.com, o lascialo vuoto.',
    badNote: 'Scrivi al massimo $maxOrderNoteLength caratteri.',
    send: 'Invia la prenotazione',
    sending: 'Invio in corso',
    retry: 'Riprova',
    notThen: 'Questo orario non è più libero. Scegline un altro.',
    busy: 'Al momento non accettiamo altre prenotazioni qui. Chiamaci.',
    tooOften: 'Troppe richieste in poco tempo. Riprova tra un minuto.',
    cannotCancel: 'Qui non puoi più annullare. Chiamaci.',
    cancelUnreachable: 'Il server non è raggiungibile. Riprova.',
    unreachable:
        'Il server non è raggiungibile. Invia di nuovo la prenotazione; non '
        'la riceveremo due volte.',
    failed: 'Qualcosa è andato storto. Riprova.',
  ),
  hr(
    open: 'Rezervirajte stol',
    title: 'Rezervacije',
    back: 'Natrag',
    waitingShort: 'Rezervacija poslana',
    acceptedShort: 'Stol rezerviran',
    yours: 'Vaše rezervacije',
    requested: 'Čeka odgovor našeg osoblja',
    accepted: 'Potvrđeno. Vidimo se!',
    declined: 'Nažalost, tada nemamo stol za vas',
    cancelled: 'Otkazano',
    arrived: 'Tu ste. Dobro došli!',
    lost:
        'Vaša rezervacija možda nije stigla do nas. Pošaljite je ponovno ili '
        'nas nazovite.',
    follow:
        'Odgovor će se pojaviti ovdje, u ovom pregledniku. Ako nešto bude '
        'nejasno, nazvat ćemo vas.',
    cancel: 'Otkaži',
    cancelTitle: 'Želite li otkazati ovu rezervaciju?',
    cancelYes: 'Otkaži',
    cancelNo: 'Zadrži',
    another: 'Rezervirajte još jedan stol',
    loading: 'Učitavanje termina',
    noDays: 'Stol trenutačno nije moguće rezervirati. Nazovite nas.',
    day: 'Dan',
    time: 'Vrijeme',
    guests: 'Broj osoba',
    more: 'Ima vas više od $maxReservationGuests? Nazovite nas.',
    name: 'Vaše ime',
    phone: 'Telefonski broj',
    phoneHelp: 'Naš odgovor dobit ćete ovdje i SMS porukom.',
    email: 'Adresa e-pošte',
    emailHelp: 'Odgovor šaljemo i tamo. Možete ostaviti prazno.',
    emailOrTextHelp:
        'Odgovor šaljemo i tamo. Ako ostavite prazno, dobit ćete SMS '
        'poruku.',
    note: 'Trebamo li znati još nešto?',
    noteHelp: 'Na primjer dječja stolica. Možete ostaviti prazno.',
    privacy:
        'Vaše ime i telefonski broj vidi samo naše osoblje. Brišemo ih ubrzo '
        'nakon vašeg posjeta.',
    privacySent:
        'Ono što ovdje unesete vidi samo naše osoblje. Usluga koja dostavlja '
        'naš odgovor dobiva vašu adresu e-pošte ili telefonski broj, datum, '
        'vrijeme i broj osoba, ali ne i vaše ime. Sve brišemo ubrzo nakon '
        'vašeg posjeta.',
    choose: 'Odaberite.',
    badName: 'Unesite kratko ime.',
    badPhone: 'Unesite telefonski broj, na primjer +1 555 010 0123.',
    badEmail: 'Unesite adresu kao što je name@example.com ili ostavite prazno.',
    badNote: 'Najveći broj znakova je $maxOrderNoteLength.',
    send: 'Pošalji rezervaciju',
    sending: 'Slanje',
    retry: 'Pokušaj ponovno',
    notThen: 'Ovaj termin više nije slobodan. Odaberite drugi.',
    busy: 'Ovdje trenutačno ne primamo nove rezervacije. Nazovite nas.',
    tooOften: 'To je bilo previše odjednom. Pokušajte ponovno za minutu.',
    cannotCancel: 'Ovdje više ne možete otkazati. Nazovite nas.',
    cancelUnreachable: 'Poslužitelj nije dostupan. Pokušajte ponovno.',
    unreachable:
        'Poslužitelj nije dostupan. Pošaljite ponovno; rezervaciju nećemo '
        'dobiti dvaput.',
    failed: 'Nešto je pošlo po zlu. Pokušajte ponovno.',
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
    required this.phoneHelp,
    required this.email,
    required this.emailHelp,
    required this.emailOrTextHelp,
    required this.note,
    required this.noteHelp,
    required this.privacy,
    required this.privacySent,
    required this.choose,
    required this.badName,
    required this.badPhone,
    required this.badEmail,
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
  final String phoneHelp;
  final String email;
  final String emailHelp;
  final String emailOrTextHelp;
  final String note;
  final String noteHelp;
  final String privacy;
  final String privacySent;
  final String choose;
  final String badName;
  final String badPhone;
  final String badEmail;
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

  /// The language of these texts.
  // The field `name` hides the name of the value.
  GuestLanguage get language => .values.byName(EnumName(this).name);

  /// Such as `Fri 19 June`.
  String date(DateTime date) => language.reservationDate(date);

  /// Such as `Fri 19 June, 19:30`.
  String moment(DateTime at) => language.reservationMoment(at);

  /// Such as `4 people`.
  String people(int count) => language.reservationPeople(count);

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
