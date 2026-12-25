import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

const sampleCode = 'abcdefghijklmnopqrstuv';

final offline = ApiError(code: .networkError, message: 'Offline.');
final unknown = ApiError(code: .notFound, message: 'No table.');
final late = ApiError(code: .conflict, message: 'Too late.');

TriviaScoreDto score(int place, String table, int points, {String? zone}) =>
    TriviaScoreDto(
      place: place,
      table: GuestTableDto(name: table, zone: zone),
      points: points,
    );

final sampleScores = [
  score(1, '4', 180, zone: 'Garden'),
  score(2, '7', 95),
  score(3, '2', 60),
];

/// What table 7 knows about itself.
MyTriviaDto mine({int? answer, int? points, TriviaScoreDto? score}) =>
    MyTriviaDto(answer: answer, points: points, score: score);

/// A quiz with two questions, at the first one. Its second answer is right.
TriviaGameDto game(
  TriviaPhase phase, {
  String id = 'g1',
  int number = 1,
  Duration left = const Duration(seconds: 15),
  MyTriviaDto? mine,
}) => TriviaGameDto(
  id: id,
  phase: phase,
  number: phase == .lobby ? 0 : number,
  count: 2,
  question: phase == .question || phase == .reveal
      ? AskedQuestionDto(
          text: LocalizedText(const {
            'en': 'How many legs does a spider have?',
            'sl': 'Koliko nog ima pajek?',
          }),
          answers: [
            LocalizedText(const {'en': 'Six', 'sl': 'Šest'}),
            LocalizedText(const {'en': 'Eight', 'sl': 'Osem'}),
          ],
          limit: const Duration(seconds: 20),
          left: phase == .question ? left : Duration.zero,
          correct: phase == .reveal ? 1 : null,
          picks: phase == .reveal ? const [2, 1] : const [],
        )
      : null,
  teams: 3,
  answered: phase == .question || phase == .reveal ? 1 : 0,
  scores: phase == .reveal || phase == .finished ? sampleScores : const [],
  mine: mine,
);
