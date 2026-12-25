import 'dart:convert';

import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:test/test.dart';

LocalizedText _text(String en) => LocalizedText({'en': en, 'sl': '$en (sl)'});

final _code = TableCode(value: 'table-code-1234');
const _table = GuestTableDto(name: '4', zone: 'Terrace');
const _score = TriviaScoreDto(place: 1, table: _table, points: 175);

AskedQuestionDto _asked({
  String text = 'Which?',
  List<String> answers = const ['Rome', 'Paris'],
  int left = 1500,
  int? correct = 1,
  List<int> picks = const [2, 3],
}) => AskedQuestionDto(
  text: _text(text),
  answers: [for (final answer in answers) _text(answer)],
  limit: const Duration(seconds: 20),
  left: Duration(milliseconds: left),
  correct: correct,
  picks: picks,
);

TriviaGameDto _game({
  TriviaPhase phase = .reveal,
  int number = 2,
  AskedQuestionDto? question,
  int answered = 5,
  List<TriviaScoreDto> scores = const [_score],
  MyTriviaDto? mine = const MyTriviaDto(answer: 1, points: 80, score: _score),
}) => TriviaGameDto(
  id: 'g1',
  phase: phase,
  number: number,
  count: 10,
  question: question ?? _asked(),
  teams: 6,
  answered: answered,
  scores: scores,
  mine: mine,
);

final _lobby = TriviaGameDto(
  id: 'g1',
  phase: .lobby,
  number: 0,
  count: 10,
  question: null,
  teams: 0,
  answered: 0,
  scores: const [],
  mine: null,
);

Map<String, Object?> _wire(Map<String, Object?> json) =>
    jsonDecode(jsonEncode(json)) as Map<String, Object?>;

/// What the other side gets.
T _send<T>(Endpoint<T, Object?> endpoint, T body) =>
    endpoint.decodeRequest(_wire(endpoint.encodeRequest(body)));

void main() {
  test('a quiz survives the trip', () {
    for (final game in [
      null,
      _lobby,
      _game(),
      _game(
        phase: .question,
        question: _asked(correct: null, picks: const []),
        mine: const MyTriviaDto(answer: null, points: null, score: null),
      ),
    ]) {
      final sent = TriviaStateDto(game);
      for (final endpoint in [getTriviaState, getTriviaGame]) {
        final got = endpoint.decodeResponse(
          _wire(endpoint.encodeResponse(sent)),
        );
        expect(got, sent);
        expect(got.hashCode, sent.hashCode);
      }
    }
  });

  test('what differs is not equal', () {
    for (final other in [
      _lobby,
      _game(phase: .question),
      _game(number: 3),
      _game(answered: 4),
      _game(scores: const []),
      _game(mine: null),
      _game(mine: const MyTriviaDto(answer: 0, points: 80, score: _score)),
      _game(question: _asked(text: 'Who?')),
      _game(question: _asked(answers: const ['Paris', 'Rome'])),
      _game(question: _asked(left: 1)),
      _game(question: _asked(correct: 0)),
      _game(question: _asked(picks: const [3, 2])),
    ]) {
      expect(TriviaStateDto(other), isNot(TriviaStateDto(_game())));
    }
  });

  test('requests survive the trip', () {
    for (final code in [null, _code]) {
      expect(_send(getTriviaState, TriviaStateRequest(code)).tableCode, code);
    }
    expect(_send(joinTrivia, JoinTriviaRequest(_code)).tableCode, _code);
    final answer = _send(
      answerTrivia,
      AnswerTriviaRequest(tableCode: _code, gameId: 'g1', number: 2, answer: 3),
    );
    expect(
      (answer.tableCode, answer.gameId, answer.number, answer.answer),
      (_code, 'g1', 2, 3),
    );
    final start = _send(
      startTrivia,
      const StartTriviaRequest(count: 10, seconds: 20),
    );
    expect((start.count, start.seconds), (10, 20));
    final advance = _send(
      advanceTrivia,
      const AdvanceTriviaRequest(gameId: 'g1', phase: .reveal, number: 2),
    );
    expect(
      (advance.gameId, advance.phase, advance.number),
      ('g1', TriviaPhase.reveal, 2),
    );
    expect(_send(endTrivia, const EndTriviaRequest('g1')).gameId, 'g1');
  });

  test('only guests need no account', () {
    for (final endpoint in [getTriviaState, joinTrivia, answerTrivia]) {
      expect(endpoint.requiresAuth, isFalse);
    }
    for (final endpoint in [
      getTriviaGame,
      startTrivia,
      advanceTrivia,
      endTrivia,
    ]) {
      expect(endpoint.requiresAuth, isTrue);
    }
  });

  test('damaged data names the field', () {
    Matcher refuses(String name) =>
        throwsA(isA<ArgumentError>().having((e) => e.name, 'name', name));
    for (final (field, value) in [
      ('phase', 'x'),
      ('number', '1'),
      ('question', 'x'),
      ('scores', null),
      ('mine', 1),
    ]) {
      final json = {..._game().toJson(), field: value};
      expect(() => TriviaGameDto.fromJson(json), refuses(field));
    }
    expect(
      () => TriviaStateRequest.fromJson(const {'tableCode': 'short'}),
      throwsArgumentError,
    );
  });
}
