import 'package:corsair_core/corsair_core.dart';
import 'package:meta/meta.dart';
import 'package:realm_protocol/realm_protocol.dart';

/// Cloud-persisted player deck returned by the server.
@immutable
class SavedDeckDto {
  /// Creates a [SavedDeckDto].
  SavedDeckDto({
    required this.id,
    required this.name,
    required this.leaderId,
    required List<DeckEntry> mainDeck,
    required this.isValid,
    required this.updatedAt,
  }) : mainDeck = List.unmodifiable(mainDeck);

  /// Decodes a [SavedDeckDto] from JSON.
  factory SavedDeckDto.fromJson(Map<String, Object?> json) => SavedDeckDto(
    id: json['id']! as String,
    name: json['name']! as String,
    leaderId: json['leaderId']! as String,
    mainDeck: [
      for (final raw in json['mainDeck']! as List<Object?>)
        DeckEntry.fromJson(Map<String, Object?>.from(raw! as Map)),
    ],
    isValid: json['isValid']! as bool,
    updatedAt: DateTime.parse(json['updatedAt']! as String).toUtc(),
  );

  /// Stable deck UUID.
  final String id;

  /// Deck display name.
  final String name;

  /// Leader card printing ID.
  final String leaderId;

  /// Main deck card entries.
  final List<DeckEntry> mainDeck;

  /// Whether the deck passed server-side legality validation.
  final bool isValid;

  /// Last modification timestamp (UTC).
  final DateTime updatedAt;

  /// Converts this DTO into a pure-Dart [DeckList].
  DeckList toDeckList() =>
      DeckList(name: name, leaderId: leaderId, mainDeck: mainDeck);

  /// Encodes this DTO to JSON.
  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'leaderId': leaderId,
    'mainDeck': [for (final e in mainDeck) e.toJson()],
    'isValid': isValid,
    'updatedAt': updatedAt.toUtc().toIso8601String(),
  };
}

/// Creates or updates a player deck.
@immutable
class SaveDeckRequest {
  /// Creates a [SaveDeckRequest].
  SaveDeckRequest({
    required this.name,
    required this.leaderId,
    required List<DeckEntry> mainDeck,
    this.id,
  }) : mainDeck = List.unmodifiable(mainDeck);

  /// Decodes a [SaveDeckRequest] from JSON.
  factory SaveDeckRequest.fromJson(Map<String, Object?> json) =>
      SaveDeckRequest(
        id: json['id'] as String?,
        name: json['name']! as String,
        leaderId: json['leaderId']! as String,
        mainDeck: [
          for (final raw in json['mainDeck']! as List<Object?>)
            DeckEntry.fromJson(Map<String, Object?>.from(raw! as Map)),
        ],
      );

  /// Existing deck ID to update, or `null` to create a new deck.
  final String? id;

  /// Deck display name.
  final String name;

  /// Leader card printing ID.
  final String leaderId;

  /// Main deck entries.
  final List<DeckEntry> mainDeck;

  /// Encodes this request to JSON.
  Map<String, Object?> toJson() => {
    if (id != null) 'id': id,
    'name': name,
    'leaderId': leaderId,
    'mainDeck': [for (final e in mainDeck) e.toJson()],
  };
}

/// Request to delete a deck owned by the signed-in player.
@immutable
class const DeleteDeckRequest({required final String id}) {
  /// Decodes a [DeleteDeckRequest] from JSON.
  factory DeleteDeckRequest.fromJson(Map<String, Object?> json) =>
      DeleteDeckRequest(id: json['id']! as String);

  /// Encodes this request to JSON.
  Map<String, Object?> toJson() => {'id': id};
}

/// Response listing a player's saved decks.
@immutable
class DeckListResponse {
  /// Creates a [DeckListResponse].
  DeckListResponse({required List<SavedDeckDto> decks})
    : decks = List.unmodifiable(decks);

  /// Decodes a [DeckListResponse] from JSON.
  factory DeckListResponse.fromJson(Map<String, Object?> json) =>
      DeckListResponse(
        decks: [
          for (final raw in json['decks']! as List<Object?>)
            SavedDeckDto.fromJson(Map<String, Object?>.from(raw! as Map)),
        ],
      );

  /// All decks owned by the signed-in player.
  final List<SavedDeckDto> decks;

  /// Encodes this response to JSON.
  Map<String, Object?> toJson() => {
    'decks': [for (final d in decks) d.toJson()],
  };
}

/// Lists all cloud-saved decks for the signed-in player.
const listDecks = Endpoint<EmptyPayload, DeckListResponse>.get(
  '/api/v1/decks',
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _encodeEmpty,
  decodeResponse: DeckListResponse.fromJson,
  encodeResponse: _encodeDeckList,
);

/// Creates or updates a saved deck.
const saveDeck = Endpoint<SaveDeckRequest, SavedDeckDto>.post(
  '/api/v1/decks',
  decodeRequest: SaveDeckRequest.fromJson,
  encodeRequest: _encodeSaveDeck,
  decodeResponse: SavedDeckDto.fromJson,
  encodeResponse: _encodeSavedDeck,
);

/// Deletes a saved deck owned by the signed-in player.
const deleteDeck = Endpoint<DeleteDeckRequest, EmptyPayload>.post(
  '/api/v1/decks/delete',
  decodeRequest: DeleteDeckRequest.fromJson,
  encodeRequest: _encodeDeleteDeck,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

Map<String, Object?> _encodeEmpty(EmptyPayload v) => v.toJson();
Map<String, Object?> _encodeDeckList(DeckListResponse v) => v.toJson();
Map<String, Object?> _encodeSaveDeck(SaveDeckRequest v) => v.toJson();
Map<String, Object?> _encodeSavedDeck(SavedDeckDto v) => v.toJson();
Map<String, Object?> _encodeDeleteDeck(DeleteDeckRequest v) => v.toJson();
