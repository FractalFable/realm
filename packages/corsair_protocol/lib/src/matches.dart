import 'dart:convert';
import 'dart:typed_data';

import 'package:corsair_core/corsair_core.dart';
import 'package:meta/meta.dart';
import 'package:realm_protocol/realm_protocol.dart';

import 'shared_matches.dart';

/// Live hint event type names published on `/api/v1/ws`.
abstract final class CorsairLiveEvents {
  /// Public room list changed (clients refetch `/api/v1/rooms`).
  static const String roomsChanged = 'corsair.rooms_changed';

  /// Matchmaking pairings changed (clients refetch `/api/v1/matchmaking/status`).
  static const String matchmakingUpdated = 'corsair.matchmaking_updated';

  /// Somebody came, left, or does something else (clients refetch
  /// `/api/v1/players/online`).
  static const String playersChanged = 'corsair.players_changed';

  /// Something happened in a tournament (clients refetch
  /// `/api/v1/tournaments`).
  // realm-allow-unused: the server's side of tournaments comes in the next PR.
  static const String tournamentsChanged = 'corsair.tournaments_changed';
}

/// Summary row for a finished (or active) match in history / replay browser.
@immutable
class const ReplaySummaryDto({
  required final String matchId,
  required final String p1Handle,
  required final String p2Handle,
  required final int actionCount,
  required final DateTime startedAt,
  final PlayerSeat? winnerSeat,
  final EndReason? endReason,
  final DateTime? endedAt,
}) {
  /// Decodes a [ReplaySummaryDto] from JSON.
  factory ReplaySummaryDto.fromJson(Map<String, Object?> json) =>
      ReplaySummaryDto(
        matchId: json['matchId']! as String,
        p1Handle: json['p1Handle']! as String,
        p2Handle: json['p2Handle']! as String,
        winnerSeat: json['winnerSeat'] == null
            ? null
            : PlayerSeat.fromName(json['winnerSeat']! as String),
        endReason: json['endReason'] == null
            ? null
            : EndReason.fromName(json['endReason']! as String),
        actionCount: json['actionCount']! as int,
        startedAt: DateTime.parse(json['startedAt']! as String).toUtc(),
        endedAt: json['endedAt'] == null
            ? null
            : DateTime.parse(json['endedAt']! as String).toUtc(),
      );

  /// Encodes this summary to JSON.
  Map<String, Object?> toJson() => {
    'matchId': matchId,
    'p1Handle': p1Handle,
    'p2Handle': p2Handle,
    if (winnerSeat != null) 'winnerSeat': winnerSeat!.name,
    if (endReason != null) 'endReason': endReason!.name,
    'actionCount': actionCount,
    'startedAt': startedAt.toUtc().toIso8601String(),
    if (endedAt != null) 'endedAt': endedAt!.toUtc().toIso8601String(),
  };
}

/// Response listing recent match replays.
@immutable
class ReplayListResponse {
  /// Creates a [ReplayListResponse].
  ReplayListResponse({required List<ReplaySummaryDto> replays})
    : replays = List.unmodifiable(replays);

  /// Decodes a [ReplayListResponse] from JSON.
  factory ReplayListResponse.fromJson(Map<String, Object?> json) =>
      ReplayListResponse(
        replays: [
          for (final raw in json['replays']! as List<Object?>)
            ReplaySummaryDto.fromJson(Map<String, Object?>.from(raw! as Map)),
        ],
      );

  /// Recent replays.
  final List<ReplaySummaryDto> replays;

  /// Encodes this response to JSON.
  Map<String, Object?> toJson() => {
    'replays': [for (final r in replays) r.toJson()],
  };
}

/// The results of the player's own online matches.
@immutable
class MatchResultsResponse {
  /// Creates a [MatchResultsResponse].
  MatchResultsResponse({required List<PlayedResult> results})
    : results = List.unmodifiable(results);

  /// Decodes a [MatchResultsResponse] from JSON.
  factory MatchResultsResponse.fromJson(Map<String, Object?> json) =>
      MatchResultsResponse(
        results: [
          for (final raw in json['results']! as List<Object?>)
            PlayedResult.fromJson(Map<String, Object?>.from(raw! as Map)),
        ],
      );

  /// The newest first, at most [PlayedResult.maxCount].
  final List<PlayedResult> results;

  /// Encodes this response to JSON.
  Map<String, Object?> toJson() => {
    'results': [for (final result in results) result.toJson()],
  };
}

/// Request to fetch a complete deterministic replay record by match ID.
@immutable
class const GetReplayRequest({required final String matchId}) {
  /// Decodes a [GetReplayRequest] from JSON.
  factory GetReplayRequest.fromJson(Map<String, Object?> json) =>
      GetReplayRequest(matchId: json['matchId']! as String);

  /// Encodes this request to JSON.
  Map<String, Object?> toJson() => {'matchId': matchId};
}

