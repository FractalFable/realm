import 'package:tavern_protocol/tavern_protocol.dart';

/// This package's texts. They move to `realm_l10n` once that package exists.
enum TriviaStrings {
  en,
  sl;

  /// The texts in the language [code], or in English.
  static TriviaStrings fromCode(String code) => values.asNameMap()[code] ?? en;

  String _pick(String english, String slovenian) => switch (this) {
    .en => english,
    .sl => slovenian,
  };

  String get quiz => _pick('Pub quiz', 'Pub kviz');
  String get playNow =>
      _pick('A quiz is on: play along', 'Kviz poteka: igrajte z nami');
  String get seeWinners =>
      _pick('Quiz: see who has won', 'Kviz: poglejte zmagovalce');
  String get back => _pick('Back', 'Nazaj');
  String get loading => _pick('Loading', 'Nalaganje');
  String get noQuiz => _pick(
    'There is no quiz at the moment. When one starts, you see it here.',
    'Trenutno ni kviza. Ko se začne, ga boste videli tukaj.',
  );
  String get offline => _pick(
    'We cannot reach the server. We keep trying.',
    'Strežnik ni dosegljiv. Poskušamo naprej.',
  );
  String get unknownTable => _pick(
    'This table is not known any more. Scan the code on your table again.',
    'Te mize ne poznamo več. Znova skenirajte kodo na mizi.',
  );
  String get notSent => _pick(
    'Your answer did not arrive. Choose again.',
    'Vaš odgovor ni prispel. Izberite znova.',
  );
  String get tooLate => _pick(
    'That was too late for this question.',
    'Za to vprašanje je bilo prepozno.',
  );
  String get youAreIn => _pick('Your table is in!', 'Vaša miza je v igri!');
  String get lobby => _pick(
    'The first question comes soon. Everyone at your table can use their own '
        'phone, but the first answer counts for all of you.',
    'Prvo vprašanje pride kmalu. Vsak za mizo lahko uporablja svoj telefon, '
        'vendar za vse velja prvi odgovor.',
  );
  String get timeIsUp => _pick('Time is up', 'Čas je potekel');
  String get chooseFast => _pick(
    'Choose one. The faster, the more points.',
    'Izberite odgovor. Hitreje ko odgovorite, več točk dobite.',
  );
  String get answered => _pick(
    'Your table has answered. Wait for the others.',
    'Vaša miza je odgovorila. Počakajte druge.',
  );
  String get yourAnswer => _pick('Your answer', 'Vaš odgovor');
  String get rightAnswer => _pick('Right answer', 'Pravilni odgovor');
  String get noAnswer =>
      _pick('Your table did not answer.', 'Vaša miza ni odgovorila.');
  String get wrong => _pick('Not this time.', 'Tokrat ne.');
  String get scores => _pick('Scores', 'Rezultati');
  String get finalScores => _pick('Final scores', 'Končni rezultati');
  String get winner => _pick('Your table has won!', 'Vaša miza je zmagala!');

  String get soon => _pick('The quiz starts soon.', 'Kviz se začne kmalu.');
  String get scanToPlay => _pick(
    'Scan the code on your table and play along!',
    'Skenirajte kodo na mizi in igrajte z nami!',
  );

  /// Says how many tables have answered.
  String answeredBy(int answered, int teams) => _pick(
    'Answered: $answered of $teams tables',
    'Odgovorilo: $answered od $teams miz',
  );

  /// Says how many tables chose an answer.
  String chosenBy(int picks) => _pick('Tables: $picks', 'Mize: $picks');

  /// Writes [seconds].
  String seconds(int seconds) => '$seconds s';

  /// Says which question the quiz is at.
  String progress(int number, int count) =>
      _pick('Question $number of $count', '$number. vprašanje od $count');

  /// Says how many tables play.
  String teams(int teams) =>
      _pick('Tables playing: $teams', 'Mize v igri: $teams');

  /// Says what a right answer was worth.
  String right(int points) =>
      _pick('Right! +$points points', 'Pravilno! +$points ${_points(points)}');

  /// Says how the guest's own table is doing.
  String place(TriviaScoreDto score) => _pick(
    'Your table: place ${score.place}, ${score.points} points',
    'Vaša miza: ${score.place}. mesto, '
        '${score.points} ${_points(score.points)}',
  );

  /// The Slovenian word for [points], whose ending depends on the last two
  /// digits.
  static String _points(int points) => switch (points % 100) {
    1 => 'točka',
    2 => 'točki',
    3 || 4 => 'točke',
    _ => 'točk',
  };

  /// Writes [points].
  String points(int points) => _pick('$points pts', '$points t');

  /// Names a table, with its zone if it has one.
  String table(GuestTableDto table) =>
      ['${_pick('Table', 'Miza')} ${table.name}', ?table.zone].join(', ');
}
