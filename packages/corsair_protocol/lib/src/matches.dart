import 'package:corsair_core/corsair_core.dart';
import 'package:meta/meta.dart';
import 'package:realm_protocol/realm_protocol.dart';

/// Live hint event type names published on `/api/v1/ws`.
abstract final class CorsairLiveEvents {
  /// Public room list changed (clients refetch `/api/v1/rooms`).
  static const String roomsChanged = 'corsair.rooms_changed';

  /// Matchmaking pairings changed (clients refetch `/api/v1/matchmaking/status`).
  static const String matchmakingUpdated = 'corsair.matchmaking_updated';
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

/// Request to fetch a complete deterministic replay record by match ID.
@immutable
class const GetReplayRequest({required final String matchId}) {
  /// Decodes a [GetReplayRequest] from JSON.
  factory GetReplayRequest.fromJson(Map<String, Object?> json) =>
      GetReplayRequest(matchId: json['matchId']! as String);

  /// Encodes this request to JSON.
  Map<String, Object?> toJson() => {'matchId': matchId};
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
        ),
        'rejected' => MatchActionRejectedMessage(
          code: _ruleErrorCode(json['code']! as String),
          message: json['message']! as String,
          currentSequence: json['currentSequence']! as int,
        ),
        'presence' => MatchPresenceMessage(
          seat: PlayerSeat.fromName(json['seat']! as String),
          connected: json['connected']! as bool,
          reconnectDeadlineMs: json['reconnectDeadlineMs'] as int?,
        ),
        'pong' => const MatchPongMessage(),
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
}) extends MatchServerMessage {
  @override
  Map<String, Object?> toJson() => {
    'type': 'snapshot',
    'state': state.toJson(),
    'p1Handle': p1Handle,
    'p2Handle': p2Handle,
    'p1Connected': p1Connected,
    'p2Connected': p2Connected,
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
  final int? reconnectDeadlineMs,
}) extends MatchServerMessage {
  @override
  Map<String, Object?> toJson() => {
    'type': 'presence',
    'seat': seat.name,
    'connected': connected,
    if (reconnectDeadlineMs != null) 'reconnectDeadlineMs': reconnectDeadlineMs,
  };
}

/// Keepalive reply from the server.
@immutable
final class const MatchPongMessage() extends MatchServerMessage {
  @override
  Map<String, Object?> toJson() => {'type': 'pong'};
}

/// Lists recent completed replays for the signed-in player.
const listReplays = Endpoint<EmptyPayload, ReplayListResponse>.get(
  '/api/v1/replays',
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _encodeEmpty,
  decodeResponse: ReplayListResponse.fromJson,
  encodeResponse: _encodeReplayList,
);

/// Fetches a full deterministic replay record for a finished match.
const getReplay = Endpoint<GetReplayRequest, MatchReplayResponse>.post(
  '/api/v1/replays/get',
  decodeRequest: GetReplayRequest.fromJson,
  encodeRequest: _encodeGetReplay,
  decodeResponse: MatchReplayResponse.fromJson,
  encodeResponse: _encodeMatchReplay,
);

/// Builds the match WebSocket path for [matchId].
String matchWebSocketPath(String matchId) => '/api/v1/matches/$matchId/ws';

RuleErrorCode _ruleErrorCode(String name) =>
    RuleErrorCode.values.asNameMap()[name] ??
    (throw ArgumentError.value(name, 'code', 'Unknown RuleErrorCode.'));

Map<String, Object?> _encodeEmpty(EmptyPayload v) => v.toJson();
Map<String, Object?> _encodeReplayList(ReplayListResponse v) => v.toJson();
Map<String, Object?> _encodeGetReplay(GetReplayRequest v) => v.toJson();
Map<String, Object?> _encodeMatchReplay(MatchReplayResponse v) => v.toJson();
