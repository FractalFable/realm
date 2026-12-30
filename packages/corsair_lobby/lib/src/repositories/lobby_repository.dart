import 'dart:async';
import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart'
    hide
        cancelMatchmaking,
        createRoom,
        enqueueMatchmaking,
        getLeaderboard,
        getMatchmakingStatus,
        getMyActiveMatch,
        getReplay,
        joinRoom,
        leaveRoom,
        listLiveMatches,
        listOnlinePlayers,
        listReplays,
        listRooms;
import 'package:corsair_protocol/corsair_protocol.dart' as protocol;
import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';

/// WebSocket path used for server-pushed lobby refresh hints.
const String lobbyLiveUpdatesPath = '/api/v1/ws';

/// Data gateway for multiplayer rooms, matchmaking queues, and match replays.
abstract interface class LobbyRepository {
  /// Lists open public rooms and active spectatable rooms.
  Future<ApiResult<List<RoomSummaryDto>>> listRooms();

  /// Creates a new public or private multiplayer room.
  Future<ApiResult<RoomSummaryDto>> createRoom(CreateRoomRequest request);

  /// Joins a waiting room by its short code and starts the match.
  Future<ApiResult<RoomSummaryDto>> joinRoom(JoinRoomRequest request);

  /// Leaves or closes a waiting room by [roomId].
  Future<ApiResult<EmptyPayload>> leaveRoom(String roomId);

  /// Enqueues the player into Casual or Ranked matchmaking.
  Future<ApiResult<MatchmakingStatusDto>> enqueue(
    EnqueueMatchmakingRequest request,
  );

  /// Cancels the player's active matchmaking queue ticket.
  Future<ApiResult<MatchmakingStatusDto>> cancelQueue();

  /// Checks the player's current matchmaking status.
  Future<ApiResult<MatchmakingStatusDto>> getQueueStatus();

  /// Lists recent completed replays for the signed-in player.
  Future<ApiResult<List<ReplaySummaryDto>>> listReplays();

  /// Fetches the full deterministic replay payload for [matchId].
  Future<ApiResult<MatchReplayResponse>> getReplay(String matchId);

  /// Fetches top players ordered by rating for [mode].
  Future<ApiResult<LeaderboardResponse>> getLeaderboard({
    QueueMode mode = .ranked,
    int limit = 25,
  });

  /// Lists active matches open to spectators.
  Future<ApiResult<List<LiveMatchSummaryDto>>> listLiveMatches();

  /// Fetches the signed-in player's active match for rejoin prompts, if any.
  Future<ApiResult<ActiveMatchSummaryDto?>> getMyActiveMatch();

  /// Ends the player's own match [matchId], which the opponent then wins.
  Future<ApiResult<EmptyPayload>> giveUpMatch(String matchId);

  /// Lists who has the app open, among them the player.
  Future<ApiResult<List<OnlinePlayerDto>>> listOnlinePlayers();

  /// Tells others where in the app the player is, for as long as they are
  /// connected.
  void sayPlace(PlayerPlace place);

  /// Emits live hints from `/api/v1/ws` so clients know when to refetch rooms
  /// or matchmaking status.
  Stream<LiveSignal> liveSignals();
}