/// Marks a moment of one's own match, so that it is easy to find in the replay.
/// The same moment counts once, so a request can be sent again.
@immutable
class const SetCheckpointRequest({
  required final String matchId,

  /// The [ProjectedGameState.sequence] of the table that the player saw.
  required final int sequence,
}) {
  /// Decodes a [SetCheckpointRequest] from JSON.
  factory SetCheckpointRequest.fromJson(Map<String, Object?> json) =>
      SetCheckpointRequest(
        matchId: json['matchId']! as String,
        sequence: json['sequence']! as int,
      );

  /// Encodes this request to JSON.
  Map<String, Object?> toJson() => {'matchId': matchId, 'sequence': sequence};

  /// How many checkpoints a player can set in a match.
  static const maxPerMatch = 20;
}

/// Request to end a running match of the player, who loses it.
@immutable
class const GiveUpMatchRequest({required final String matchId}) {
  /// Decodes a [GiveUpMatchRequest] from JSON.
  factory GiveUpMatchRequest.fromJson(Map<String, Object?> json) =>
      GiveUpMatchRequest(matchId: json['matchId']! as String);

  /// Encodes this request to JSON.
  Map<String, Object?> toJson() => {'matchId': matchId};
}

/// Gives the server a picture for the own side of a match, for as long as
/// somebody is at the table. It takes the place of the last one of its [kind].
/// A [MatchLook] can name it from then on.
@immutable
class const SetMatchPictureRequest({
  required final String matchId,
  required final MatchPictureKind kind,
  required final String id,

  /// A JPEG or PNG file.
  required final Uint8List file,
}) {
  /// Decodes a [SetMatchPictureRequest] from JSON.
  factory SetMatchPictureRequest.fromJson(Map<String, Object?> json) =>
      SetMatchPictureRequest(
        matchId: json['matchId']! as String,
        kind: MatchPictureKind.fromName(json['kind']! as String),
        id: _lookName(json['id'])!,
        file: base64Decode(json['file']! as String),
      );

  /// Encodes this request to JSON.
  Map<String, Object?> toJson() => {
    'matchId': matchId,
    'kind': kind.name,
    'id': id,
    'file': base64Encode(file),
  };
}

/// Asks for the picture [id] that the player in [seat] has for [kind].
@immutable
class const GetMatchPictureRequest({
  required final String matchId,
  required final PlayerSeat seat,
  required final MatchPictureKind kind,
  required final String id,
}) {
  /// Decodes a [GetMatchPictureRequest] from JSON.
  factory GetMatchPictureRequest.fromJson(Map<String, Object?> json) =>
      GetMatchPictureRequest(
        matchId: json['matchId']! as String,
        seat: PlayerSeat.fromName(json['seat']! as String),
        kind: MatchPictureKind.fromName(json['kind']! as String),
        id: _lookName(json['id'])!,
      );

  /// Encodes this request to JSON.
  Map<String, Object?> toJson() => {
    'matchId': matchId,
    'seat': seat.name,
    'kind': kind.name,
    'id': id,
  };
}

/// The file of a picture.
@immutable
class const MatchPictureResponse({required final Uint8List file}) {
  /// Decodes a [MatchPictureResponse] from JSON.
  factory MatchPictureResponse.fromJson(Map<String, Object?> json) =>
      MatchPictureResponse(file: base64Decode(json['file']! as String));

  /// Encodes this response to JSON.
  Map<String, Object?> toJson() => {'file': base64Encode(file)};
}

/// Full deterministic replay payload for playback in `corsair_table`.
@immutable
class const MatchReplayResponse({
  required final ReplaySummaryDto summary,
  required final ReplayRecord record,
}) {
  /// Decodes a [MatchReplayResponse] from JSON.
  factory MatchReplayResponse.fromJson(Map<String, Object?> json) =>
      MatchReplayResponse(
        summary: ReplaySummaryDto.fromJson(
          Map<String, Object?>.from(json['summary']! as Map),
        ),
        record: ReplayRecord.fromJson(
          Map<String, Object?>.from(json['record']! as Map),
        ),
      );

  /// Encodes this response to JSON.
  Map<String, Object?> toJson() => {
    'summary': summary.toJson(),
    'record': record.toJson(),
  };
}

/// The reactions that players can send each other in a match. There is no way
/// to send a text of one's own.
enum MatchEmote {
  hello,
  goodLuck,
  nicePlay,
  wellPlayed,
  thanks,
  wow,
  thinking,
  oops,
  gg;

  /// How long a player has to wait between two reactions.
  static const cooldown = Duration(seconds: 3);

  /// Parses a [MatchEmote] from its wire [name].
  static MatchEmote fromName(String name) =>
      values.asNameMap()[name] ??
      (throw ArgumentError.value(name, 'emote', 'Unknown MatchEmote.'));
}

