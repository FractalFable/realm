import 'package:realm_protocol/realm_protocol.dart';

import 'trivia_questions.dart';

/// `GET /api/v1/trivia/questions`: every question. Everyone who is signed in can call
/// this.
const getTriviaQuestions = Endpoint<EmptyPayload, TriviaQuestionsDto>.get(
  '/api/v1/trivia/questions',
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _encodeEmpty,
  decodeResponse: TriviaQuestionsDto.fromJson,
  encodeResponse: _encodeQuestions,
);

/// `POST /api/v1/trivia/questions/save`: adds or changes a question. This and the
/// one below need an admin. A quiz that is on keeps the question as it was.
const saveTriviaQuestion =
    Endpoint<SaveTriviaQuestionRequest, EmptyPayload>.post(
      '/api/v1/trivia/questions/save',
      decodeRequest: SaveTriviaQuestionRequest.fromJson,
      encodeRequest: _encodeSave,
      decodeResponse: EmptyPayload.fromJson,
      encodeResponse: _encodeEmpty,
    );

/// `POST /api/v1/trivia/questions/delete`: removes a question for good.
const deleteTriviaQuestion =
    Endpoint<TriviaQuestionIdRequest, EmptyPayload>.post(
      '/api/v1/trivia/questions/delete',
      decodeRequest: TriviaQuestionIdRequest.fromJson,
      encodeRequest: _encodeId,
      decodeResponse: EmptyPayload.fromJson,
      encodeResponse: _encodeEmpty,
    );

Map<String, Object?> _encodeEmpty(EmptyPayload value) => value.toJson();

Map<String, Object?> _encodeQuestions(TriviaQuestionsDto value) =>
    value.toJson();

Map<String, Object?> _encodeSave(SaveTriviaQuestionRequest value) =>
    value.toJson();

Map<String, Object?> _encodeId(TriviaQuestionIdRequest value) => value.toJson();
