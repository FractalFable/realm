import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import 'sample_questions.dart';

TriviaScoreDto score(int place, String table, int points, {String? zone}) =>
    TriviaScoreDto(
      place: place,
      table: GuestTableDto(name: table, zone: zone),
      points: points,
    );

final sampleScores = [
  score(1, '4', 180, zone: 'Garden'),
  score(2, '1', 90),
  score(2, '2', 90),
];

/// A quiz with two questions, at the first one.
TriviaGameDto game(
  TriviaPhase phase, {
  String id = 'g1',
  int number = 1,
  int answered = 2,
  Duration left = const Duration(seconds: 15),
}) => TriviaGameDto(
  id: id,
  phase: phase,
  number: phase == .lobby ? 0 : number,
  count: 2,
  question: phase == .question || phase == .reveal
      ? AskedQuestionDto(
          text: legs.text,
          answers: legs.answers,
          limit: const Duration(seconds: 20),
          left: phase == .question ? left : Duration.zero,
          correct: legs.correct,
          picks: const [1, 1],
        )
      : null,
  teams: 3,
  answered: phase == .question || phase == .reveal ? answered : 0,
  scores: sampleScores,
  mine: null,
);