/// Live HTTP + WebSocket implementation backed by `corsair_protocol` endpoints.
final class const ApiLobbyRepository({
  required final ApiClient api,
  final LiveConnection? live,
}) implements LobbyRepository {
  @override
  Future<ApiResult<List<RoomSummaryDto>>> listRooms() async => (await api.call(
    protocol.listRooms,
    const EmptyPayload(),
  )).map((response) => response.rooms);

  @override
  Future<ApiResult<RoomSummaryDto>> createRoom(CreateRoomRequest request) =>
      api.call(protocol.createRoom, request);

  @override
  Future<ApiResult<RoomSummaryDto>> joinRoom(JoinRoomRequest request) =>
      api.call(protocol.joinRoom, request);

  @override
  Future<ApiResult<EmptyPayload>> leaveRoom(String roomId) =>
      api.call(protocol.leaveRoom, LeaveRoomRequest(roomId: roomId));

  @override
  Future<ApiResult<MatchmakingStatusDto>> enqueue(
    EnqueueMatchmakingRequest request,
  ) => api.call(protocol.enqueueMatchmaking, request);

  @override
  Future<ApiResult<MatchmakingStatusDto>> cancelQueue() =>
      api.call(protocol.cancelMatchmaking, const EmptyPayload());

  @override
  Future<ApiResult<MatchmakingStatusDto>> getQueueStatus() =>
      api.call(protocol.getMatchmakingStatus, const EmptyPayload());

  @override
  Future<ApiResult<List<ReplaySummaryDto>>> listReplays() async =>
      (await api.call(
        protocol.listReplays,
        const EmptyPayload(),
      )).map((response) => response.replays);

  @override
  Future<ApiResult<MatchReplayResponse>> getReplay(String matchId) =>
      api.call(protocol.getReplay, GetReplayRequest(matchId: matchId));

  @override
  Future<ApiResult<LeaderboardResponse>> getLeaderboard({
    QueueMode mode = .ranked,
    int limit = 25,
  }) => api.call(
    protocol.getLeaderboard,
    GetLeaderboardRequest(mode: mode, limit: limit),
  );

  @override
  Future<ApiResult<List<LiveMatchSummaryDto>>> listLiveMatches() async =>
      (await api.call(
        protocol.listLiveMatches,
        const EmptyPayload(),
      )).map((response) => response.matches);

  @override
  Future<ApiResult<ActiveMatchSummaryDto?>> getMyActiveMatch() async =>
      (await api.call(
        protocol.getMyActiveMatch,
        const EmptyPayload(),
      )).map((response) => response.match);

  @override
  Future<ApiResult<EmptyPayload>> giveUpMatch(String matchId) =>
      api.call(protocol.giveUpMatch, GiveUpMatchRequest(matchId: matchId));

  @override
  Future<ApiResult<List<OnlinePlayerDto>>> listOnlinePlayers() async =>
      (await api.call(
        protocol.listOnlinePlayers,
        const EmptyPayload(),
      )).map((response) => response.players);

  @override
  void sayPlace(PlayerPlace place) =>
      live?.say(jsonEncode(PlayerPlaceMessage(place).toJson()));

  @override
  Stream<LiveSignal> liveSignals() =>
      (live ?? LiveConnection(config: api.config, path: lobbyLiveUpdatesPath))
          .signals;
}

/// In-memory [LobbyRepository] for offline previews and deterministic tests.
class FakeLobbyRepository implements LobbyRepository {
  /// Creates a [FakeLobbyRepository] initialized with optional in-memory state.
  FakeLobbyRepository({
    List<RoomSummaryDto> rooms = const [],
    this.queueStatus = const MatchmakingStatusDto(inQueue: false),
    List<ReplaySummaryDto> replays = const [],
    Map<String, MatchReplayResponse> replayPayloads = const {},
    List<LiveMatchSummaryDto> liveMatches = const [],
    this.activeMatch,
    this.onlinePlayers = const [],
    Map<QueueMode, List<LeaderboardEntryDto>> leaderboards = const {},
    this.currentHandle = 'Navigator',
    this.autoMatchOnEnqueue = false,
    DateTime Function()? clock,
  }) : _rooms = List<RoomSummaryDto>.of(rooms),
       _replays = List<ReplaySummaryDto>.of(replays),
       _replayPayloads = Map<String, MatchReplayResponse>.of(replayPayloads),
       _liveMatches = List<LiveMatchSummaryDto>.of(liveMatches),
       _leaderboards = {
         for (final entry in leaderboards.entries)
           entry.key: List<LeaderboardEntryDto>.of(entry.value),
       },
       _clock = clock ?? DateTime.now;

