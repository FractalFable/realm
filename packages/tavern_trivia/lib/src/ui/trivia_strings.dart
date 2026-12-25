import 'package:tavern_protocol/tavern_protocol.dart';

/// This package's texts. They move to `realm_l10n` once that package exists.
enum TriviaStrings {
  en,
  sl,
  de,
  it,
  hr;

  /// The texts in the language [code], or in English.
  static TriviaStrings fromCode(String code) => values.asNameMap()[code] ?? en;

  String _pick(String en, String sl, String de, String it, String hr) =>
      switch (this) {
        .en => en,
        .sl => sl,
        .de => de,
        .it => it,
        .hr => hr,
      };

  String get quiz =>
      _pick('Pub quiz', 'Pub kviz', 'Kneipenquiz', 'Pub quiz', 'Pub kviz');
  String get playNow => _pick(
    'A quiz is on: play along',
    'Kviz poteka: igrajte z nami',
    'Das Quiz läuft: Spielen Sie mit',
    'C’è un quiz in corso: gioca anche tu',
    'Kviz je u tijeku: igrajte s nama',
  );
  String get seeWinners => _pick(
    'Quiz: see who has won',
    'Kviz: poglejte zmagovalce',
    'Quiz: Sehen Sie, wer gewonnen hat',
    'Quiz: guarda chi ha vinto',
    'Kviz: pogledajte tko je pobijedio',
  );
  String get back => _pick('Back', 'Nazaj', 'Zurück', 'Indietro', 'Natrag');
  String get loading => _pick(
    'Loading',
    'Nalaganje',
    'Wird geladen',
    'Caricamento',
    'Učitavanje',
  );
  String get noQuiz => _pick(
    'There is no quiz at the moment. When one starts, you see it here.',
    'Trenutno ni kviza. Ko se začne, ga boste videli tukaj.',
    'Im Moment gibt es kein Quiz. Sobald eines beginnt, sehen Sie es '
        'hier.',
    'Al momento non c’è nessun quiz. Quando ne inizia uno, lo vedi qui.',
    'Trenutačno nema kviza. Kad počne, vidjet ćete ga ovdje.',
  );
  String get offline => _pick(
    'We cannot reach the server. We keep trying.',
    'Strežnik ni dosegljiv. Poskušamo naprej.',
    'Der Server ist nicht erreichbar. Wir versuchen es weiter.',
    'Il server non è raggiungibile. Continuiamo a provare.',
    'Poslužitelj nije dostupan. Pokušavamo i dalje.',
  );
  String get unknownTable => _pick(
    'This table is not known any more. Scan the code on your table again.',
    'Te mize ne poznamo več. Znova skenirajte kodo na mizi.',
    'Dieser Tisch ist nicht mehr bekannt. Scannen Sie den Code auf Ihrem '
        'Tisch noch einmal.',
    'Questo tavolo non è più riconosciuto. Scansiona di nuovo il codice '
        'sul tuo tavolo.',
    'Ovaj stol više nije poznat. Ponovno skenirajte kod na svom stolu.',
  );
  String get notSent => _pick(
    'Your answer did not arrive. Choose again.',
    'Vaš odgovor ni prispel. Izberite znova.',
    'Ihre Antwort ist nicht angekommen. Wählen Sie noch einmal.',
    'La tua risposta non è arrivata. Scegli di nuovo.',
    'Vaš odgovor nije stigao. Odaberite ponovno.',
  );
  String get tooLate => _pick(
    'That was too late for this question.',
    'Za to vprašanje je bilo prepozno.',
    'Das war zu spät für diese Frage.',
    'Troppo tardi per questa domanda.',
    'Za ovo pitanje bilo je prekasno.',
  );
  String get youAreIn => _pick(
    'Your table is in!',
    'Vaša miza je v igri!',
    'Ihr Tisch ist dabei!',
    'Il tuo tavolo è in gioco!',
    'Vaš stol je u igri!',
  );
  String get lobby => _pick(
    'The first question comes soon. Everyone at your table can use their own '
        'phone, but the first answer counts for all of you.',
    'Prvo vprašanje pride kmalu. Vsak za mizo lahko uporablja svoj telefon, '
        'vendar za vse velja prvi odgovor.',
    'Die erste Frage kommt bald. Alle an Ihrem Tisch können ihr eigenes '
        'Handy benutzen, aber die erste Antwort zählt für alle.',
    'La prima domanda arriva presto. Al tuo tavolo ognuno può usare il '
        'proprio telefono, ma la prima risposta vale per tutti.',
    'Prvo pitanje stiže uskoro. Svatko za stolom može koristiti svoj '
        'telefon, ali prvi odgovor vrijedi za sve.',
  );
  String get timeIsUp => _pick(
    'Time is up',
    'Čas je potekel',
    'Die Zeit ist um',
    'Tempo scaduto',
    'Vrijeme je isteklo',
  );
  String get chooseFast => _pick(
    'Choose one. The faster, the more points.',
    'Izberite odgovor. Hitreje ko odgovorite, več točk dobite.',
    'Wählen Sie eine Antwort. Je schneller, desto mehr Punkte.',
    'Scegli una risposta. Più sei veloce, più punti ottieni.',
    'Odaberite odgovor. Što brže, to više bodova.',
  );
  String get answered => _pick(
    'Your table has answered. Wait for the others.',
    'Vaša miza je odgovorila. Počakajte druge.',
    'Ihr Tisch hat geantwortet. Warten Sie auf die anderen.',
    'Il tuo tavolo ha risposto. Aspetta gli altri.',
    'Vaš stol je odgovorio. Pričekajte ostale.',
  );
  String get yourAnswer => _pick(
    'Your answer',
    'Vaš odgovor',
    'Ihre Antwort',
    'La tua risposta',
    'Vaš odgovor',
  );
  String get rightAnswer => _pick(
    'Right answer',
    'Pravilni odgovor',
    'Richtige Antwort',
    'Risposta esatta',
    'Točan odgovor',
  );
  String get noAnswer => _pick(
    'Your table did not answer.',
    'Vaša miza ni odgovorila.',
    'Ihr Tisch hat nicht geantwortet.',
    'Il tuo tavolo non ha risposto.',
    'Vaš stol nije odgovorio.',
  );
  String get wrong => _pick(
    'Not this time.',
    'Tokrat ne.',
    'Diesmal nicht.',
    'Non questa volta.',
    'Ovaj put ne.',
  );
  String get scores =>
      _pick('Scores', 'Rezultati', 'Punktestand', 'Punteggi', 'Rezultati');
  String get finalScores => _pick(
    'Final scores',
    'Končni rezultati',
    'Endstand',
    'Punteggi finali',
    'Konačni rezultati',
  );
  String get winner => _pick(
    'Your table has won!',
    'Vaša miza je zmagala!',
    'Ihr Tisch hat gewonnen!',
    'Il tuo tavolo ha vinto!',
    'Vaš stol je pobijedio!',
  );

