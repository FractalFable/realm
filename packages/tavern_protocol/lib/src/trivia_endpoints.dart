import 'package:realm_protocol/realm_protocol.dart';

import 'trivia.dart';

/// `POST /api/v1/trivia/state`: the quiz that is on, for guests. The code of
/// their table is in the body to keep it out of access logs.
const getTriviaState = Endpoint<TriviaStateRequest, TriviaStateDto>.post(
  '/api/v1/trivia/state',
  decodeRequest: TriviaStateRequest.fromJson,
  encodeRequest: _encodeAsk,
  decodeResponse: TriviaStateDto.fromJson,
  encodeResponse: _encodeState,
  requiresAuth: false,
);

/// `POST /api/v1/trivia/join`: a table plays along, also in the middle of a
/// quiz. Doing it twice is fine.
const joinTrivia = Endpoint<JoinTriviaRequest, TriviaStateDto>.post(
  '/api/v1/trivia/join',
  decodeRequest: JoinTriviaRequest.fromJson,
  encodeRequest: _encodeJoin,
  decodeResponse: TriviaStateDto.fromJson,
  encodeResponse: _encodeState,
  requiresAuth: false,
);

/// `POST /api/v1/trivia/answer`: a table answers. Its first answer counts, and
/// sending another one is fine. A `conflict` means that time is up.
const answerTrivia = Endpoint<AnswerTriviaRequest, TriviaStateDto>.post(
  '/api/v1/trivia/answer',
  decodeRequest: AnswerTriviaRequest.fromJson,
  encodeRequest: _encodeAnswer,
  decodeResponse: TriviaStateDto.fromJson,
  encodeResponse: _encodeState,
  requiresAuth: false,
);

/// `GET /api/v1/trivia/game`: the quiz with the right answer and all scores.
/// This and all below are for everyone who is signed in.
const getTriviaGame = Endpoint<EmptyPayload, TriviaStateDto>.get(
  '/api/v1/trivia/game',
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _encodeEmpty,
  decodeResponse: TriviaStateDto.fromJson,
  encodeResponse: _encodeState,
);

/// `POST /api/v1/trivia/start`: opens a quiz for tables to join. A `conflict` means
/// that one is on already, or that there are too few questions.
const startTrivia = Endpoint<StartTriviaRequest, TriviaStateDto>.post(
  '/api/v1/trivia/start',
  decodeRequest: StartTriviaRequest.fromJson,
  encodeRequest: _encodeStart,
  decodeResponse: TriviaStateDto.fromJson,
  encodeResponse: _encodeState,
);

/// `POST /api/v1/trivia/advance`: shows the first question, the right answer, the
/// next question, or in the end who has won. Changes nothing if the quiz has
/// moved on already.
const advanceTrivia = Endpoint<AdvanceTriviaRequest, TriviaStateDto>.post(
  '/api/v1/trivia/advance',
  decodeRequest: AdvanceTriviaRequest.fromJson,
  encodeRequest: _encodeAdvance,
  decodeResponse: TriviaStateDto.fromJson,
  encodeResponse: _encodeState,
);

/// `POST /api/v1/trivia/end`: ends the quiz now, with the scores as they are.
const endTrivia = Endpoint<EndTriviaRequest, TriviaStateDto>.post(
  '/api/v1/trivia/end',
  decodeRequest: EndTriviaRequest.fromJson,
  encodeRequest: _encodeEnd,
  decodeResponse: TriviaStateDto.fromJson,
  encodeResponse: _encodeState,
);

Map<String, Object?> _encodeAsk(TriviaStateRequest value) => value.toJson();

Map<String, Object?> _encodeState(TriviaStateDto value) => value.toJson();

Map<String, Object?> _encodeJoin(JoinTriviaRequest value) => value.toJson();

Map<String, Object?> _encodeAnswer(AnswerTriviaRequest value) => value.toJson();

Map<String, Object?> _encodeEmpty(EmptyPayload value) => value.toJson();

Map<String, Object?> _encodeStart(StartTriviaRequest value) => value.toJson();

Map<String, Object?> _encodeAdvance(AdvanceTriviaRequest value) =>
    value.toJson();

Map<String, Object?> _encodeEnd(EndTriviaRequest value) => value.toJson();