  /// Creates a pre-seeded [FakeLobbyRepository] with sample rooms and replays
  /// for offline UI previews, with the starter decks of [catalog] or else the
  /// built-in ones.
  factory FakeLobbyRepository.preview({
    DateTime Function()? clock,
    CardCatalog? catalog,
  }) {
    final p1Deck =
        catalog?.starterDecks.firstOrNull?.deck ?? buildStarterDeck(.red);
    final now = (clock ?? DateTime.now)().toUtc();
    final sampleSummary = ReplaySummaryDto(
      matchId: 'match-preview-1',
      p1Handle: 'Captain',
      p2Handle: 'Quartermaster',
      winnerSeat: .p1,
      endReason: .zeroLifeDamage,
      actionCount: 18,
      startedAt: now.subtract(const Duration(minutes: 25)),
      endedAt: now.subtract(const Duration(minutes: 12)),
    );
    final sampleReplay = MatchReplayResponse(
      summary: sampleSummary,
      record: ReplayRecord(
        matchId: sampleSummary.matchId,
        packVersion: catalog?.manifest.version ?? starterPackVersion,
        seed: 4242,
        p1Deck: p1Deck,
        p2Deck:
            catalog?.opponentDeck(against: p1Deck) ?? buildStarterDeck(.blue),
        actions: const [
          ReplayActionEntry(
            seq: 1,
            actor: .p1,
            action: ChooseTurnOrderAction(goFirst: true),
          ),
          ReplayActionEntry(seq: 2, actor: .p2, action: ConcedeAction()),
        ],
      ),
    );
    return FakeLobbyRepository(
      clock: clock,
      currentHandle: 'Captain',
      rooms: [
        RoomSummaryDto(
          id: 'room-preview-1',
          code: 'HARBOR',
          title: 'Open Sea Skirmish',
          visibility: .publicRoom,
          status: .waiting,
          hostHandle: 'FirstMate',
          allowSpectators: true,
          allowCoach: true,
          createdAt: now.subtract(const Duration(minutes: 4)),
        ),
        RoomSummaryDto(
          id: 'room-preview-2',
          code: 'REEF88',
          title: 'Ranked Practice Arena',
          visibility: .publicRoom,
          status: .active,
          hostHandle: 'Lookout',
          guestHandle: 'Helmsman',
          allowSpectators: true,
          allowCoach: true,
          matchId: 'match-live-2',
          createdAt: now.subtract(const Duration(minutes: 9)),
        ),
      ],
      replays: [sampleSummary],
      replayPayloads: {sampleSummary.matchId: sampleReplay},
      liveMatches: [
        LiveMatchSummaryDto(
          matchId: 'match-live-2',
          mode: 'ranked',
          p1Handle: 'Lookout',
          p2Handle: 'Helmsman',
          actionCount: 12,
          startedAt: now.subtract(const Duration(minutes: 9)),
        ),
      ],
      onlinePlayers: const [
        OnlinePlayerDto(
          accountId: 'acct-preview-1',
          handle: 'Captain',
          place: .lobby,
          isYou: true,
        ),
        OnlinePlayerDto(
          accountId: 'acct-preview-3',
          handle: 'Helmsman',
          place: .table,
          opponentHandle: 'Lookout',
        ),
        OnlinePlayerDto(
          accountId: 'acct-preview-2',
          handle: 'Lookout',
          place: .table,
          opponentHandle: 'Helmsman',
        ),
        OnlinePlayerDto(
          accountId: 'acct-preview-5',
          handle: 'Quartermaster',
          place: .voyage,
        ),
      ],
      leaderboards: const {
        .ranked: [
          LeaderboardEntryDto(
            rank: 1,
            accountId: 'acct-preview-1',
            handle: 'Captain',
            avatarSeed: 1,
            mmr: 1540,
            wins: 12,
            losses: 4,
          ),
          LeaderboardEntryDto(
            rank: 2,
            accountId: 'acct-preview-2',
            handle: 'Lookout',
            avatarSeed: 2,
            mmr: 1480,
            wins: 9,
            losses: 5,
          ),
          LeaderboardEntryDto(
            rank: 3,
            accountId: 'acct-preview-3',
            handle: 'Helmsman',
            avatarSeed: 3,
            mmr: 1425,
            wins: 7,
            losses: 6,
          ),
        ],
        .casual: [
          LeaderboardEntryDto(
            rank: 1,
            accountId: 'acct-preview-4',
            handle: 'FirstMate',
            avatarSeed: 4,
            mmr: 1280,
            wins: 6,
            losses: 3,
          ),
          LeaderboardEntryDto(
            rank: 2,
            accountId: 'acct-preview-5',
            handle: 'Quartermaster',
            avatarSeed: 5,
            mmr: 1210,
            wins: 4,
            losses: 4,
          ),
        ],
      },
    );
  }