  String get soon => _pick(
    'The quiz starts soon.',
    'Kviz se začne kmalu.',
    'Das Quiz beginnt bald.',
    'Il quiz inizia tra poco.',
    'Kviz uskoro počinje.',
  );
  String get scanToPlay => _pick(
    'Scan the code on your table and play along!',
    'Skenirajte kodo na mizi in igrajte z nami!',
    'Scannen Sie den Code auf Ihrem Tisch und spielen Sie mit!',
    'Scansiona il codice sul tuo tavolo e gioca anche tu!',
    'Skenirajte kod na svom stolu i igrajte s nama!',
  );

  /// Says how many tables have answered.
  String answeredBy(int answered, int teams) => _pick(
    'Answered: $answered of $teams tables',
    'Odgovorilo: $answered od $teams miz',
    'Antworten: $answered von $teams',
    'Risposte: $answered su $teams',
    'Odgovori: $answered od $teams',
  );

  /// Says how many tables chose an answer.
  String chosenBy(int picks) => _pick(
    'Tables: $picks',
    'Mize: $picks',
    'Tische: $picks',
    'Tavoli: $picks',
    'Stolovi: $picks',
  );

  /// Writes [seconds].
  String seconds(int seconds) => '$seconds s';

  /// Says which question the quiz is at.
  String progress(int number, int count) => _pick(
    'Question $number of $count',
    '$number. vprašanje od $count',
    'Frage $number von $count',
    'Domanda $number di $count',
    '$number. pitanje od $count',
  );

  /// Says how many tables play.
  String teams(int teams) => _pick(
    'Tables playing: $teams',
    'Mize v igri: $teams',
    'Tische im Spiel: $teams',
    'Tavoli in gioco: $teams',
    'Stolovi u igri: $teams',
  );

  /// Says what a right answer was worth.
  String right(int points) => _pick(
    'Right! +$points points',
    'Pravilno! +$points ${_points(points)}',
    'Richtig! +$points ${_points(points)}',
    'Esatto! +$points ${_points(points)}',
    'Točno! +$points ${_points(points)}',
  );

  /// Says how the guest's own table is doing.
  String place(TriviaScoreDto score) => _pick(
    'Your table: place ${score.place}, ${score.points} points',
    'Vaša miza: ${score.place}. mesto, '
        '${score.points} ${_points(score.points)}',
    'Ihr Tisch: Platz ${score.place}, ${score.points} '
        '${_points(score.points)}',
    'Il tuo tavolo: ${score.place}º posto, ${score.points} '
        '${_points(score.points)}',
    'Vaš stol: ${score.place}. mjesto, ${score.points} '
        '${_points(score.points)}',
  );

  /// The word for [points] in a sentence. Its ending depends in Slovenian on the
  /// last two digits, and in Croatian on the last one, except after 11 to 14.
  String _points(int points) => switch (this) {
    .en => 'points',
    .sl => switch (points % 100) {
      1 => 'točka',
      2 => 'točki',
      3 || 4 => 'točke',
      _ => 'točk',
    },
    .de => points == 1 ? 'Punkt' : 'Punkte',
    .it => points == 1 ? 'punto' : 'punti',
    .hr => switch ((points % 100, points % 10)) {
      (>= 11 && <= 14, _) => 'bodova',
      (_, 1) => 'bod',
      (_, >= 2 && <= 4) => 'boda',
      _ => 'bodova',
    },
  };

  /// Writes [points].
  String points(int points) => _pick(
    '$points pts',
    '$points t',
    '$points Pkt.',
    '$points pt.',
    '$points b.',
  );

  /// Names a table, with its zone if it has one.
  String table(GuestTableDto table) => [
    '${_pick('Table', 'Miza', 'Tisch', 'Tavolo', 'Stol')} ${table.name}',
    ?table.zone,
  ].join(', ');
}
