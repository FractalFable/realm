import 'localized_text.dart';
import 'menu_rules.dart';
import 'one_line.dart';

/// The most questions that a venue can keep.
const maxTriviaQuestions = 1000;

/// The most characters that a question can have, in each language.
const maxTriviaQuestionLength = 300;

/// The fewest answers that a question has to choose from.
const minTriviaAnswers = 2;

/// The most answers that a question has to choose from.
const maxTriviaAnswers = 4;

/// The most characters that an answer can have, in each language.
const maxTriviaAnswerLength = 100;

/// The most questions in one quiz.
const maxTriviaRounds = 50;

/// How long tables can have for a question.
const triviaSeconds = [10, 15, 20, 30, 45, 60, 90, 120];

/// What the fastest right answer is worth.
const maxTriviaPoints = 100;

/// Where a quiz is.
enum TriviaPhase {
  /// Tables can join, and wait for the first question.
  lobby,

  /// Tables can answer the question.
  question,

  /// Everyone sees which answer is right.
  reveal,

  /// It is over, and everyone sees who has won.
  finished;

  /// Parses a [TriviaPhase] from its [name].
  static TriviaPhase fromName(String name) =>
      values.asNameMap()[name] ??
      (throw ArgumentError.value(name, 'phase', 'Unknown TriviaPhase.'));
}

/// Whether [text] can be a question: one line, not too long.
bool isTriviaQuestion(LocalizedText text) =>
    _isLine(text, maxTriviaQuestionLength);

/// Whether tables can choose from [answers] to [question]: not too few or too
/// many, all different, and each in the same languages as the question, so that
/// nobody sees two languages at once.
bool areTriviaAnswers(List<LocalizedText> answers, LocalizedText question) =>
    answers.length >= minTriviaAnswers &&
    answers.length <= maxTriviaAnswers &&
    answers.every(
      (answer) =>
          _isLine(answer, maxTriviaAnswerLength) &&
          answer.translations.length == question.translations.length,
    ) &&
    question.translations.keys.every(
      (language) =>
          {
            for (final answer in answers)
              ?answer.translations[language]?.toLowerCase(),
          }.length ==
          answers.length,
    );

/// What a right answer is worth that took [elapsed] of the time [limit]: half
/// of [maxTriviaPoints], and up to as much again for being fast.
int triviaPoints(Duration elapsed, {required Duration limit}) {
  final left = (limit - elapsed).inMilliseconds.clamp(0, limit.inMilliseconds);
  return (maxTriviaPoints * (1 + left / limit.inMilliseconds) / 2).round();
}

/// The second rule also keeps out what the database refuses.
bool _isLine(LocalizedText text, int maxLength) =>
    text.translations.values.every(
      (value) => normalizeLine(value, maxLength: maxLength) != null,
    ) &&
    isMenuDescription(text);
