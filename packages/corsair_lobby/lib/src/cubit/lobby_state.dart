import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:meta/meta.dart';

const Object _unset = Object();

/// Immutable state union emitted by `LobbyCubit`.
@immutable
sealed class LobbyState {
  const LobbyState();
}

/// Initial loading state before rooms, queue status, and replays arrive.
@immutable
final class LobbyLoading extends LobbyState {
  /// Creates a [LobbyLoading] state.
  const LobbyLoading();

  @override
  bool operator ==(Object other) => other is LobbyLoading;

  @override
  int get hashCode => (LobbyLoading).hashCode;
}

/// Loaded lobby state holding rooms, matchmaking status, replays, and UI flags.
@immutable
final class LobbyReady extends LobbyState {
  /// Creates a [LobbyReady] state.
  LobbyReady({
    required List<RoomSummaryDto> rooms,
    required this.queueStatus,
    required List<ReplaySummaryDto> replays,
    this.selectedDeckId,
    this.busy = false,
    this.errorMessage,
    this.activeMatchId,
  }) : rooms = List.unmodifiable(rooms),
       replays = List.unmodifiable(replays);

  /// Open public rooms and active spectatable rooms.
  final List<RoomSummaryDto> rooms;

  /// Current matchmaking queue ticket or matched game ID.
  final MatchmakingStatusDto queueStatus;

  /// Recent completed match summaries for the replay browser.
  final List<ReplaySummaryDto> replays;

  /// Currently selected valid deck ID used for room/queue actions.
  final String? selectedDeckId;

  /// Whether a lobby mutation or replay fetch is currently in flight.
  final bool busy;

  /// Non-fatal error from the latest lobby action, if any.
  final String? errorMessage;

  /// Match ID ready to be opened automatically (from matchmaking or room join).
  final String? activeMatchId;

  /// Returns a copy of this state with updated fields.
  ///
  /// Passing `null` explicitly for [selectedDeckId], [errorMessage], or
  /// [activeMatchId] clears that field.
  LobbyReady copyWith({
    List<RoomSummaryDto>? rooms,
    MatchmakingStatusDto? queueStatus,
    List<ReplaySummaryDto>? replays,
    Object? selectedDeckId = _unset,
    bool? busy,
    Object? errorMessage = _unset,
    Object? activeMatchId = _unset,
  }) => LobbyReady(
    rooms: rooms ?? this.rooms,
    queueStatus: queueStatus ?? this.queueStatus,
    replays: replays ?? this.replays,
    selectedDeckId: identical(selectedDeckId, _unset)
        ? this.selectedDeckId
        : selectedDeckId as String?,
    busy: busy ?? this.busy,
    errorMessage: identical(errorMessage, _unset)
        ? this.errorMessage
        : errorMessage as String?,
    activeMatchId: identical(activeMatchId, _unset)
        ? this.activeMatchId
        : activeMatchId as String?,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is LobbyReady &&
          _roomsEqual(other.rooms, rooms) &&
          _queueStatusEqual(other.queueStatus, queueStatus) &&
          _replaysEqual(other.replays, replays) &&
          other.selectedDeckId == selectedDeckId &&
          other.busy == busy &&
          other.errorMessage == errorMessage &&
          other.activeMatchId == activeMatchId);

  @override
  int get hashCode => Object.hash(
    Object.hashAll(rooms.map(_roomHash)),
    _queueStatusHash(queueStatus),
    Object.hashAll(replays.map(_replayHash)),
    selectedDeckId,
    busy,
    errorMessage,
    activeMatchId,
  );
}

/// Fatal initial-load failure state with a user-readable [message].
@immutable
final class const LobbyFailure(final String message) extends LobbyState {
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is LobbyFailure && other.message == message);

  @override
  int get hashCode => Object.hash(LobbyFailure, message);
}

bool _roomsEqual(List<RoomSummaryDto> a, List<RoomSummaryDto> b) {
  if (a.length != b.length) {
    return false;
  }
  for (var i = 0; i < a.length; i++) {
    if (!_roomEqual(a[i], b[i])) {
      return false;
    }
  }
  return true;
}

bool _roomEqual(RoomSummaryDto a, RoomSummaryDto b) =>
    a.id == b.id &&
    a.code == b.code &&
    a.title == b.title &&
    a.visibility == b.visibility &&
    a.status == b.status &&
    a.hostHandle == b.hostHandle &&
    a.guestHandle == b.guestHandle &&
    a.allowSpectators == b.allowSpectators &&
    a.matchId == b.matchId &&
    a.createdAt == b.createdAt;

int _roomHash(RoomSummaryDto r) => Object.hash(
  r.id,
  r.code,
  r.title,
  r.visibility,
  r.status,
  r.hostHandle,
  r.guestHandle,
  r.allowSpectators,
  r.matchId,
  r.createdAt,
);

bool _queueStatusEqual(MatchmakingStatusDto a, MatchmakingStatusDto b) =>
    a.inQueue == b.inQueue &&
    a.mode == b.mode &&
    a.matchedMatchId == b.matchedMatchId &&
    a.queuedAt == b.queuedAt;

int _queueStatusHash(MatchmakingStatusDto q) =>
    Object.hash(q.inQueue, q.mode, q.matchedMatchId, q.queuedAt);

bool _replaysEqual(List<ReplaySummaryDto> a, List<ReplaySummaryDto> b) {
  if (a.length != b.length) {
    return false;
  }
  for (var i = 0; i < a.length; i++) {
    if (!_replayEqual(a[i], b[i])) {
      return false;
    }
  }
  return true;
}

bool _replayEqual(ReplaySummaryDto a, ReplaySummaryDto b) =>
    a.matchId == b.matchId &&
    a.p1Handle == b.p1Handle &&
    a.p2Handle == b.p2Handle &&
    a.winnerSeat == b.winnerSeat &&
    a.endReason == b.endReason &&
    a.actionCount == b.actionCount &&
    a.startedAt == b.startedAt &&
    a.endedAt == b.endedAt;

int _replayHash(ReplaySummaryDto r) => Object.hash(
  r.matchId,
  r.p1Handle,
  r.p2Handle,
  r.winnerSeat,
  r.endReason,
  r.actionCount,
  r.startedAt,
  r.endedAt,
);
