import 'package:meta/meta.dart';
import 'package:realm_protocol/realm_protocol.dart';

/// Where in the app a player is, which says roughly what they do.
enum PlayerPlace {
  lobby,
  decks,
  cards,

  /// At the table of an online match, as a player or to watch.
  table,

  /// In a match on the own device, such as against a bot.
  solo,
  voyage,
  arena,

  /// Anywhere else, or in a version of the app that does not say it.
  other;

  /// Parses a [PlayerPlace] from its wire [name].
  static PlayerPlace fromName(String name) =>
      values.asNameMap()[name] ??
      (throw ArgumentError.value(name, 'place', 'Unknown PlayerPlace.'));
}

/// What a device says on the live-updates socket, and says again on each new
/// connection: where its player is.
@immutable
class const PlayerPlaceMessage(final PlayerPlace place) {
  /// Decodes a [PlayerPlaceMessage] from JSON.
  factory PlayerPlaceMessage.fromJson(Map<String, Object?> json) =>
      PlayerPlaceMessage(PlayerPlace.fromName(json['place']! as String));

  /// Encodes this message to JSON.
  Map<String, Object?> toJson() => {'place': place.name};
}

/// Somebody who has the app open now.
@immutable
class const OnlinePlayerDto({
  required final String accountId,
  required final String handle,
  required final PlayerPlace place,

  /// Who their unfinished match is against, while they are at an online table.
  final String? opponentHandle,

  /// Whether this is the one who asks.
  final bool isYou = false,
}) {
  /// Decodes an [OnlinePlayerDto] from JSON.
  factory OnlinePlayerDto.fromJson(Map<String, Object?> json) =>
      OnlinePlayerDto(
        accountId: json['accountId']! as String,
        handle: json['handle']! as String,
        place: PlayerPlace.fromName(json['place']! as String),
        opponentHandle: json['opponentHandle'] as String?,
        isYou: json['isYou'] as bool? ?? false,
      );

  /// Encodes this player to JSON.
  Map<String, Object?> toJson() => {
    'accountId': accountId,
    'handle': handle,
    'place': place.name,
    'opponentHandle': ?opponentHandle,
    if (isYou) 'isYou': true,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is OnlinePlayerDto &&
          other.accountId == accountId &&
          other.handle == handle &&
          other.place == place &&
          other.opponentHandle == opponentHandle &&
          other.isYou == isYou);

  @override
  int get hashCode =>
      Object.hash(accountId, handle, place, opponentHandle, isYou);
}

/// Everybody who is online.
@immutable
class OnlinePlayersResponse {
  /// Creates an [OnlinePlayersResponse].
  OnlinePlayersResponse({required List<OnlinePlayerDto> players})
    : players = List.unmodifiable(players);

  /// Decodes an [OnlinePlayersResponse] from JSON.
  factory OnlinePlayersResponse.fromJson(Map<String, Object?> json) =>
      OnlinePlayersResponse(
        players: [
          for (final raw in json['players']! as List<Object?>)
            OnlinePlayerDto.fromJson(Map<String, Object?>.from(raw! as Map)),
        ],
      );

  /// The one who asks comes first, then the others by name.
  final List<OnlinePlayerDto> players;

  /// Encodes this response to JSON.
  Map<String, Object?> toJson() => {
    'players': [for (final player in players) player.toJson()],
  };
}

/// Lists who has the app open.
const listOnlinePlayers = Endpoint<EmptyPayload, OnlinePlayersResponse>.get(
  '/api/v1/players/online',
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _encodeEmpty,
  decodeResponse: OnlinePlayersResponse.fromJson,
  encodeResponse: _encodePlayers,
);

Map<String, Object?> _encodeEmpty(EmptyPayload v) => v.toJson();
Map<String, Object?> _encodePlayers(OnlinePlayersResponse v) => v.toJson();