  /// Display handle assigned to rooms created or joined through this fake.
  final String currentHandle;

  /// Current matchmaking status held in memory.
  MatchmakingStatusDto queueStatus;

  /// Current active match returned by [getMyActiveMatch].
  ActiveMatchSummaryDto? activeMatch;

  /// Who is online, as [listOnlinePlayers] says.
  List<OnlinePlayerDto> onlinePlayers;

  /// Optional error returned by [listOnlinePlayers].
  ApiError? listOnlinePlayersError;

  /// Everything that [sayPlace] was called with.
  final List<PlayerPlace> saidPlaces = [];

  /// When `true`, [enqueue] immediately produces a matched `matchedMatchId`.
  bool autoMatchOnEnqueue;

  /// Optional error returned by [listRooms].
  ApiError? listRoomsError;

  /// Optional error returned by [createRoom].
  ApiError? createRoomError;

  /// Optional error returned by [joinRoom].
  ApiError? joinRoomError;

  /// Optional error returned by [leaveRoom].
  ApiError? leaveRoomError;

  /// Optional error returned by [enqueue].
  ApiError? enqueueError;

  /// Optional error returned by [cancelQueue].
  ApiError? cancelQueueError;

  /// Optional error returned by [getQueueStatus].
  ApiError? getQueueStatusError;

  /// Optional error returned by [listReplays].
  ApiError? listReplaysError;

  /// Optional error returned by [getReplay].
  ApiError? getReplayError;

  /// Optional error returned by [getLeaderboard].
  ApiError? getLeaderboardError;

  /// Optional error returned by [listLiveMatches].
  ApiError? listLiveMatchesError;

  /// Optional error returned by [getMyActiveMatch].
  ApiError? getMyActiveMatchError;

  /// Number of times [listRooms] was called.
  int listRoomsCalls = 0;

  /// Number of times [getQueueStatus] was called.
  int getQueueStatusCalls = 0;

  /// Number of times [listReplays] was called.
  int listReplaysCalls = 0;

  /// Number of times [getLeaderboard] was called.
  int getLeaderboardCalls = 0;

  /// Number of times [listLiveMatches] was called.
  int listLiveMatchesCalls = 0;

  /// Optional error returned by [giveUpMatch].
  ApiError? giveUpMatchError;

  /// The matches that [giveUpMatch] was called for.
  final List<String> givenUpMatchIds = [];

  /// Number of times [getMyActiveMatch] was called.
  int getMyActiveMatchCalls = 0;

  final List<RoomSummaryDto> _rooms;
  final List<ReplaySummaryDto> _replays;
  final Map<String, MatchReplayResponse> _replayPayloads;
  final List<LiveMatchSummaryDto> _liveMatches;
  final Map<QueueMode, List<LeaderboardEntryDto>> _leaderboards;
  final DateTime Function() _clock;
  final StreamController<LiveSignal> _signals = StreamController.broadcast();
  int _counter = 0;

  /// Current rooms held in memory.
  List<RoomSummaryDto> get rooms => List.unmodifiable(_rooms);

  /// Current replay summaries held in memory.
  List<ReplaySummaryDto> get replays => List.unmodifiable(_replays);

  /// Whether at least one listener is subscribed to [liveSignals].
  bool get hasLiveListener => _signals.hasListener;

