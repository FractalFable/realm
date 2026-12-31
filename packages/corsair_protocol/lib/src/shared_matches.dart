import 'dart:math';

import 'package:corsair_core/corsair_core.dart';
import 'package:meta/meta.dart';
import 'package:realm_protocol/realm_protocol.dart';

/// Which kind of match somebody plays on their own device while others watch.
enum SharedMatchMode {
  solo,
  goldfish,
  bothSides,
  voyage,
  arena,
  learning;

  /// Parses a [SharedMatchMode] from its wire [name].
  static SharedMatchMode fromName(String name) =>
      values.asNameMap()[name] ??
      (throw ArgumentError.value(name, 'mode', 'Unknown SharedMatchMode.'));
}

final _sharedMatchId = RegExp(r'^shared-[a-z0-9]{16}$');

/// Whether [matchId] is that of a match that runs on the device of a player, who
/// lets others watch.
bool isSharedMatchId(String matchId) => _sharedMatchId.hasMatch(matchId);

/// A new ID for which [isSharedMatchId] is true. A device keeps it while its
/// table is open, so that others still watch after its connection was gone.
String newSharedMatchId([Random? random]) {
  const letters = 'abcdefghijklmnopqrstuvwxyz0123456789';
  final source = random ?? Random.secure();
  return 'shared-${[for (var i = 0; i < 16; i++) letters[source.nextInt(letters.length)]].join()}';
}

/// What others need to know of a match before they see its table.
@immutable
class SharedMatchSetup {
  /// Creates a [SharedMatchSetup].
  SharedMatchSetup({
    required this.matchId,
    required this.mode,
    required this.opponentHandle,
    List<CardDefinition> cards = const [],
    Map<PlayerSeat, List<Treasure>> treasures = const {},
  }) : cards = List.unmodifiable(cards),
       treasures = Map.unmodifiable({
         for (final MapEntry(:key, :value) in treasures.entries)
           if (value.isNotEmpty) key: List<Treasure>.unmodifiable(value),
       });

  /// Decodes a [SharedMatchSetup] from JSON.
  factory SharedMatchSetup.fromJson(Map<String, Object?> json) {
    final matchId = json['matchId']! as String;
    final opponentHandle = (json['opponentHandle']! as String).trim();
    final cards = json['cards'] as List<Object?>? ?? const [];
    final treasures = json['treasures'] as Map<Object?, Object?>? ?? const {};
    if (!isSharedMatchId(matchId)) {
      throw ArgumentError.value(matchId, 'matchId');
    }
    if (opponentHandle.isEmpty || opponentHandle.length > maxHandleLength) {
      throw ArgumentError.value(opponentHandle, 'opponentHandle');
    }
    if (cards.length > maxCards) {
      throw ArgumentError.value(cards.length, 'cards', 'Too many cards.');
    }
    return SharedMatchSetup(
      matchId: matchId,
      mode: SharedMatchMode.fromName(json['mode']! as String),
      opponentHandle: opponentHandle,
      cards: [
        for (final card in cards)
          CardDefinition.fromWholeJson(Map<String, Object?>.from(card! as Map)),
      ],
      treasures: {
        for (final MapEntry(:key, :value) in treasures.entries)
          PlayerSeat.fromName(key! as String): [
            for (final treasure in value! as List<Object?>)
              _treasure(Map<String, Object?>.from(treasure! as Map)),
          ],
      },
    );
  }

  /// How long the name of an opponent can be.
  static const maxHandleLength = 80;

  /// How many [cards] there can be: two decks in which every card is another one
  /// than usual have fewer.
  static const maxCards = 200;

  /// The ID in every table of this match, which the device makes with
  /// [newSharedMatchId]. The next match at the same table has another one, while
  /// both are shared under that of the table. It is never the ID that the device
  /// has for the match, which can tell what is hidden.
  final String matchId;
  final SharedMatchMode mode;

  /// Who plays against the one who shares, such as the name of a bot.
  final String opponentHandle;

  /// The cards that only this match has, such as the upgraded ones of a voyage.
  final List<CardDefinition> cards;

  /// What each player has for the whole match. Only what a screen shows of it.
  final Map<PlayerSeat, List<Treasure>> treasures;

  static Treasure _treasure(Map<String, Object?> json) => Treasure(
    id: json['id']! as String,
    name: json['name']! as String,
    text: json['text']! as String,
    isRare: json['isRare'] as bool? ?? false,
  );

