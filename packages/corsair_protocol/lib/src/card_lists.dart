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

/// Changes the lists by [steps] for up to [maxCardListChanges] cards, all or
/// none.
///
/// The server makes the steps of one [id] once, however often they arrive. So a
/// request whose answer got lost can be sent again, exactly as it was.
@immutable
class ChangeCardListsRequest {
  /// Creates a [ChangeCardListsRequest].
  ChangeCardListsRequest({required this.id, required List<CardStep> steps})
    : steps = List.unmodifiable(steps);

  /// Decodes a [ChangeCardListsRequest] from JSON.
  factory ChangeCardListsRequest.fromJson(Map<String, Object?> json) =>
      ChangeCardListsRequest(
        id: json['id']! as String,
        steps: [
          for (final raw in json['steps']! as List<Object?>)
            CardStep.fromJson(raw! as Map<String, Object?>),
        ],
      );

  /// What an [id] looks like: 32 random hexadecimal digits.
  static final RegExp idPattern = RegExp(r'^[0-9a-f]{32}$');

  /// Tells this request from every other one of the player.
  final String id;

  /// The steps, at most one for each card.
  final List<CardStep> steps;

  /// Encodes this request to JSON.
  Map<String, Object?> toJson() => {
    'id': id,
    'steps': [for (final step in steps) step.toJson()],
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ChangeCardListsRequest &&
          other.id == id &&
          other.steps.length == steps.length &&
          other.steps.indexed.every((e) => e.$2 == steps[e.$1]));

  @override
  int get hashCode => Object.hash(id, Object.hashAll(steps));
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
