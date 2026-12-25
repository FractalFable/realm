import 'package:material_ui/material_ui.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';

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
  String get twoLanguages => _pick(
    'Write in one language or in both. Answers need the same languages as the '
        'question.',
    'Pišite v enem jeziku ali v obeh. Odgovori potrebujejo iste jezike kot '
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
  String question(String language) =>
      '${_pick('Question', 'Vprašanje')} ${_in(language)}';

  /// The label for the answer at [place], from 1, in [language].
  String answer(int place, String language) =>
      '${_pick('Answer', 'Odgovor')} $place ${_in(language)}';

  String _in(String language) => switch (language) {
    'en' => _pick('in English', 'v angleščini'),
    _ => _pick('in Slovenian', 'v slovenščini'),
  };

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
}