/// A drawn playmat or sleeve, by the names of its pattern and its color. What
/// they look like is up to the app, which can be older or newer than that of the
/// other player.
@immutable
class const MatchDesign({
  required final String pattern,
  required final String color,
}) {
  /// Decodes a [MatchDesign] from JSON.
  factory MatchDesign.fromJson(Map<String, Object?> json) => MatchDesign(
    pattern: _lookName(json['pattern'])!,
    color: _lookName(json['color'])!,
  );

  /// Encodes this design to JSON.
  Map<String, Object?> toJson() => {'pattern': pattern, 'color': color};

  @override
  bool operator ==(Object other) =>
      other is MatchDesign && other.pattern == pattern && other.color == color;

  @override
  int get hashCode => Object.hash(pattern, color);
}

/// The places of a look where a player can have a picture of their own.
enum MatchPictureKind {
  mat(maxBytes: 1024 * 1024),
  sleeve(maxBytes: 300 * 1024);

  new({required this.maxBytes});

  /// How large the file is at most.
  final int maxBytes;

  /// How many pixels each side has at most.
  static const maxSide = 2048;

  /// Parses a [MatchPictureKind] from its wire [name].
  static MatchPictureKind fromName(String name) =>
      values.asNameMap()[name] ??
      (throw ArgumentError.value(name, 'kind', 'Unknown MatchPictureKind.'));
}

/// A picture of a player at the table: which one, what is in the middle of its
/// place, and how close it is. The file itself comes with [getMatchPicture].
@immutable
class const MatchPicture({
  required final String id,

  /// From the left at 0 to the right at 1.
  final double x = 0.5,

  /// From the top at 0 to the bottom at 1.
  final double y = 0.5,

  /// How much larger the picture is than it has to be, up to [maxZoom].
  final double zoom = 1,
}) {
  /// Decodes a [MatchPicture] from JSON.
  factory MatchPicture.fromJson(Map<String, Object?> json) => MatchPicture(
    id: _lookName(json['id'])!,
    x: _within(json['x'], 0, 1),
    y: _within(json['y'], 0, 1),
    zoom: _within(json['zoom'], 1, maxZoom),
  );

  static double _within(Object? json, double min, double max) {
    final value = (json! as num).toDouble();
    // This also leaves out what is no number.
    if (!(value >= min && value <= max)) {
      throw ArgumentError.value(value, 'picture', 'Not from $min to $max.');
    }
    return value;
  }

  static const maxZoom = 4.0;

  /// Encodes this picture to JSON.
  Map<String, Object?> toJson() => {'id': id, 'x': x, 'y': y, 'zoom': zoom};

  @override
  bool operator ==(Object other) =>
      other is MatchPicture &&
      other.id == id &&
      other.x == x &&
      other.y == y &&
      other.zoom == zoom;

  @override
  int get hashCode => Object.hash(id, x, y, zoom);
}

/// How the side of a player looks to everybody at the table. What is missing
/// looks as the app comes.
@immutable
class const MatchLook({
  final MatchDesign? mat,
  final MatchDesign? sleeve,

  /// In place of [mat] and [sleeve]. Apart from them, because an app that knows
  /// no pictures leaves these out.
  final MatchPicture? matPicture,
  final MatchPicture? sleevePicture,

  /// The arrow of their attacks, and its color on a target.
  final String? arrow,
  final String? arrowColor,
}) {
  /// Decodes a [MatchLook] from JSON.
  factory MatchLook.fromJson(Map<String, Object?> json) => MatchLook(
    mat: _design(json['mat']),
    sleeve: _design(json['sleeve']),
    matPicture: _picture(json['matPicture']),
    sleevePicture: _picture(json['sleevePicture']),
    arrow: _lookName(json['arrow']),
    arrowColor: _lookName(json['arrowColor']),
  );

  static MatchDesign? _design(Object? json) => json == null
      ? null
      : MatchDesign.fromJson(Map<String, Object?>.from(json as Map));

  static MatchPicture? _picture(Object? json) => json == null
      ? null
      : MatchPicture.fromJson(Map<String, Object?>.from(json as Map));

  /// The picture of [kind], if there is one.
  MatchPicture? pictureOf(MatchPictureKind kind) => switch (kind) {
    .mat => matPicture,
    .sleeve => sleevePicture,
  };

  /// The same with only the pictures that [isThere] says are there.
  MatchLook withPictures(
    bool Function(MatchPictureKind kind, String id) isThere,
  ) {
    MatchPicture? keep(MatchPictureKind kind) {
      final picture = pictureOf(kind);
      return picture != null && isThere(kind, picture.id) ? picture : null;
    }

    return MatchLook(
      mat: mat,
      sleeve: sleeve,
      matPicture: keep(.mat),
      sleevePicture: keep(.sleeve),
      arrow: arrow,
      arrowColor: arrowColor,
    );
  }

  /// Encodes this look to JSON.
  Map<String, Object?> toJson() => {
    'mat': ?mat?.toJson(),
    'sleeve': ?sleeve?.toJson(),
    'matPicture': ?matPicture?.toJson(),
    'sleevePicture': ?sleevePicture?.toJson(),
    'arrow': ?arrow,
    'arrowColor': ?arrowColor,
  };

  @override
  bool operator ==(Object other) =>
      other is MatchLook &&
      other.mat == mat &&
      other.sleeve == sleeve &&
      other.matPicture == matPicture &&
      other.sleevePicture == sleevePicture &&
      other.arrow == arrow &&
      other.arrowColor == arrowColor;

  @override
  int get hashCode =>
      Object.hash(mat, sleeve, matPicture, sleevePicture, arrow, arrowColor);
}

