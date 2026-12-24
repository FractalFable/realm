import 'package:realm_protocol/realm_protocol.dart';

import 'assistant.dart';

/// `POST /api/v1/assistant/ask`: asks the venue's assistant. Everyone who is
/// signed in can call this. The assistant changes nothing. It can take a minute
/// or two, because it asks another service.
const askAssistant = Endpoint<AskAssistantRequest, AssistantAnswerDto>.post(
  '/api/v1/assistant/ask',
  decodeRequest: AskAssistantRequest.fromJson,
  encodeRequest: _encodeRequest,
  decodeResponse: AssistantAnswerDto.fromJson,
  encodeResponse: _encodeAnswer,
);

Map<String, Object?> _encodeRequest(AskAssistantRequest value) =>
    value.toJson();

Map<String, Object?> _encodeAnswer(AssistantAnswerDto value) => value.toJson();
