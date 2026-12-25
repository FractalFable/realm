import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// The quiz as guests know it.
abstract interface class TriviaRepository {
  /// Fetches the quiz as the table with this [code] sees it, or as everyone
  /// does.
  Future<ApiResult<TriviaStateDto>> fetch(TableCode? code);

  /// Takes a table into the quiz.
  Future<ApiResult<TriviaStateDto>> join(TableCode code);

  /// Answers a question for a table.
  Future<ApiResult<TriviaStateDto>> answer(AnswerTriviaRequest request);
}

/// Talks to the Tavern server.
final class ApiTriviaRepository implements TriviaRepository {
  /// Creates a repository that calls the server through [_api].
  const ApiTriviaRepository(this._api);

  final ApiClient _api;

  /// The app asks again anyway, and one lost request must not hold up a
  /// question.
  static const _fetchTimeout = Duration(seconds: 3);
  static const _sendTimeout = Duration(seconds: 5);

  @override
  Future<ApiResult<TriviaStateDto>> fetch(TableCode? code) => _api.call(
    getTriviaState,
    TriviaStateRequest(code),
    timeout: _fetchTimeout,
  );

  @override
  Future<ApiResult<TriviaStateDto>> join(TableCode code) =>
      _api.call(joinTrivia, JoinTriviaRequest(code), timeout: _sendTimeout);

  @override
  Future<ApiResult<TriviaStateDto>> answer(AnswerTriviaRequest request) =>
      _api.call(answerTrivia, request, timeout: _sendTimeout);
}

/// Shows what a test puts into it. For tests and previews.
final class FakeTriviaRepository implements TriviaRepository {
  /// Creates a fake that shows [game].
  FakeTriviaRepository([this.game]);

  /// The quiz as it is now.
  TriviaGameDto? game;

  /// What joining makes of the quiz, or `null` to leave it.
  TriviaGameDto? joined;

  /// What an answer makes of the quiz, or `null` to leave it.
  TriviaGameDto? answered;

  /// The errors for the next calls, whatever they are. A `null` lets one work.
  final List<ApiError?> errors = [];

  /// Answers wait for this, if it is set.
  Future<void>? delay;

  /// How often the quiz was fetched.
  int fetches = 0;

  /// The tables that joined.
  final List<TableCode> joins = [];

  /// What was answered.
  final List<AnswerTriviaRequest> answers = [];

  Future<ApiResult<TriviaStateDto>> _reply(TriviaGameDto? next) async {
    final error = errors.isEmpty ? null : errors.removeAt(0);
    if (error == null) {
      game = next;
    }
    final shown = TriviaStateDto(game);
    await delay;
    return error == null ? Ok(shown) : Err(error);
  }

  @override
  Future<ApiResult<TriviaStateDto>> fetch(TableCode? code) {
    fetches++;
    return _reply(game);
  }

  @override
  Future<ApiResult<TriviaStateDto>> join(TableCode code) {
    joins.add(code);
    return _reply(joined ?? game);
  }

  @override
  Future<ApiResult<TriviaStateDto>> answer(AnswerTriviaRequest request) {
    answers.add(request);
    return _reply(answered ?? game);
  }
}