final _lookNamePattern = RegExp(r'^[A-Za-z0-9]{1,24}$');

/// A name in a look. The server passes it on without knowing it, so it must not
/// be a text that somebody could read.
String? _lookName(Object? json) {
  final name = json as String?;
  if (name != null && !_lookNamePattern.hasMatch(name)) {
    throw ArgumentError.value(name, 'look', 'Not a name.');
  }
  return name;
}

/// Client-to-server WebSocket message on `/api/v1/matches/<matchId>/ws`.
@immutable
sealed class MatchClientMessage {
  const MatchClientMessage();

  /// Decodes a [MatchClientMessage] from JSON.
  factory MatchClientMessage.fromJson(Map<String, Object?> json) =>
      switch (json['type'] as String?) {
        'submitAction' => SubmitMatchActionMessage(
          expectedSequence: json['expectedSequence']! as int,
          action: GameAction.fromJson(
            Map<String, Object?>.from(json['action']! as Map),
          ),
        ),
        'resync' => const RequestResyncMessage(),
        'ping' => const PingMatchMessage(),
        'emote' => SendEmoteMessage(
          emote: MatchEmote.fromName(json['emote']! as String),
        ),
        'rematch' => const AskForRematchMessage(),
        'look' => SetMatchLookMessage(
          look: MatchLook.fromJson(
            Map<String, Object?>.from(json['look']! as Map),
          ),
        ),
        'askCoach' => AskCoachMessage(sequence: json['sequence']! as int),
        final other => throw ArgumentError.value(
          other,
          'type',
          'Unknown MatchClientMessage type.',
        ),
      };

  /// Encodes this message to JSON.
  Map<String, Object?> toJson();
}

/// Submits a player [GameAction] guarded by [expectedSequence] for idempotency.
@immutable
final class const SubmitMatchActionMessage({
  required final int expectedSequence,
  required final GameAction action,
}) extends MatchClientMessage {
  @override
  Map<String, Object?> toJson() => {
    'type': 'submitAction',
    'expectedSequence': expectedSequence,
    'action': action.toJson(),
  };
}

/// Requests a full seat-projected state snapshot (e.g. after reconnect).
@immutable
final class const RequestResyncMessage() extends MatchClientMessage {
  @override
  Map<String, Object?> toJson() => {'type': 'resync'};
}

/// Lightweight keepalive ping over the match WebSocket.
@immutable
final class const PingMatchMessage() extends MatchClientMessage {
  @override
  Map<String, Object?> toJson() => {'type': 'ping'};
}

/// Sends a preset emote from a seated player.
@immutable
final class const SendEmoteMessage({required final MatchEmote emote})
    extends MatchClientMessage {
  @override
  Map<String, Object?> toJson() => {'type': 'emote', 'emote': emote.name};
}

/// Asks the opponent of a match that is over for another one. It starts once
/// both have asked.
@immutable
final class const AskForRematchMessage() extends MatchClientMessage {
  @override
  Map<String, Object?> toJson() => {'type': 'rematch'};
}

/// Tells everybody at the table how the side of this player looks. Only for a
/// server that has sent a [MatchLooksMessage], because an older one refuses it.
@immutable
final class const SetMatchLookMessage({required final MatchLook look})
    extends MatchClientMessage {
  @override
  Map<String, Object?> toJson() => {'type': 'look', 'look': look.toJson()};
}

/// Asks the bot what the player could do after action [sequence]. Only where
/// [MatchSnapshotMessage.allowsCoach], and from then on, everybody at the table
/// sees that this player has a coach.
@immutable
final class const AskCoachMessage({required final int sequence})
    extends MatchClientMessage {
  @override
  Map<String, Object?> toJson() => {'type': 'askCoach', 'sequence': sequence};
}

/// Server-to-client WebSocket message on `/api/v1/matches/<matchId>/ws`.
@immutable
sealed class MatchServerMessage {
  const MatchServerMessage();

