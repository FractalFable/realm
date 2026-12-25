import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/trivia_game_repository.dart';
import '../repositories/trivia_question_repository.dart';

/// Runs a quiz in which every table is a team.
class TriviaService(
  final TriviaQuestionRepository _questions,
  final TriviaGameRepository _games, {

  /// Called after every change of the quiz is stored, such as to tell the
  /// staff's screens.
  final void Function()? _onChanged,
}) {
  /// Every question that the venue can ask.
  Future<TriviaQuestionsDto> loadQuestions() => _questions.load();

  /// Adds or changes a question.
  Future<ApiResult<void>> saveQuestion(
    SaveTriviaQuestionRequest question,
  ) async {
    final error = _check({
      'text': isTriviaQuestion(question.text),
      'answers': areTriviaAnswers(question.answers, question.text),
    });
    return error == null ? await _questions.save(question) : Err(error);
  }

  /// Removes a question.
  Future<ApiResult<void>> deleteQuestion(String id) => _questions.delete(id);

  /// The quiz with everything that the host needs.
  Future<TriviaStateDto> forStaff() => _games.loadForStaff();

  /// The quiz as a guest may see it.
  Future<TriviaStateDto> forGuests(TriviaStateRequest request) =>
      _games.loadForGuests(request.tableCode);

  /// Opens a quiz.
  Future<ApiResult<TriviaStateDto>> start(StartTriviaRequest request) async {
    final StartTriviaRequest(:count, :seconds) = request;
    final error = _check({
      'count': count >= 1 && count <= maxTriviaRounds,
      'seconds': triviaSeconds.contains(seconds),
    });
    if (error != null) {
      return Err(error);
    }
    final result = await _games.start(count: count, seconds: seconds);
    if (result.errorOrNull case final error?) {
      return Err(error);
    }
    return Ok(await _staffAfter(isChanged: true));
  }

  /// Moves the quiz on, unless somebody else already did.
  Future<TriviaStateDto> advance(AdvanceTriviaRequest request) async =>
      await _staffAfter(
        isChanged: await _games.advance(
          request.gameId,
          phase: request.phase,
          number: request.number,
        ),
      );

  /// Ends the quiz, if it is still on.
  Future<TriviaStateDto> end(EndTriviaRequest request) async =>
      await _staffAfter(isChanged: await _games.end(request.gameId));

  /// Takes a table into the quiz.
  Future<ApiResult<TriviaStateDto>> join(JoinTriviaRequest request) async =>
      await _guestAfter(
        await _games.join(request.tableCode),
        request.tableCode,
      );

  /// Keeps the answer of a table.
  Future<ApiResult<TriviaStateDto>> answer(AnswerTriviaRequest request) async =>
      await _guestAfter(await _games.answer(request), request.tableCode);

  Future<TriviaStateDto> _staffAfter({required bool isChanged}) async {
    if (isChanged) {
      _onChanged?.call();
    }
    return await _games.loadForStaff();
  }

  Future<ApiResult<TriviaStateDto>> _guestAfter(
    ApiResult<bool> change,
    TableCode code,
  ) async {
    switch (change) {
      case Err(:final error):
        return Err(error);
      case Ok(value: final isChanged):
        if (isChanged) {
          _onChanged?.call();
        }
        return Ok(await _games.loadForGuests(code));
    }
  }

  static ApiError? _check(Map<String, bool> fields) {
    final errors = {
      for (final MapEntry(key: name, value: isFine) in fields.entries)
        if (!isFine) name: 'invalid',
    };
    return errors.isEmpty
        ? null
        : ApiError(
            code: .validationFailed,
            message: 'Check ${errors.keys.join(', ')}.',
            fieldErrors: errors,
          );
  }
}
