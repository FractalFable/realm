import 'package:meta/meta.dart';
import 'package:realm_protocol/realm_protocol.dart';

/// Visibility of a multiplayer game room.
enum RoomVisibility {
  publicRoom,
  privateRoom;

  /// Parses a [RoomVisibility] from its wire [name].
  static RoomVisibility fromName(String name) =>
      values.asNameMap()[name] ??
      (throw ArgumentError.value(
        name,
        'visibility',
        'Unknown RoomVisibility.',
      ));
}

/// Current lifecycle status of a room.
enum RoomStatus {
  waiting,
  active,
  finished;

  /// Parses a [RoomStatus] from its wire [name].
  static RoomStatus fromName(String name) =>
      values.asNameMap()[name] ??
      (throw ArgumentError.value(name, 'status', 'Unknown RoomStatus.'));
}

/// Matchmaking queue category.
enum QueueMode {
  casual,
  ranked;

  /// Parses a [QueueMode] from its wire [name].
  static QueueMode fromName(String name) =>
      values.asNameMap()[name] ??
      (throw ArgumentError.value(name, 'mode', 'Unknown QueueMode.'));
}

/// Summary of an open or active multiplayer room.
@immutable
class const RoomSummaryDto({
  required final String id,
  required final String code,
  required final String title,
  required final RoomVisibility visibility,
  required final RoomStatus status,
  required final String hostHandle,
  required final bool allowSpectators,
  required final DateTime createdAt,
  final String? guestHandle,
  final String? matchId,

  /// Whether whoever asked has opened it.
  final bool isHost = false,

  /// Whether both players may ask the bot for advice. A server that does not say
  /// so has no coach.
  final bool allowCoach = false,

  /// The ID of the format that both decks have to fit, or `null` if every deck
  /// is allowed or the server does not say.
  final String? formatId,
}) {
  /// Decodes a [RoomSummaryDto] from JSON.
  factory RoomSummaryDto.fromJson(Map<String, Object?> json) => RoomSummaryDto(
    id: json['id']! as String,
    code: json['code']! as String,
    title: json['title']! as String,
    visibility: RoomVisibility.fromName(json['visibility']! as String),
    status: RoomStatus.fromName(json['status']! as String),
    hostHandle: json['hostHandle']! as String,
    guestHandle: json['guestHandle'] as String?,
    allowSpectators: json['allowSpectators']! as bool,
    matchId: json['matchId'] as String?,
    isHost: (json['isHost'] as bool?) ?? false,
    allowCoach: (json['allowCoach'] as bool?) ?? false,
    formatId: json['formatId'] as String?,
    createdAt: DateTime.parse(json['createdAt']! as String).toUtc(),
  );

  /// Encodes this room summary to JSON.
  Map<String, Object?> toJson() => {
    'id': id,
    'code': code,
    'title': title,
    'visibility': visibility.name,
    'status': status.name,
    'hostHandle': hostHandle,
    if (guestHandle != null) 'guestHandle': guestHandle,
    'allowSpectators': allowSpectators,
    if (matchId != null) 'matchId': matchId,
    'isHost': isHost,
    'allowCoach': allowCoach,
    'formatId': ?formatId,
    'createdAt': createdAt.toUtc().toIso8601String(),
  };
}

/// Response listing public lobby rooms and any rooms the player joined.
@immutable
class RoomListResponse {
  /// Creates a [RoomListResponse].
  RoomListResponse({required List<RoomSummaryDto> rooms})
    : rooms = List.unmodifiable(rooms);

  /// Decodes a [RoomListResponse] from JSON.
  factory RoomListResponse.fromJson(Map<String, Object?> json) =>
      RoomListResponse(
        rooms: [
          for (final raw in json['rooms']! as List<Object?>)
            RoomSummaryDto.fromJson(Map<String, Object?>.from(raw! as Map)),
        ],
      );

  /// Available rooms.
  final List<RoomSummaryDto> rooms;

  /// Encodes this response to JSON.
  Map<String, Object?> toJson() => {
    'rooms': [for (final r in rooms) r.toJson()],
  };
}

/// Request to create a public or private game room.
@immutable
class const CreateRoomRequest({
  required final String title,
  required final RoomVisibility visibility,
  required final String deckId,
  final bool allowSpectators = true,

  /// Whether both players may ask the bot for advice.
  final bool allowCoach = true,

  /// The ID of the format that both decks have to fit, or `null` for the usual
  /// one, which is also what apps get that do not know of formats.
  final String? formatId,
}) {
  /// Decodes a [CreateRoomRequest] from JSON.
  factory CreateRoomRequest.fromJson(Map<String, Object?> json) =>
      CreateRoomRequest(
        title: json['title']! as String,
        visibility: RoomVisibility.fromName(json['visibility']! as String),
        deckId: json['deckId']! as String,
        allowSpectators: (json['allowSpectators'] as bool?) ?? true,
        allowCoach: (json['allowCoach'] as bool?) ?? true,
        formatId: json['formatId'] as String?,
      );

  /// Encodes this request to JSON.
  Map<String, Object?> toJson() => {
    'title': title,
    'visibility': visibility.name,
    'deckId': deckId,
    'allowSpectators': allowSpectators,
    'allowCoach': allowCoach,
    'formatId': ?formatId,
  };
}

/// Request to join a waiting room by its short code and start the match.
@immutable
class const JoinRoomRequest({
  required final String code,
  required final String deckId,
}) {
  /// Decodes a [JoinRoomRequest] from JSON.
  factory JoinRoomRequest.fromJson(Map<String, Object?> json) =>
      JoinRoomRequest(
        code: (json['code']! as String).trim().toUpperCase(),
        deckId: json['deckId']! as String,
      );

  /// Encodes this request to JSON.
  Map<String, Object?> toJson() => {'code': code, 'deckId': deckId};
}