  /// Decodes a [MatchServerMessage] from JSON.
  factory MatchServerMessage.fromJson(Map<String, Object?> json) =>
      switch (json['type'] as String?) {
        'snapshot' => MatchSnapshotMessage(
          state: ProjectedGameState.fromJson(
            Map<String, Object?>.from(json['state']! as Map),
          ),
          p1Handle: json['p1Handle']! as String,
          p2Handle: json['p2Handle']! as String,
          p1Connected: (json['p1Connected'] as bool?) ?? true,
          p2Connected: (json['p2Connected'] as bool?) ?? true,
          turnClock: switch (json['turnClock']) {
            final Map<Object?, Object?> clock => TurnClockDto.fromJson(
              Map<String, Object?>.from(clock),
            ),
            _ => null,
          },
          gameClock: switch (json['gameClock']) {
            final Map<Object?, Object?> clock => GameClockDto.fromJson(
              Map<String, Object?>.from(clock),
            ),
            _ => null,
          },
          allowsCoach: (json['allowsCoach'] as bool?) ?? false,
          coachedSeats: {
            for (final seat in (json['coachedSeats'] as List<Object?>?) ?? [])
              PlayerSeat.fromName(seat! as String),
          },
          ownDeck: switch (json['ownDeck']) {
            final Map<Object?, Object?> deck => DeckList.fromJson(
              Map<String, Object?>.from(deck),
            ),
            _ => null,
          },
        ),
        'coach' => CoachAnswerMessage(
          sequence: json['sequence']! as int,
          advice: switch (json['advice']) {
            final Map<Object?, Object?> advice => CoachAdvice.fromJson(
              Map<String, Object?>.from(advice),
            ),
            _ => null,
          },
          failed: (json['failed'] as bool?) ?? false,
        ),
        'rejected' => MatchActionRejectedMessage(
          code: _ruleErrorCode(json['code']! as String),
          message: json['message']! as String,
          currentSequence: json['currentSequence']! as int,
        ),
        'presence' => MatchPresenceMessage(
          seat: PlayerSeat.fromName(json['seat']! as String),
          connected: json['connected']! as bool,
          reconnectRemainingMs: json['reconnectRemainingMs'] as int?,
        ),
        'emote' => MatchEmoteMessage(
          seat: PlayerSeat.fromName(json['seat']! as String),
          emote: MatchEmote.fromName(json['emote']! as String),
          sentAtMs: json['sentAtMs']! as int,
        ),
        'pong' => const MatchPongMessage(),
        'closed' => const MatchClosedMessage(),
        'looks' => MatchLooksMessage(
          looks: {
            for (final MapEntry(:key, :value)
                in (json['looks']! as Map).entries)
              PlayerSeat.fromName(key as String): MatchLook.fromJson(
                Map<String, Object?>.from(value as Map),
              ),
          },
        ),
        'rematch' => MatchRematchMessage(
          asked: json['asked']! as bool,
          opponentAsked: json['opponentAsked']! as bool,
          opponentHere: json['opponentHere']! as bool,
          wasRated: json['wasRated']! as bool,
          nextMatchId: json['nextMatchId'] as String?,
          problem: json['problem'] as String?,
        ),
        final other => throw ArgumentError.value(
          other,
          'type',
          'Unknown MatchServerMessage type.',
        ),
      };

  /// Encodes this message to JSON.
  Map<String, Object?> toJson();
}

/// Authoritative seat-projected snapshot of the match state.
@immutable
final class const MatchSnapshotMessage({
  required final ProjectedGameState state,
  required final String p1Handle,
  required final String p2Handle,
  final bool p1Connected = true,
  final bool p2Connected = true,

  /// Without it, players can take as long as they want.
  final TurnClockDto? turnClock,

  /// Only games of a tournament have to end in time.
  final GameClockDto? gameClock,

  /// Whether players may ask the bot for advice in this match.
  final bool allowsCoach = false,

  /// Who has asked it so far.
  final Set<PlayerSeat> coachedSeats = const {},

  /// The deck of the player who gets this, and never that of anybody else. It
  /// stays the same for the whole match, so only the first snapshot of a
  /// connection and the answer to a [RequestResyncMessage] have it.
  final DeckList? ownDeck,
}) extends MatchServerMessage {
  @override
  Map<String, Object?> toJson() => {
    'type': 'snapshot',
    'state': state.toJson(),
    'p1Handle': p1Handle,
    'p2Handle': p2Handle,
    'p1Connected': p1Connected,
    'p2Connected': p2Connected,
    'turnClock': ?turnClock?.toJson(),
    'gameClock': ?gameClock?.toJson(),
    if (allowsCoach) 'allowsCoach': true,
    if (coachedSeats.isNotEmpty)
      'coachedSeats': [for (final seat in coachedSeats) seat.name],
    'ownDeck': ?ownDeck?.toJson(),
  };
}

/// What the bot says to an [AskCoachMessage]. Only the player who asked gets it.
@immutable
final class const CoachAnswerMessage({
  required final int sequence,

  /// `null` if the player has nothing to choose, or if it [failed].
  final CoachAdvice? advice,
  final bool failed = false,
}) extends MatchServerMessage {
  @override
  Map<String, Object?> toJson() => {
    'type': 'coach',
    'sequence': sequence,
    'advice': ?advice?.toJson(),
    if (failed) 'failed': true,
  };
}

