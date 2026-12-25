import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// Reads and changes the questions of a quiz. The server lets only admins
/// change them.
abstract interface class TriviaQuestionRepository {
  /// Fetches every question, the newest first.
  Future<ApiResult<TriviaQuestionsDto>> fetch();

  /// Adds or changes a question.
  Future<ApiResult<void>> save(SaveTriviaQuestionRequest request);

  /// Removes a question.
  Future<ApiResult<void>> delete(String id);
}

/// Talks to the Tavern server.
final class ApiTriviaQuestionRepository implements TriviaQuestionRepository {
  /// Creates a repository that calls the server through [_api].
  const ApiTriviaQuestionRepository(this._api);

  final ApiClient _api;

  @override
  Future<ApiResult<TriviaQuestionsDto>> fetch() =>
      _api.call(getTriviaQuestions, const EmptyPayload());

  @override
  Future<ApiResult<void>> save(SaveTriviaQuestionRequest request) =>
      _api.call(saveTriviaQuestion, request);

  @override
  Future<ApiResult<void>> delete(String id) =>
      _api.call(deleteTriviaQuestion, TriviaQuestionIdRequest(id));
}

/// Keeps questions in memory. For tests and previews.
///
/// It does not check them as the server does: put errors in [errors].
final class FakeTriviaQuestionRepository implements TriviaQuestionRepository {
  /// Creates a fake with [questions].
  FakeTriviaQuestionRepository([this.questions = const []]);

  /// The questions as they are now.
  List<TriviaQuestionDto> questions;

  /// The answers to the next calls, whatever they are: an error, or `null` if
  /// the call works.
  final List<ApiError?> errors = [];

  /// Answers wait for this, if it is set.
  Future<void>? delay;

  int _added = 0;

  Future<ApiResult<T>> _answer<T>(T Function() run) async {
    final error = errors.isEmpty ? null : errors.removeAt(0);
    await delay;
    return error == null ? Ok(run()) : Err(error);
  }

  @override
  Future<ApiResult<TriviaQuestionsDto>> fetch() =>
      _answer(() => TriviaQuestionsDto(questions));

  @override
  Future<ApiResult<void>> save(SaveTriviaQuestionRequest request) =>
      _answer(() {
        final saved = TriviaQuestionDto(
          id: request.id ?? 'new-${++_added}',
          text: request.text,
          answers: request.answers,
          correct: request.correct,
        );
        questions = [
          if (request.id == null) saved,
          for (final question in questions)
            if (question.id == request.id) saved else question,
        ];
      });

  @override
  Future<ApiResult<void>> delete(String id) => _answer(() {
    questions = [
      for (final question in questions)
        if (question.id != id) question,
    ];
  });
}
