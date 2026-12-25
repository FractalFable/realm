import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// Asks the venue's assistant, and makes the changes that a person confirmed.
abstract interface class AssistantRepository {
  /// Asks the last question of [request].
  Future<ApiResult<AssistantAnswerDto>> ask(AskAssistantRequest request);

  /// Makes the change that [proposal] describes, with the rights of the person
  /// who is signed in.
  Future<ApiResult<void>> carryOut(AssistantProposalDto proposal);
}

/// Talks to the Tavern server.
final class ApiAssistantRepository implements AssistantRepository {
  /// Creates a repository that calls the server through [_api].
  const ApiAssistantRepository(this._api);

  final ApiClient _api;

  /// The server asks another service, up to 90 seconds and one more call.
  static const _patience = Duration(seconds: 170);

  @override
  Future<ApiResult<AssistantAnswerDto>> ask(AskAssistantRequest request) =>
      _api.call(askAssistant, request, timeout: _patience);

  @override
  Future<ApiResult<void>> carryOut(AssistantProposalDto proposal) =>
      switch (proposal) {
        AvailabilityProposalDto(:final itemId, :final isAvailable) => _api.call(
          setMenuItemAvailability,
          SetAvailabilityRequest(itemId, isAvailable: isAvailable),
        ),
        DeliveryProposalDto(:final stockId, :final count) => _api.call(
          receiveStock,
          ReceiveStockRequest(stockId, count: count),
        ),
      };
}

/// Gives prepared answers. For tests and previews.
final class FakeAssistantRepository implements AssistantRepository {
  /// The next answers, in order. After them it only says "OK.".
  final List<ApiResult<AssistantAnswerDto>> answers = [];

  /// What the next changes run into. After that, they work.
  final List<ApiError> errors = [];

  /// Answers wait for this, if it is set.
  Future<void>? delay;

  /// What was asked.
  final List<AskAssistantRequest> asked = [];

  /// What was carried out, or tried.
  final List<AssistantProposalDto> carriedOut = [];

  @override
  Future<ApiResult<AssistantAnswerDto>> ask(AskAssistantRequest request) async {
    asked.add(request);
    final answer = answers.isEmpty
        ? Ok<AssistantAnswerDto, ApiError>(AssistantAnswerDto('OK.'))
        : answers.removeAt(0);
    await delay;
    return answer;
  }

  @override
  Future<ApiResult<void>> carryOut(AssistantProposalDto proposal) async {
    carriedOut.add(proposal);
    final error = errors.isEmpty ? null : errors.removeAt(0);
    await delay;
    return error == null ? const Ok(null) : Err(error);
  }
}