/// How long a game of a tournament may still take.
@immutable
class const GameClockDto({
  /// Until its last turns begin, or if they have, until it ends.
  required final int remainingMs,

  /// The number of the turn after which it ends, once the time is over. Then
  /// whoever has more Life wins.
  final int? lastTurn,
}) {
  /// Decodes a [GameClockDto] from JSON.
  factory GameClockDto.fromJson(Map<String, Object?> json) => GameClockDto(
    remainingMs: json['remainingMs']! as int,
    lastTurn: json['lastTurn'] as int?,
  );

  /// Encodes this clock to JSON.
  Map<String, Object?> toJson() => {
    'remainingMs': remainingMs,
    'lastTurn': ?lastTurn,
  };
}

/// How long the player whose move it is may still take before they lose.
@immutable
class const TurnClockDto({
  required final PlayerSeat seat,

  /// From when the message was sent. Not a point in time, because the clocks of
  /// devices differ.
  required final int remainingMs,
}) {
  /// Decodes a [TurnClockDto] from JSON.
  factory TurnClockDto.fromJson(Map<String, Object?> json) => TurnClockDto(
    seat: PlayerSeat.fromName(json['seat']! as String),
    remainingMs: json['remainingMs']! as int,
  );

  /// Encodes this clock to JSON.
  Map<String, Object?> toJson() => {
    'seat': seat.name,
    'remainingMs': remainingMs,
  };
}

/// Authoritative rejection of an invalid or stale action.
@immutable
final class const MatchActionRejectedMessage({
  required final RuleErrorCode code,
  required final String message,
  required final int currentSequence,
}) extends MatchServerMessage {
  @override
  Map<String, Object?> toJson() => {
    'type': 'rejected',
    'code': code.name,
    'message': message,
    'currentSequence': currentSequence,
  };
}

/// Connection / reconnect grace-timer update for a player seat.
@immutable
final class const MatchPresenceMessage({
  required final PlayerSeat seat,
  required final bool connected,

  /// How long they may still take to come back, from when the message was sent.
  /// Not a point in time, because the clocks of devices differ.
  final int? reconnectRemainingMs,
}) extends MatchServerMessage {
  @override
  Map<String, Object?> toJson() => {
    'type': 'presence',
    'seat': seat.name,
    'connected': connected,
    'reconnectRemainingMs': ?reconnectRemainingMs,
  };
}

/// Broadcast of a preset emote sent by a seated player.
@immutable
final class const MatchEmoteMessage({
  required final PlayerSeat seat,
  required final MatchEmote emote,
  required final int sentAtMs,
}) extends MatchServerMessage {
  @override
  Map<String, Object?> toJson() => {
    'type': 'emote',
    'seat': seat.name,
    'emote': emote.name,
    'sentAtMs': sentAtMs,
  };
}

/// Whether there will be another match between the same players. Each of them
/// gets their own once the match is over, and again whenever it changes.
@immutable
final class const MatchRematchMessage({
  /// Whether the receiver has asked for it.
  required final bool asked,
  required final bool opponentAsked,

  /// Whether the opponent is still at the table.
  required final bool opponentHere,

  /// Whether the match that is over changed ratings. A rematch never does.
  required final bool wasRated,

  /// The next match, once it has started.
  final String? nextMatchId,

  /// Why it did not start although both had asked.
  final String? problem,
}) extends MatchServerMessage {
  @override
  Map<String, Object?> toJson() => {
    'type': 'rematch',
    'asked': asked,
    'opponentAsked': opponentAsked,
    'opponentHere': opponentHere,
    'wasRated': wasRated,
    'nextMatchId': ?nextMatchId,
    'problem': ?problem,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MatchRematchMessage &&
          other.asked == asked &&
          other.opponentAsked == opponentAsked &&
          other.opponentHere == opponentHere &&
          other.wasRated == wasRated &&
          other.nextMatchId == nextMatchId &&
          other.problem == problem);

  @override
  int get hashCode => Object.hash(
    asked,
    opponentAsked,
    opponentHere,
    wasRated,
    nextMatchId,
    problem,
  );
}

/// How the sides of the players look. Everybody gets it first of all when they
/// come to the table, and again whenever a player changes something. Apps that
/// do not know it leave it out.
@immutable
final class const MatchLooksMessage({
  /// Without those who have not said it, for example with an older app.
  required final Map<PlayerSeat, MatchLook> looks,
}) extends MatchServerMessage {
  @override
  Map<String, Object?> toJson() => {
    'type': 'looks',
    'looks': {
      for (final MapEntry(:key, :value) in looks.entries)
        key.name: value.toJson(),
    },
  };
}

