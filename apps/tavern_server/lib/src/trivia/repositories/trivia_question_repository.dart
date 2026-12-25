import 'package:postgres/postgres.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../../db/uuid.dart';

/// Reads and changes in Postgres what the venue can ask in a quiz.
class TriviaQuestionRepository(final Pool<void> _database) {
  /// Every question, the newest first.
  Future<TriviaQuestionsDto> load() async {
    final rows = await _database.execute('''
SELECT id::text, question::jsonb, answers, correct FROM trivia_questions
ORDER BY position DESC''');
    return TriviaQuestionsDto([
      for (final row in rows)
        TriviaQuestionDto(
          id: row[0]! as String,
          text: readText(row[1]),
          answers: readAnswers(row[2]),
          correct: row[3]! as int,
        ),
    ]);
  }

  /// Adds or changes a question.
  Future<ApiResult<void>> save(SaveTriviaQuestionRequest question) async {
    final id = question.id;
    if (id != null && !isUuid(id)) {
      return Err(_notFound);
    }
    final result = await _database.runTx((tx) async {
      if (id == null) {
        // One at a time, or two could both take the last place.
        await tx.execute(
          'LOCK TABLE trivia_questions IN SHARE ROW EXCLUSIVE MODE',
        );
      }
      return await tx.execute(
        Sql.named(
          id == null
              ? '''
INSERT INTO trivia_questions (question, answers, correct)
SELECT @question:jsonb, @answers:jsonb, @correct:int4
WHERE (SELECT count(*) FROM trivia_questions) < $maxTriviaQuestions'''
              : '''
UPDATE trivia_questions
SET question = @question:jsonb, answers = @answers:jsonb, correct = @correct:int4
WHERE id = @id:uuid''',
        ),
        parameters: {
          'id': ?id,
          'question': question.text.toJson(),
          'answers': [for (final answer in question.answers) answer.toJson()],
          'correct': question.correct,
        },
      );
    });
    return result.affectedRows > 0
        ? const Ok(null)
        : Err(id == null ? _full : _notFound);
  }

  /// Removes a question. A quiz that is on keeps its copy.
  Future<ApiResult<void>> delete(String id) async {
    if (!isUuid(id)) {
      return Err(_notFound);
    }
    final result = await _database.execute(
      Sql.named('DELETE FROM trivia_questions WHERE id = @id:uuid'),
      parameters: {'id': id},
    );
    return result.affectedRows == 0 ? Err(_notFound) : const Ok(null);
  }
}

/// Reads a `localized_text` column.
LocalizedText readText(Object? json) =>
    LocalizedText.fromJson(json! as Map<String, Object?>);

/// Reads the answers of a question.
List<LocalizedText> readAnswers(Object? json) => [
  for (final answer in json! as List) readText(answer),
];

final _notFound = ApiError(code: .notFound, message: 'It is no longer there.');
final _full = ApiError(
  code: .conflict,
  message: 'There is no room for more. Delete something first.',
);
