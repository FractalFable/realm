import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_trivia_host/tavern_trivia_host.dart';

final offline = ApiError(code: .networkError, message: 'Offline.');
final forbidden = ApiError(code: .forbidden, message: 'No.');
final full = ApiError(code: .conflict, message: 'Full.');

final legs = TriviaQuestionDto(
  id: 'legs',
  text: LocalizedText(const {
    'en': 'How many legs does a spider have?',
    'sl': 'Koliko nog ima pajek?',
  }),
  answers: [
    LocalizedText(const {'en': 'Six', 'sl': 'Šest'}),
    LocalizedText(const {'en': 'Eight', 'sl': 'Osem'}),
  ],
  correct: 1,
);

final ocean = TriviaQuestionDto(
  id: 'ocean',
  text: LocalizedText(const {'en': 'Which ocean is the largest?'}),
  answers: [
    for (final name in ['Pacific', 'Atlantic', 'Indian', 'Arctic'])
      LocalizedText({'en': name}),
  ],
  correct: 0,
);

FakeTriviaQuestionRepository sampleRepository() =>
    FakeTriviaQuestionRepository([legs, ocean]);