  /// Replaces the in-memory rooms list for tests.
  void setRooms(List<RoomSummaryDto> rooms) {
    _rooms
      ..clear()
      ..addAll(rooms);
  }

  /// Replaces the in-memory replay list for tests.
  void setReplays(List<ReplaySummaryDto> replays) {
    _replays
      ..clear()
      ..addAll(replays);
  }

  /// Replaces the in-memory live spectatable matches list for tests.
  void setLiveMatches(List<LiveMatchSummaryDto> matches) {
    _liveMatches
      ..clear()
      ..addAll(matches);
  }

  /// Replaces the in-memory leaderboard entries for [mode] in tests.
  void setLeaderboard(QueueMode mode, List<LeaderboardEntryDto> entries) {
    _leaderboards[mode] = List<LeaderboardEntryDto>.of(entries);
  }

  /// Registers a full [MatchReplayResponse] payload for [getReplay].
  void putReplay(MatchReplayResponse replay) {
    _replayPayloads[replay.summary.matchId] = replay;
  }

  /// Emits a raw [LiveSignal] to subscribers.
  void emitSignal(LiveSignal signal) {
    if (!_signals.isClosed) {
      _signals.add(signal);
    }
  }

  /// Emits a [LiveReceived] event with [type] (e.g.
  /// [CorsairLiveEvents.roomsChanged]).
  void emitLiveEvent(String type) {
    emitSignal(
      LiveReceived(
        LiveEvent(
          type: type,
          eventId: 'evt-${++_counter}',
          occurredAt: _clock().toUtc(),
        ),
      ),
    );
  }

  /// Closes the fake live signal stream.
  Future<void> dispose() => _signals.close();

  @override
  Future<ApiResult<List<OnlinePlayerDto>>> listOnlinePlayers() async =>
      switch (listOnlinePlayersError) {
        final error? => Err(error),
        null => Ok(List.unmodifiable(onlinePlayers)),
      };

  @override
  void sayPlace(PlayerPlace place) => saidPlaces.add(place);

  @override
  Future<ApiResult<List<RoomSummaryDto>>> listRooms() async {
    listRoomsCalls++;
    if (listRoomsError case final error?) {
      return Err(error);
    }
    return Ok(List<RoomSummaryDto>.unmodifiable(_rooms));
  }

  @override
  Future<ApiResult<RoomSummaryDto>> createRoom(
    CreateRoomRequest request,
  ) async {
    if (createRoomError case final error?) {
      return Err(error);
    }
    final index = ++_counter;
    final code = 'CR${index.toString().padLeft(4, '0')}';
    final room = RoomSummaryDto(
      id: 'room-$index',
      code: code,
      title: request.title,
      visibility: request.visibility,
      status: .waiting,
      hostHandle: currentHandle,
      allowSpectators: request.allowSpectators,
      allowCoach: request.allowCoach,
      createdAt: _clock().toUtc(),
      isHost: true,
    );
    _rooms.insert(0, room);
    return Ok(room);
  }

  @override
  Future<ApiResult<RoomSummaryDto>> joinRoom(JoinRoomRequest request) async {
    if (joinRoomError case final error?) {
      return Err(error);
    }
    final normalizedCode = request.code.trim().toUpperCase();
    final idx = _rooms.indexWhere(
      (room) => room.code.toUpperCase() == normalizedCode,
    );
    if (idx < 0) {
      return Err(
        ApiError(
          code: .notFound,
          message: 'No waiting room found for code $normalizedCode.',
        ),
      );
    }
    final existing = _rooms[idx];
    if (existing.status != .waiting) {
      return Err(
        ApiError(
          code: .conflict,
          message: 'Room $normalizedCode is no longer waiting for a player.',
        ),
      );
    }
    final updated = RoomSummaryDto(
      id: existing.id,
      code: existing.code,
      title: existing.title,
      visibility: existing.visibility,
      status: .active,
      hostHandle: existing.hostHandle,
      guestHandle: currentHandle,
      allowSpectators: existing.allowSpectators,
      allowCoach: existing.allowCoach,
      matchId: existing.matchId ?? 'match-${existing.id}',
      createdAt: existing.createdAt,
      isHost: existing.isHost,
    );
    _rooms[idx] = updated;
    return Ok(updated);
  }

