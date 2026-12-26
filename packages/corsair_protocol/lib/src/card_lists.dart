import 'package:corsair_core/corsair_core.dart';
import 'package:meta/meta.dart';
import 'package:realm_protocol/realm_protocol.dart';

/// Most cards that one [ChangeCardListsRequest] can change.
const int maxCardListChanges = 200;

/// The cards that the signed-in player owns, wants, and plans to buy.
@immutable
class const CardListsDto({required final CardLists lists}) {
  /// Decodes a [CardListsDto] from JSON.
  factory CardListsDto.fromJson(Map<String, Object?> json) => CardListsDto(
    lists: CardLists({
      for (final raw in json['cards']! as List<Object?>)
        if (raw! as Map<String, Object?> case final card)
          card['cardId']! as String: CardCounts.fromJson(card),
    }),
  );

  /// Encodes this DTO to JSON.
  Map<String, Object?> toJson() => {
    'cards': [
      for (final MapEntry(:key, :value) in lists.counts.entries)
        {'cardId': key, ...value.toJson()},
    ],
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) || (other is CardListsDto && other.lists == lists);

  @override
  int get hashCode => lists.hashCode;
}

/// New counts for one card, with those that the player saw [before].
@immutable
class const CardCountsChange({
  required final String cardId,
  required final CardCounts before,
  required final CardCounts after,
}) {
  /// Decodes a [CardCountsChange] from JSON.
  factory CardCountsChange.fromJson(Map<String, Object?> json) =>
      CardCountsChange(
        cardId: json['cardId']! as String,
        before: CardCounts.fromJson(json['before']! as Map<String, Object?>),
        after: CardCounts.fromJson(json['after']! as Map<String, Object?>),
      );

  /// Encodes this change to JSON.
  Map<String, Object?> toJson() => {
    'cardId': cardId,
    'before': before.toJson(),
    'after': after.toJson(),
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is CardCountsChange &&
          other.cardId == cardId &&
          other.before == before &&
          other.after == after);

  @override
  int get hashCode => Object.hash(cardId, before, after);
}

/// Changes the counts of up to [maxCardListChanges] cards, all or none.
///
/// The server answers with a conflict if a card no longer has the counts from
/// `before`. It takes a change that is already in place, so a request whose
/// answer got lost can be sent again.
@immutable
class ChangeCardListsRequest {
  /// Creates a [ChangeCardListsRequest].
  ChangeCardListsRequest({required List<CardCountsChange> changes})
    : changes = List.unmodifiable(changes);

  /// Decodes a [ChangeCardListsRequest] from JSON.
  factory ChangeCardListsRequest.fromJson(Map<String, Object?> json) =>
      ChangeCardListsRequest(
        changes: [
          for (final raw in json['changes']! as List<Object?>)
            CardCountsChange.fromJson(raw! as Map<String, Object?>),
        ],
      );

  /// The changes, at most one for each card.
  final List<CardCountsChange> changes;

  /// Encodes this request to JSON.
  Map<String, Object?> toJson() => {
    'changes': [for (final change in changes) change.toJson()],
  };
}

/// Returns the card lists of the signed-in player.
const getCardLists = Endpoint<EmptyPayload, CardListsDto>.get(
  '/api/v1/card-lists',
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _encodeEmpty,
  decodeResponse: CardListsDto.fromJson,
  encodeResponse: _encodeLists,
);

/// Changes the card lists of the signed-in player and returns all of them.
const changeCardLists = Endpoint<ChangeCardListsRequest, CardListsDto>.post(
  '/api/v1/card-lists',
  decodeRequest: ChangeCardListsRequest.fromJson,
  encodeRequest: _encodeChange,
  decodeResponse: CardListsDto.fromJson,
  encodeResponse: _encodeLists,
);

Map<String, Object?> _encodeEmpty(EmptyPayload v) => v.toJson();
Map<String, Object?> _encodeLists(CardListsDto v) => v.toJson();
Map<String, Object?> _encodeChange(ChangeCardListsRequest v) => v.toJson();