/// Keepalive reply from the server.
@immutable
final class const MatchPongMessage() extends MatchServerMessage {
  @override
  Map<String, Object?> toJson() => {'type': 'pong'};
}

/// There is nothing more to see: whoever shared this match has left it.
@immutable
final class const MatchClosedMessage() extends MatchServerMessage {
  @override
  Map<String, Object?> toJson() => {'type': 'closed'};
}

/// Summary row for an active match open to spectators.
@immutable
class const LiveMatchSummaryDto({
  required final String matchId,
  required final String mode,
  required final String p1Handle,
  required final String p2Handle,
  required final int actionCount,
  required final DateTime startedAt,
}) {
  /// Decodes a [LiveMatchSummaryDto] from JSON.
  factory LiveMatchSummaryDto.fromJson(Map<String, Object?> json) =>
      LiveMatchSummaryDto(
        matchId: json['matchId']! as String,
        mode: json['mode']! as String,
        p1Handle: json['p1Handle']! as String,
        p2Handle: json['p2Handle']! as String,
        actionCount: json['actionCount']! as int,
        startedAt: DateTime.parse(json['startedAt']! as String).toUtc(),
      );

  /// Encodes this summary to JSON.
  Map<String, Object?> toJson() => {
    'matchId': matchId,
    'mode': mode,
    'p1Handle': p1Handle,
    'p2Handle': p2Handle,
    'actionCount': actionCount,
    'startedAt': startedAt.toUtc().toIso8601String(),
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is LiveMatchSummaryDto &&
          other.matchId == matchId &&
          other.mode == mode &&
          other.p1Handle == p1Handle &&
          other.p2Handle == p2Handle &&
          other.actionCount == actionCount &&
          other.startedAt.toUtc() == startedAt.toUtc());

  @override
  int get hashCode => Object.hash(
    matchId,
    mode,
    p1Handle,
    p2Handle,
    actionCount,
    startedAt.toUtc(),
  );
}

/// Response listing active spectatable matches.
@immutable
class LiveMatchListResponse {
  /// Creates a [LiveMatchListResponse].
  LiveMatchListResponse({required List<LiveMatchSummaryDto> matches})
    : matches = List.unmodifiable(matches);

  /// Decodes a [LiveMatchListResponse] from JSON.
  factory LiveMatchListResponse.fromJson(Map<String, Object?> json) =>
      LiveMatchListResponse(
        matches: [
          for (final raw in json['matches']! as List<Object?>)
            LiveMatchSummaryDto.fromJson(
              Map<String, Object?>.from(raw! as Map),
            ),
        ],
      );

  /// Active matches allowing spectators.
  final List<LiveMatchSummaryDto> matches;

  /// Encodes this response to JSON.
  Map<String, Object?> toJson() => {
    'matches': [for (final m in matches) m.toJson()],
  };
}

/// Summary of the signed-in player's active match for rejoin prompts.
@immutable
class const ActiveMatchSummaryDto({
  required final String matchId,
  required final PlayerSeat seat,
  required final String mode,
  required final String opponentHandle,
  required final DateTime startedAt,
}) {
  /// Decodes an [ActiveMatchSummaryDto] from JSON.
  factory ActiveMatchSummaryDto.fromJson(Map<String, Object?> json) =>
      ActiveMatchSummaryDto(
        matchId: json['matchId']! as String,
        seat: PlayerSeat.fromName(json['seat']! as String),
        mode: json['mode']! as String,
        opponentHandle: json['opponentHandle']! as String,
        startedAt: DateTime.parse(json['startedAt']! as String).toUtc(),
      );

  /// Encodes this summary to JSON.
  Map<String, Object?> toJson() => {
    'matchId': matchId,
    'seat': seat.name,
    'mode': mode,
    'opponentHandle': opponentHandle,
    'startedAt': startedAt.toUtc().toIso8601String(),
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ActiveMatchSummaryDto &&
          other.matchId == matchId &&
          other.seat == seat &&
          other.mode == mode &&
          other.opponentHandle == opponentHandle &&
          other.startedAt.toUtc() == startedAt.toUtc());

  @override
  int get hashCode =>
      Object.hash(matchId, seat, mode, opponentHandle, startedAt.toUtc());
}

/// Response returning the signed-in player's active match, if any.
@immutable
class const ActiveMatchResponse({final ActiveMatchSummaryDto? match}) {
  /// Decodes an [ActiveMatchResponse] from JSON.
  factory ActiveMatchResponse.fromJson(Map<String, Object?> json) =>
      ActiveMatchResponse(
        match: json['match'] == null
            ? null
            : ActiveMatchSummaryDto.fromJson(
                Map<String, Object?>.from(json['match']! as Map),
              ),
      );

  /// Encodes this response to JSON.
  Map<String, Object?> toJson() => {
    if (match != null) 'match': match!.toJson(),
  };
}

