import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:realm_protocol/realm_protocol.dart';

import 'card_list_repository.dart';

/// Checks and saves the cards that players own, want, and plan to buy.
class CardListService(final CardListRepository _repository) {
  /// The lists of [accountId].
  Future<CardListsDto> load(String accountId) async =>
      CardListsDto(lists: await _repository.load(accountId));

  /// Makes all changes of [request], or none.
  Future<ApiResult<CardListsDto>> change(
    String accountId,
    ChangeCardListsRequest request,
  ) async {
    final changes = request.changes;
    final problem = _problemWith(changes);
    if (problem != null) {
      return Err(ApiError(code: .validationFailed, message: problem));
    }
    final (outcome, lists) = await _repository.change(accountId, changes);
    return switch (outcome) {
      .saved => Ok(CardListsDto(lists: lists)),
      .conflict => Err(
        ApiError(
          code: .conflict,
          message: 'Your lists have changed on another device.',
        ),
      ),
      .tooManyCards => Err(
        ApiError(
          code: .validationFailed,
          message: 'Your lists can hold at most $maxListedCards cards.',
        ),
      ),
    };
  }

  static String? _problemWith(List<CardCountsChange> changes) {
    if (changes.isEmpty || changes.length > maxCardListChanges) {
      return 'Change 1 to $maxCardListChanges cards at a time.';
    }
    if ({for (final c in changes) c.cardId}.length != changes.length) {
      return 'Change each card only once.';
    }
    for (final change in changes) {
      final problem = checkListedCardId(change.cardId);
      if (problem != null) {
        return problem;
      }
      if (!change.after.isValid) {
        return 'A card can have 0 to $maxListedCopies copies.';
      }
    }
    return null;
  }
}