  /// Encodes this setup to JSON.
  Map<String, Object?> toJson() => {
    'matchId': matchId,
    'mode': mode.name,
    'opponentHandle': opponentHandle,
    if (cards.isNotEmpty) 'cards': [for (final c in cards) c.toWholeJson()],
    if (treasures.isNotEmpty)
      'treasures': {
        for (final MapEntry(:key, :value) in treasures.entries)
          key.name: [
            for (final treasure in value)
              {
                'id': treasure.id,
                'name': treasure.name,
                'text': treasure.text,
                if (treasure.isRare) 'isRare': true,
              },
          ],
      },
  };
}

/// From a device that shares its match, on [shareMatchPath].
@immutable
sealed class ShareMessage {
  const ShareMessage();

  /// Decodes a [ShareMessage] from JSON.
  factory ShareMessage.fromJson(Map<String, Object?> json) =>
      switch (json['type']) {
        'setup' => ShareSetupMessage(
          SharedMatchSetup.fromJson(
            Map<String, Object?>.from(json['setup']! as Map),
          ),
        ),
        'progress' => ShareProgressMessage(_count(json['actionCount'])),
        'table' => ShareTableMessage(
          ProjectedGameState.fromJson(
            Map<String, Object?>.from(json['state']! as Map),
          ),
        ),
        'end' => const ShareEndMessage(),
        final other => throw ArgumentError.value(
          other,
          'type',
          'Unknown ShareMessage type.',
        ),
      };

  /// Encodes this message to JSON.
  Map<String, Object?> toJson();

  static int _count(Object? json) => json is int && json >= 0
      ? json
      : throw ArgumentError.value(json, 'actionCount');
}

/// Comes first on each connection, and again when another match begins at the
/// same table.
@immutable
final class const ShareSetupMessage(final SharedMatchSetup setup)
    extends ShareMessage {
  @override
  Map<String, Object?> toJson() => {'type': 'setup', 'setup': setup.toJson()};
}

/// How far the match is. Enough while nobody watches.
@immutable
final class const ShareProgressMessage(final int actionCount)
    extends ShareMessage {
  @override
  Map<String, Object?> toJson() => {
    'type': 'progress',
    'actionCount': actionCount,
  };
}

/// The whole table, as others may see it: [ProjectedGameState.overTheShoulder].
/// Only while somebody watches, or nobody sees the page, which can then fall
/// asleep. Its match has the ID in the [SharedMatchSetup].
@immutable
final class const ShareTableMessage(final ProjectedGameState state)
    extends ShareMessage {
  @override
  Map<String, Object?> toJson() => {'type': 'table', 'state': state.toJson()};
}

/// The player has left the table, or stops sharing it. Without it, the server
/// waits for them to come back.
@immutable
final class const ShareEndMessage() extends ShareMessage {
  @override
  Map<String, Object?> toJson() => {'type': 'end'};
}

/// The only thing that the server says on [shareMatchPath]: how many watch. It
/// says so again from time to time, so that a device notices when the connection
/// is gone.
@immutable
class const WatchersMessage(final int count) {
  /// Decodes a [WatchersMessage] from JSON.
  factory WatchersMessage.fromJson(Map<String, Object?> json) =>
      WatchersMessage(json['watchers']! as int);

  /// Encodes this message to JSON.
  Map<String, Object?> toJson() => {'watchers': count};

  /// How often the server says it at least.
  static const heartbeat = Duration(seconds: 20);
}

/// Where a device shares its match [matchId], for which [isSharedMatchId] is
/// true.
String shareMatchPath(String matchId) =>
    '/api/v1/shared-matches/$matchId/share';

/// Asks for the [SharedMatchSetup] of a match.
@immutable
class const GetSharedMatchRequest({required final String matchId}) {
  /// Decodes a [GetSharedMatchRequest] from JSON.
  factory GetSharedMatchRequest.fromJson(Map<String, Object?> json) =>
      GetSharedMatchRequest(matchId: json['matchId']! as String);

  /// Encodes this request to JSON.
  Map<String, Object?> toJson() => {'matchId': matchId};
}

/// What is needed to open the table of a match that somebody shares.
const getSharedMatch = Endpoint<GetSharedMatchRequest, SharedMatchSetup>.post(
  '/api/v1/shared-matches/get',
  decodeRequest: GetSharedMatchRequest.fromJson,
  encodeRequest: _encodeGetSharedMatch,
  decodeResponse: SharedMatchSetup.fromJson,
  encodeResponse: _encodeSetup,
);

Map<String, Object?> _encodeGetSharedMatch(GetSharedMatchRequest v) =>
    v.toJson();
Map<String, Object?> _encodeSetup(SharedMatchSetup v) => v.toJson();
