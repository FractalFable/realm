import 'package:tavern_core/tavern_core.dart';
import 'package:test/test.dart';

LocalizedText _en(String text) => LocalizedText({'en': text});

LocalizedText _both(String en, String sl) =>
    LocalizedText({'en': en, 'sl': sl});

void main() {
  test('a question is one line, and not too long', () {
    expect(isTriviaQuestion(_en('š' * 300)), isTrue);
    for (final text in ['š' * 301, 'a\nb', '1\u202e2', 'a\u0000', '\ud800']) {
      expect(isTriviaQuestion(_en(text)), isFalse, reason: '${text.runes}');
      expect(isTriviaQuestion(_both('Who?', text)), isFalse);
      expect(areTriviaAnswers([_en('a'), _en(text)], _en('Who?')), isFalse);
    }
    expect(areTriviaAnswers([_en('a'), _en('š' * 100)], _en('Who?')), isTrue);
    expect(areTriviaAnswers([_en('a'), _en('š' * 101)], _en('Who?')), isFalse);
  });

  test('there are two to four different answers', () {
    for (final (answers, isFine) in [
      (['a'], false),
      (['a', 'b'], true),
      (['a', 'b', 'c', 'd'], true),
      (['a', 'b', 'c', 'd', 'e'], false),
      (['Rome', 'rome'], false),
    ]) {
      expect(
        areTriviaAnswers([for (final a in answers) _en(a)], _en('Which?')),
        isFine,
        reason: '$answers',
      );
    }
  });

  test('answers have the languages of the question', () {
    final question = _both('Which?', 'Kateri?');
    final vienna = _both('Vienna', 'Dunaj');
    expect(areTriviaAnswers([vienna, _both('Rome', 'Rim')], question), isTrue);
    expect(areTriviaAnswers([vienna, _en('Rome')], question), isFalse);
    expect(areTriviaAnswers([vienna, _en('Rome')], _en('Which?')), isFalse);
    expect(
      areTriviaAnswers([
        vienna,
        LocalizedText(const {'en': 'Rome', 'de': 'Rom'}),
      ], question),
      isFalse,
    );
    // Different in one language is not enough.
    expect(areTriviaAnswers([vienna, _both('x', 'Dunaj')], question), isFalse);
  });

  test('a fast answer is worth up to twice as much', () {
    const limit = Duration(seconds: 20);
    for (final (milliseconds, points) in [
      (-5, 100), // The clock was set back.
      (0, 100),
      (10000, 75),
      (20000, 50),
      (21500, 50), // Late, on a slow phone.
    ]) {
      expect(
        triviaPoints(Duration(milliseconds: milliseconds), limit: limit),
        points,
      );
    }
  });

  test('phases have names', () {
    for (final phase in TriviaPhase.values) {
      expect(TriviaPhase.fromName(phase.name), phase);
    }
    expect(() => TriviaPhase.fromName('x'), throwsArgumentError);
  });
}
