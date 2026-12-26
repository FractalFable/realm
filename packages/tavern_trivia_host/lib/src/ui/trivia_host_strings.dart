import 'package:material_ui/material_ui.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_texts/tavern_texts.dart';

/// This package's texts. They move to `realm_l10n` once that package exists.
enum TriviaHostStrings {
  en,
  sl;

  /// The texts in the language of the device, or in English.
  static TriviaHostStrings of(BuildContext context) =>
      values.asNameMap()[View.of(context)
          .platformDispatcher
          .locale
          .languageCode] ??
      en;

  String _pick(String english, String slovenian) => switch (this) {
    .en => english,
    .sl => slovenian,
  };

  String get loading => _pick('Loading', 'Nalaganje');
  String get retry => _pick('Try again', 'Poskusi znova');
  String get back => _pick('Back', 'Nazaj');
  String get delete => _pick('Delete', 'Izbriši');
  String get save => _pick('Save', 'Shrani');
  String get cancel => _pick('Cancel', 'Prekliči');

  String get questions => _pick('Questions', 'Vprašanja');
  String get noQuestions => _pick(
    'There are no questions yet. Add as many as you like, and each quiz picks '
        'some of them.',
    'Vprašanj še ni. Dodajte jih, kolikor želite, in vsak kviz jih bo nekaj '
        'izbral.',
  );
  String get search => _pick('Search', 'Iskanje');
  String get nothingFound =>
      _pick('No question has these words.', 'Nobeno vprašanje nima teh besed.');
  String get addQuestion => _pick('Add question', 'Dodaj vprašanje');
  String get editQuestion => _pick('Edit question', 'Uredi vprašanje');
  String get deleteQuestion => _pick(
    'The question is gone for good after this. A quiz that is on keeps it.',
    'Vprašanje bo trajno izbrisano. Kviz, ki že poteka, ga obdrži.',
  );
  String get sameLanguages => _pick(
    'Write in one language or in more. Answers need the same languages as the '
        'question.',
    'Pišite v enem jeziku ali v več. Odgovori potrebujejo iste jezike kot '
        'vprašanje.',
  );
  String get markCorrect =>
      _pick('Mark the right answer.', 'Označite pravilni odgovor.');
  String get oneQuestion => _pick(
    'Enter a question in at least one language.',
    'Vnesite vprašanje v vsaj enem jeziku.',
  );
  String get missingAnswer => _pick('Enter an answer.', 'Vnesite odgovor.');
  String get missingQuestion => _pick(
    'The question is not in this language.',
    'Vprašanje ni v tem jeziku.',
  );
  String get sameAnswer =>
      _pick('This answer is there twice.', 'Ta odgovor se ponovi.');

  String get unusableText => _pick(
    'Type this again. It has characters that nobody can see.',
    'Vnesite znova. Besedilo ima znake, ki jih nihče ne vidi.',
  );

  /// The label for a question in [language].
  String question(GuestLanguage language) =>
      '${_pick('Question', 'Vprašanje')} ${_in(language)}';

  /// The label for the answer at [place], from 1, in [language].
  String answer(int place, GuestLanguage language) =>
      '${_pick('Answer', 'Odgovor')} $place ${_in(language)}';

  String _in(GuestLanguage language) =>
      LanguageStrings.values.byName(name).within(language);

  /// Says that the answer at [place], from 1, is the right one.
  String isCorrect(int place) =>
      _pick('Answer $place is right', 'Odgovor $place je pravilen');

  /// Says that a text has more than [length] characters.
  String tooLong(int length) => _pick(
    'Enter up to $length characters.',
    'Vnesite največ $length znakov.',
  );

  /// What to tell people about [error]. A conflict means something else for
  /// everything they can do, so that is in [conflict].
  String explain(ApiError error, {required String conflict}) =>
      switch (error.code) {
        .networkError || .serviceUnavailable => _pick(
          'We could not reach the server. Try again.',
          'Strežnik ni dosegljiv. Poskusite znova.',
        ),
        .conflict => conflict,
        .notFound => _pick(
          'Someone else has deleted this.',
          'To je nekdo že izbrisal.',
        ),
        _ => _pick(
          'Something went wrong. Try again.',
          'Nekaj je šlo narobe. Poskusite znova.',
        ),
      };