/// Lists active matches that allow spectators.
const listLiveMatches = Endpoint<EmptyPayload, LiveMatchListResponse>.get(
  '/api/v1/matches/live',
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _encodeEmpty,
  decodeResponse: LiveMatchListResponse.fromJson,
  encodeResponse: _encodeLiveMatchList,
);

/// Fetches the signed-in player's most recent active match, if any.
const getMyActiveMatch = Endpoint<EmptyPayload, ActiveMatchResponse>.get(
  '/api/v1/matches/active',
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _encodeEmpty,
  decodeResponse: ActiveMatchResponse.fromJson,
  encodeResponse: _encodeActiveMatch,
);

/// Lists recent completed replays for the signed-in player.
const listReplays = Endpoint<EmptyPayload, ReplayListResponse>.get(
  '/api/v1/replays',
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _encodeEmpty,
  decodeResponse: ReplayListResponse.fromJson,
  encodeResponse: _encodeReplayList,
);

/// Lists how the finished matches of the signed-in player ended for them.
const listMatchResults = Endpoint<EmptyPayload, MatchResultsResponse>.get(
  '/api/v1/matches/results',
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _encodeEmpty,
  decodeResponse: MatchResultsResponse.fromJson,
  encodeResponse: _encodeMatchResults,
);

/// Fetches a full deterministic replay record for a finished match.
const getReplay = Endpoint<GetReplayRequest, MatchReplayResponse>.post(
  '/api/v1/replays/get',
  decodeRequest: GetReplayRequest.fromJson,
  encodeRequest: _encodeGetReplay,
  decodeResponse: MatchReplayResponse.fromJson,
  encodeResponse: _encodeMatchReplay,
);

/// Sets a checkpoint in a match of the signed-in player. Nobody else gets to
/// know about it.
const setCheckpoint = Endpoint<SetCheckpointRequest, EmptyPayload>.post(
  '/api/v1/matches/checkpoints',
  decodeRequest: SetCheckpointRequest.fromJson,
  encodeRequest: _encodeSetCheckpoint,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

/// Ends a match of the signed-in player from outside its table: the opponent
/// wins. One that is over already stays as it is, and that is no error.
const giveUpMatch = Endpoint<GiveUpMatchRequest, EmptyPayload>.post(
  '/api/v1/matches/give-up',
  decodeRequest: GiveUpMatchRequest.fromJson,
  encodeRequest: _encodeGiveUpMatch,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

/// Gives the server a picture of the player for a match.
const setMatchPicture = Endpoint<SetMatchPictureRequest, EmptyPayload>.post(
  '/api/v1/matches/pictures',
  decodeRequest: SetMatchPictureRequest.fromJson,
  encodeRequest: _encodeSetMatchPicture,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

/// Fetches a picture of a player at a table.
const getMatchPicture =
    Endpoint<GetMatchPictureRequest, MatchPictureResponse>.post(
      '/api/v1/matches/pictures/get',
      decodeRequest: GetMatchPictureRequest.fromJson,
      encodeRequest: _encodeGetMatchPicture,
      decodeResponse: MatchPictureResponse.fromJson,
      encodeResponse: _encodeMatchPicture,
    );

/// Builds the match WebSocket path for [matchId].
///
/// A match that somebody shares from their device ([isSharedMatchId]) has its
/// own.
String matchWebSocketPath(String matchId) => isSharedMatchId(matchId)
    ? '/api/v1/shared-matches/$matchId/ws'
    : '/api/v1/matches/$matchId/ws';

RuleErrorCode _ruleErrorCode(String name) =>
    RuleErrorCode.values.asNameMap()[name] ??
    (throw ArgumentError.value(name, 'code', 'Unknown RuleErrorCode.'));

Map<String, Object?> _encodeEmpty(EmptyPayload v) => v.toJson();
Map<String, Object?> _encodeLiveMatchList(LiveMatchListResponse v) =>
    v.toJson();
Map<String, Object?> _encodeActiveMatch(ActiveMatchResponse v) => v.toJson();
Map<String, Object?> _encodeMatchResults(MatchResultsResponse v) => v.toJson();
Map<String, Object?> _encodeReplayList(ReplayListResponse v) => v.toJson();
Map<String, Object?> _encodeGiveUpMatch(GiveUpMatchRequest v) => v.toJson();
Map<String, Object?> _encodeSetCheckpoint(SetCheckpointRequest v) => v.toJson();
Map<String, Object?> _encodeSetMatchPicture(SetMatchPictureRequest v) =>
    v.toJson();
Map<String, Object?> _encodeGetMatchPicture(GetMatchPictureRequest v) =>
    v.toJson();
Map<String, Object?> _encodeMatchPicture(MatchPictureResponse v) => v.toJson();
Map<String, Object?> _encodeGetReplay(GetReplayRequest v) => v.toJson();
Map<String, Object?> _encodeMatchReplay(MatchReplayResponse v) => v.toJson();
