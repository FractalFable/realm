import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:realm_protocol/realm_protocol.dart';

import 'card_list_repository.dart';

/// Checks and saves the cards that players own, want, and plan to buy.
class CardListService(final CardListRepository _repository) {
  /// The lists of [accountId].
  Future<CardListsDto> load(String accountId) async =>
      CardListsDto(lists: await _repository.load(accountId));

  /// Makes all steps of [request] once, or none.
  Future<ApiResult<CardListsDto>> change(
    String accountId,
    ChangeCardListsRequest request,
  ) async {
    final lists = switch (_problemWith(request)) {
      final problem? => Err<CardLists, ApiError>(
        ApiError(code: .validationFailed, message: problem),
      ),
      null => switch (await _repository.change(accountId, request)) {
        final lists? => Ok<CardLists, ApiError>(lists),
        null => Err<CardLists, ApiError>(
          ApiError(
            code: .validationFailed,
            message: 'Your lists can hold at most $maxListedCards cards.',
          ),
        ),
      },
    };
    return lists.map((lists) => CardListsDto(lists: lists));
  }

  static String? _problemWith(ChangeCardListsRequest request) {
    final ChangeCardListsRequest(:id, :steps) = request;
    if (!ChangeCardListsRequest.idPattern.hasMatch(id)) {
      return 'The request has no valid id.';
    }
    if (steps.isEmpty || steps.length > maxCardListChanges) {
      return 'Change 1 to $maxCardListChanges cards at a time.';
    }
    if ({for (final step in steps) step.cardId}.length != steps.length) {
      return 'Change each card only once.';
    }
    for (final step in steps) {
      final problem = checkListedCardId(step.cardId);
      if (problem != null) {
        return problem;
      }
      if (!step.isValid) {
        return 'A card can have 0 to $maxListedCopies copies.';
      }
    }
    return null;
  }
}