  /// Says that there is no room for another question.
  String get full => _pick(
    'There is no room for more than $maxTriviaQuestions questions. Delete an '
        'old one first.',
    'Prostora je za največ $maxTriviaQuestions vprašanj. Najprej izbrišite '
        'kakšno staro.',
  );

  String get quiz => _pick('Pub quiz', 'Pub kviz');
  String get intro => _pick(
    'Each table is one team. Guests scan the code on their table and answer on '
        'a phone, and the fastest right answers get the most points.',
    'Vsaka miza je ena ekipa. Gostje skenirajo kodo na mizi in odgovarjajo na '
        'telefonu, najhitrejši pravilni odgovori pa prinesejo največ točk.',
  );
  String get tooFewQuestions => _pick(
    'A quiz needs questions first. An admin can write them.',
    'Kviz najprej potrebuje vprašanja. Vnese jih lahko administrator.',
  );
  String get questionCount => _pick('Number of questions', 'Število vprašanj');
  String get timePerQuestion =>
      _pick('Time for each question', 'Čas za vsako vprašanje');
  String get open => _pick('Open the quiz', 'Odpri kviz');
  String get lobby => _pick(
    'The quiz is open, and tables can join. Start when everyone is ready.',
    'Kviz je odprt in mize se lahko pridružijo. Začnite, ko so vse '
        'pripravljene.',
  );
  String get noTeams =>
      _pick('No table has joined yet.', 'Nobena miza se še ni pridružila.');
  String get firstQuestion =>
      _pick('Ask the first question', 'Postavi prvo vprašanje');
  String get showAnswer => _pick('Show the answer', 'Pokaži odgovor');
  String get nextQuestion => _pick('Next question', 'Naslednje vprašanje');
  String get showWinners => _pick('Show who has won', 'Pokaži zmagovalce');
  String get rightAnswer => _pick('Right answer', 'Pravilni odgovor');
  String get onlyYou => _pick(
    'Guests see which answer is right when you show it.',
    'Gostje vidijo pravilni odgovor, ko ga pokažete.',
  );
  String get timeIsUp => _pick('Time is up', 'Čas je potekel');
  String get scores => _pick('Scores', 'Rezultati');
  String get lastScores => _pick('The last quiz', 'Zadnji kviz');
  String get end => _pick('End the quiz', 'Končaj kviz');
  String get endQuestion => _pick(
    'The scores stay as they are, and nobody can answer any more.',
    'Rezultati ostanejo takšni, kot so, in nihče več ne more odgovarjati.',
  );
  String get outOfDate => _pick(
    'We cannot reach the server, so this may be out of date.',
    'Strežnik ni dosegljiv, zato prikaz morda ni svež.',
  );
  String get cannotStart => _pick(
    'There is a quiz already, or there are too few questions.',
    'Kviz že poteka ali pa je vprašanj premalo.',
  );

  /// Says where the big [board] is.
  String onTelevision(Uri board) => _pick(
    'To show it on a television, open $board there.',
    'Za prikaz na televiziji tam odprite $board.',
  );

  /// Writes [seconds].
  String seconds(int seconds) => '$seconds s';

  /// Says which question the quiz is at.
  String progress(int number, int count) =>
      _pick('Question $number of $count', '$number. vprašanje od $count');

  /// Says how many tables have answered.
  String answered(int answered, int teams) => _pick(
    'Answered: $answered of $teams tables',
    'Odgovorilo: $answered od $teams miz',
  );

  /// Says how many tables play.
  String teams(int teams) => _pick('Tables: $teams', 'Mize: $teams');

  /// Writes [points].
  String points(int points) => _pick('$points pts', '$points t');

  /// Names a table, with its zone if it has one.
  String table(GuestTableDto table) =>
      ['${_pick('Table', 'Miza')} ${table.name}', ?table.zone].join(', ');
}
