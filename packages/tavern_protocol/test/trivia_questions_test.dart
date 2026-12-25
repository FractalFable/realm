import 'dart:convert';

import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:test/test.dart';

LocalizedText _text(String en) => LocalizedText({'en': en, 'sl': '$en (sl)'});

TriviaQuestionDto _question({
  String id = 'q1',
  String text = 'Which?',
  List<String> answers = const ['Rome', 'Paris'],
  int correct = 1,
}) => TriviaQuestionDto(
  id: id,
  text: _text(text),
  answers: [for (final answer in answers) _text(answer)],
  correct: correct,
);

Map<String, Object?> _wire(Map<String, Object?> json) =>
    jsonDecode(jsonEncode(json)) as Map<String, Object?>;

/// What the other side gets.
T _send<T>(Endpoint<T, Object?> endpoint, T body) =>
    endpoint.decodeRequest(_wire(endpoint.encodeRequest(body)));

void main() {
  test('questions survive the trip', () {
    final all = TriviaQuestionsDto([_question(), _question(id: 'q2')]);
    final got = getTriviaQuestions.decodeResponse(
      _wire(getTriviaQuestions.encodeResponse(all)),
    );
    expect(got, all);
    expect(got.hashCode, all.hashCode);
    for (final id in [null, 'q1']) {
      final save = _send(
        saveTriviaQuestion,
        SaveTriviaQuestionRequest(
          id: id,
          text: _text('Which?'),
          answers: [_text('Rome'), _text('Paris')],
          correct: 1,
        ),
      );
      expect((save.id, save.text, save.correct), (id, _text('Which?'), 1));
      expect(save.answers, [_text('Rome'), _text('Paris')]);
    }
    expect(
      _send(deleteTriviaQuestion, const TriviaQuestionIdRequest('q1')).id,
      'q1',
    );
  });

  test('questions that differ are not equal', () {
    for (final other in [
      _question(id: 'q2'),
      _question(text: 'Who?'),
      _question(answers: const ['Paris', 'Rome']),
      _question(correct: 0),
    ]) {
      expect(
        TriviaQuestionsDto([other]),
        isNot(TriviaQuestionsDto([_question()])),
      );
    }
  });

  test('a damaged question names the field', () {
    Matcher refuses(String name) =>
        throwsA(isA<ArgumentError>().having((e) => e.name, 'name', name));
    for (final (field, value) in [
      ('text', null),
      ('answers', 'x'),
      ('correct', 2), // There are only two answers.
      ('correct', -1),
      ('correct', null),
    ]) {
      final json = {..._question().toJson(), field: value};
      expect(() => TriviaQuestionDto.fromJson(json), refuses(field));
      expect(() => SaveTriviaQuestionRequest.fromJson(json), refuses(field));
    }
  });

  test('nobody gets them without an account', () {
    for (final endpoint in [
      getTriviaQuestions,
      saveTriviaQuestion,
      deleteTriviaQuestion,
    ]) {
      expect(endpoint.requiresAuth, isTrue);
    }
  });
}