/// Request to close or leave a waiting room.
@immutable
class const LeaveRoomRequest({required final String roomId}) {
  /// Decodes a [LeaveRoomRequest] from JSON.
  factory LeaveRoomRequest.fromJson(Map<String, Object?> json) =>
      LeaveRoomRequest(roomId: json['roomId']! as String);

  /// Encodes this request to JSON.
  Map<String, Object?> toJson() => {'roomId': roomId};
}

/// Request to enter the matchmaking queue.
@immutable
class const EnqueueMatchmakingRequest({
  required final QueueMode mode,
  required final String deckId,
}) {
  /// Decodes an [EnqueueMatchmakingRequest] from JSON.
  factory EnqueueMatchmakingRequest.fromJson(Map<String, Object?> json) =>
      EnqueueMatchmakingRequest(
        mode: QueueMode.fromName(json['mode']! as String),
        deckId: json['deckId']! as String,
      );

  /// Encodes this request to JSON.
  Map<String, Object?> toJson() => {'mode': mode.name, 'deckId': deckId};
}

/// Current matchmaking ticket or matched game ID for the signed-in player.
@immutable
class const MatchmakingStatusDto({
  required final bool inQueue,
  final QueueMode? mode,
  final String? matchedMatchId,
  final DateTime? queuedAt,
}) {
  /// Decodes a [MatchmakingStatusDto] from JSON.
  factory MatchmakingStatusDto.fromJson(Map<String, Object?> json) =>
      MatchmakingStatusDto(
        inQueue: json['inQueue']! as bool,
        mode: json['mode'] == null
            ? null
            : QueueMode.fromName(json['mode']! as String),
        matchedMatchId: json['matchedMatchId'] as String?,
        queuedAt: json['queuedAt'] == null
            ? null
            : DateTime.parse(json['queuedAt']! as String).toUtc(),
      );

  /// Encodes this status to JSON.
  Map<String, Object?> toJson() => {
    'inQueue': inQueue,
    if (mode != null) 'mode': mode!.name,
    if (matchedMatchId != null) 'matchedMatchId': matchedMatchId,
    if (queuedAt != null) 'queuedAt': queuedAt!.toUtc().toIso8601String(),
  };
}

/// Lists open public rooms and active spectatable rooms.
const listRooms = Endpoint<EmptyPayload, RoomListResponse>.get(
  '/api/v1/rooms',
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _encodeEmpty,
  decodeResponse: RoomListResponse.fromJson,
  encodeResponse: _encodeRoomList,
);

/// Creates a new public or private room.
const createRoom = Endpoint<CreateRoomRequest, RoomSummaryDto>.post(
  '/api/v1/rooms',
  decodeRequest: CreateRoomRequest.fromJson,
  encodeRequest: _encodeCreateRoom,
  decodeResponse: RoomSummaryDto.fromJson,
  encodeResponse: _encodeRoom,
);

/// Joins a room by code and launches the live match.
const joinRoom = Endpoint<JoinRoomRequest, RoomSummaryDto>.post(
  '/api/v1/rooms/join',
  decodeRequest: JoinRoomRequest.fromJson,
  encodeRequest: _encodeJoinRoom,
  decodeResponse: RoomSummaryDto.fromJson,
  encodeResponse: _encodeRoom,
);

/// Leaves or cancels a waiting room.
const leaveRoom = Endpoint<LeaveRoomRequest, EmptyPayload>.post(
  '/api/v1/rooms/leave',
  decodeRequest: LeaveRoomRequest.fromJson,
  encodeRequest: _encodeLeaveRoom,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

/// Enqueues the player into Casual or Ranked matchmaking.
const enqueueMatchmaking =
    Endpoint<EnqueueMatchmakingRequest, MatchmakingStatusDto>.post(
      '/api/v1/matchmaking/enqueue',
      decodeRequest: EnqueueMatchmakingRequest.fromJson,
      encodeRequest: _encodeEnqueue,
      decodeResponse: MatchmakingStatusDto.fromJson,
      encodeResponse: _encodeQueueStatus,
    );

/// Cancels an active matchmaking ticket.
const cancelMatchmaking = Endpoint<EmptyPayload, MatchmakingStatusDto>.post(
  '/api/v1/matchmaking/cancel',
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _encodeEmpty,
  decodeResponse: MatchmakingStatusDto.fromJson,
  encodeResponse: _encodeQueueStatus,
);

/// Checks the signed-in player's matchmaking status.
const getMatchmakingStatus = Endpoint<EmptyPayload, MatchmakingStatusDto>.get(
  '/api/v1/matchmaking/status',
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _encodeEmpty,
  decodeResponse: MatchmakingStatusDto.fromJson,
  encodeResponse: _encodeQueueStatus,
);

Map<String, Object?> _encodeEmpty(EmptyPayload v) => v.toJson();
Map<String, Object?> _encodeRoomList(RoomListResponse v) => v.toJson();
Map<String, Object?> _encodeCreateRoom(CreateRoomRequest v) => v.toJson();
Map<String, Object?> _encodeJoinRoom(JoinRoomRequest v) => v.toJson();
Map<String, Object?> _encodeLeaveRoom(LeaveRoomRequest v) => v.toJson();
Map<String, Object?> _encodeRoom(RoomSummaryDto v) => v.toJson();
Map<String, Object?> _encodeEnqueue(EnqueueMatchmakingRequest v) => v.toJson();
Map<String, Object?> _encodeQueueStatus(MatchmakingStatusDto v) => v.toJson();