  @override
  Future<ApiResult<EmptyPayload>> leaveRoom(String roomId) async {
    if (leaveRoomError case final error?) {
      return Err(error);
    }
    final idx = _rooms.indexWhere((room) => room.id == roomId);
    if (idx < 0) {
      return Err(ApiError(code: .notFound, message: 'Room not found.'));
    }
    _rooms.removeAt(idx);
    return const Ok(EmptyPayload());
  }

  @override
  Future<ApiResult<MatchmakingStatusDto>> enqueue(
    EnqueueMatchmakingRequest request,
  ) async {
    if (enqueueError case final error?) {
      return Err(error);
    }
    if (autoMatchOnEnqueue) {
      queueStatus = MatchmakingStatusDto(
        inQueue: false,
        mode: request.mode,
        matchedMatchId: 'match-queue-${++_counter}',
      );
    } else {
      queueStatus = MatchmakingStatusDto(
        inQueue: true,
        mode: request.mode,
        queuedAt: _clock().toUtc(),
      );
    }
    return Ok(queueStatus);
  }

  @override
  Future<ApiResult<MatchmakingStatusDto>> cancelQueue() async {
    if (cancelQueueError case final error?) {
      return Err(error);
    }
    queueStatus = const MatchmakingStatusDto(inQueue: false);
    return Ok(queueStatus);
  }

  @override
  Future<ApiResult<MatchmakingStatusDto>> getQueueStatus() async {
    getQueueStatusCalls++;
    if (getQueueStatusError case final error?) {
      return Err(error);
    }
    return Ok(queueStatus);
  }

  @override
  Future<ApiResult<List<ReplaySummaryDto>>> listReplays() async {
    listReplaysCalls++;
    if (listReplaysError case final error?) {
      return Err(error);
    }
    return Ok(List<ReplaySummaryDto>.unmodifiable(_replays));
  }

  @override
  Future<ApiResult<MatchReplayResponse>> getReplay(String matchId) async {
    if (getReplayError case final error?) {
      return Err(error);
    }
    final replay = _replayPayloads[matchId];
    if (replay == null) {
      return Err(ApiError(code: .notFound, message: 'Replay not found.'));
    }
    return Ok(replay);
  }

  @override
  Future<ApiResult<LeaderboardResponse>> getLeaderboard({
    QueueMode mode = .ranked,
    int limit = 25,
  }) async {
    getLeaderboardCalls++;
    if (getLeaderboardError case final error?) {
      return Err(error);
    }
    final clamped = limit.clamp(1, 100);
    final entries = _leaderboards[mode] ?? const <LeaderboardEntryDto>[];
    return Ok(
      LeaderboardResponse(mode: mode, entries: entries.take(clamped).toList()),
    );
  }

  @override
  Future<ApiResult<List<LiveMatchSummaryDto>>> listLiveMatches() async {
    listLiveMatchesCalls++;
    if (listLiveMatchesError case final error?) {
      return Err(error);
    }
    return Ok(List<LiveMatchSummaryDto>.unmodifiable(_liveMatches));
  }

  @override
  Future<ApiResult<ActiveMatchSummaryDto?>> getMyActiveMatch() async {
    getMyActiveMatchCalls++;
    if (getMyActiveMatchError case final error?) {
      return Err(error);
    }
    return Ok(activeMatch);
  }

  @override
  Future<ApiResult<EmptyPayload>> giveUpMatch(String matchId) async {
    givenUpMatchIds.add(matchId);
    if (giveUpMatchError case final error?) {
      return Err(error);
    }
    if (activeMatch?.matchId == matchId) {
      activeMatch = null;
    }
    return const Ok(EmptyPayload());
  }

  @override
  Stream<LiveSignal> liveSignals() => _signals.stream;
}
