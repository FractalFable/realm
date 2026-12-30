import 'dart:async';

import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';

import '../repositories/lobby_repository.dart';
import 'lobby_state.dart';

/// Manages lobby rooms, matchmaking queue, recent replays, and live refresh
/// hints.
class LobbyCubit extends Cubit<LobbyState> {
  /// Creates a [LobbyCubit] backed by a [LobbyRepository].
  LobbyCubit(this._repository, {String? initialDeckId})
    : _selectedDeckId = initialDeckId,
      super(const LobbyLoading());

  final LobbyRepository _repository;
  StreamSubscription<LiveSignal>? _liveSubscription;
  String? _selectedDeckId;

  /// The matches that [clearActiveMatch] was called for. A player who leaves one
  /// is not taken back into it.
  final Set<String> _openedMatchIds = {};
  QueueMode _leaderboardMode = .ranked;
  int _leaderboardSeq = 0;

  int _loadSeq = 0;

  /// The questions about the player's own match, and the newest one that was
  /// answered. An older answer can come later, and must not bring back a match
  /// that is over.
  int _activeMatchSeq = 0;
  int _answeredMatchSeq = 0;

  /// The questions about who is online. Only the answer to the newest counts.
  int _playersSeq = 0;

  /// Loads rooms, matchmaking status, replays, live matches, active match, and
  /// leaderboard, and subscribes to live server refresh hints.
  Future<void> load() async {
    _changedWhileLoading = false;
    _ensureLiveSubscription();

    final loadSeq = ++_loadSeq;
    final prior = state;
    if (prior is LobbyFailure) {
      emit(const LobbyLoading());
    }

    final mode = _leaderboardMode;
    final leaderboardSeq = ++_leaderboardSeq;
    final activeMatchSeq = ++_activeMatchSeq;
    final (
      roomsResult,
      queueResult,
      replaysResult,
      liveResult,
      activeResult,
      leaderboardResult,
    ) = await (
      _repository.listRooms(),
      _repository.getQueueStatus(),
      _repository.listReplays(),
      _repository.listLiveMatches(),
      _repository.getMyActiveMatch(),
      _repository.getLeaderboard(mode: mode),
    ).wait;

    // Somebody can have signed in or out since, and then all of this is old.
    if (isClosed || loadSeq != _loadSeq) {
      return;
    }

    final rooms = roomsResult.valueOrNull;
    final queue = queueResult.valueOrNull;
    final replays = replaysResult.valueOrNull;
    final firstError =
        roomsResult.errorOrNull ??
        queueResult.errorOrNull ??
        replaysResult.errorOrNull;

    if (prior is LobbyReady) {
      final current = _readyOrNull();
      if (current == null) {
        return;
      }
      final nextRooms = rooms ?? current.rooms;
      final nextQueue = queue ?? current.queueStatus;
      final nextReplays = replays ?? current.replays;
      final isLatestLeaderboard = leaderboardSeq == _leaderboardSeq;
      emit(
        current.copyWith(
          rooms: nextRooms,
          queueStatus: nextQueue,
          replays: nextReplays,
          liveMatches: liveResult.valueOrNull ?? current.liveMatches,
          activeMatch: _newestMatch(activeMatchSeq, activeResult, current),
          leaderboard: isLatestLeaderboard
              ? (leaderboardResult.valueOrNull?.entries ?? current.leaderboard)
              : current.leaderboard,
          leaderboardMode: isLatestLeaderboard
              ? (leaderboardResult.valueOrNull?.mode ?? mode)
              : current.leaderboardMode,
          leaderboardLoading:
              !isLatestLeaderboard && current.leaderboardLoading,
          errorMessage: firstError?.message,
          activeMatchId: _resolveMatchId(
            queue: nextQueue,
            rooms: nextRooms,
            fallback: current.activeMatchId,
          ),
        ),
      );
      await _refreshPlayers();
      return;
    }

    if (firstError != null ||
        rooms == null ||
        queue == null ||
        replays == null) {
      emit(
        LobbyFailure(
          firstError?.message ?? 'Could not load the multiplayer lobby.',
        ),
      );
      return;
    }

    final board = leaderboardResult.valueOrNull;
    emit(
      LobbyReady(
        rooms: rooms,
        queueStatus: queue,
        replays: replays,
        liveMatches: liveResult.valueOrNull ?? const [],
        activeMatch: _newestMatch(activeMatchSeq, activeResult, null),
        leaderboard: board?.entries ?? const [],
        leaderboardMode: board?.mode ?? mode,
        selectedDeckId: _selectedDeckId,
        activeMatchId: _resolveMatchId(queue: queue, rooms: rooms),
      ),
    );
    final changed = _changedWhileLoading;
    _changedWhileLoading = false;
    await [
      _refreshPlayers(),
      if (changed) ...[
        _refreshRooms(),
        _refreshQueueStatus(),
        refreshActiveMatch(),
      ],
    ].wait;
  }

  /// Asks again if the player has a match that is still going on, such as after
  /// they left its table.
  Future<void> refreshActiveMatch() async {
    if (state is! LobbyReady) {
      return;
    }
    final seq = ++_activeMatchSeq;
    final result = await _repository.getMyActiveMatch();
    if (isClosed) {
      return;
    }
    if (_readyOrNull() case final current?) {
      emit(current.copyWith(activeMatch: _newestMatch(seq, result, current)));
    }
  }

  /// Ends the player's own match [matchId] for good. Returns what went wrong,
  /// or `null`.
  Future<String?> giveUpMatch(String matchId) async {
    final result = await _repository.giveUpMatch(matchId);
    if (isClosed) {
      return null;
    }
    if (result case Err(:final error)) {
      // It can be over all the same, such as when only the answer got lost.
      await refreshActiveMatch();
      return _readyOrNull()?.activeMatch?.matchId == matchId
          ? error.message
          : null;
    }
    // Nothing that was asked before knows that it is over.
    _answeredMatchSeq = ++_activeMatchSeq;
    _openedMatchIds.add(matchId);
    if (_readyOrNull() case final current?) {
      emit(
        current.copyWith(
          activeMatch: current.activeMatch?.matchId == matchId
              ? null
              : current.activeMatch,
          activeMatchId: current.activeMatchId == matchId
              ? null
              : current.activeMatchId,
        ),
      );
    }
    return null;
  }

  /// The match in [result], the answer to question [seq], or the one in
  /// [current] if there is no answer or a newer one was there first.
  ActiveMatchSummaryDto? _newestMatch(
    int seq,
    ApiResult<ActiveMatchSummaryDto?> result,
    LobbyReady? current,
  ) {
    if (result.isOk && seq > _answeredMatchSeq) {
      _answeredMatchSeq = seq;
      return result.valueOrNull;
    }
    return current?.activeMatch;
  }

  /// The server refuses a second match, so the page has to show the way back
  /// into the first one.
  void _onRefused(ApiError error) {
    if (error.code == .conflict) {
      unawaited(refreshActiveMatch());
    }
  }

  /// Fetches leaderboard standings for [mode], ignoring stale out-of-order
  /// responses.
  Future<void> loadLeaderboard(QueueMode mode) async {
    final ready = _readyOrNull();
    if (ready == null) {
      return;
    }
    _leaderboardMode = mode;
    final seq = ++_leaderboardSeq;
    final modeChanged = ready.leaderboardMode != mode;
    emit(
      ready.copyWith(
        leaderboardMode: mode,
        leaderboard: modeChanged ? const <LeaderboardEntryDto>[] : null,
        leaderboardLoading: true,
        errorMessage: null,
      ),
    );
    final result = await _repository.getLeaderboard(mode: mode);
    if (isClosed || seq != _leaderboardSeq) {
      return;
    }
    final current = _readyOrNull();
    if (current == null) {
      return;
    }
    switch (result) {
      case Ok(:final value):
        emit(
          current.copyWith(
            leaderboard: value.entries,
            leaderboardMode: value.mode,
            leaderboardLoading: false,
          ),
        );
      case Err(:final error):
        emit(
          current.copyWith(
            leaderboardLoading: false,
            errorMessage: error.message,
          ),
        );
    }
  }

  /// Selects the active deck ID used for creating/joining rooms and queueing.
  void selectDeck(String deckId) {
    _selectedDeckId = deckId;
    if (state case final LobbyReady ready) {
      emit(ready.copyWith(selectedDeckId: deckId, errorMessage: null));
    }
  }

  /// Whether rooms or the queue changed before the first answers were all there.
  bool _changedWhileLoading = false;

  /// Follows a deck that has another ID since it is in the account.
  void followDeck({required String from, required String to}) {
    if (_selectedDeckId == from) {
      _selectedDeckId = to;
      if (state case final LobbyReady ready) {
        emit(ready.copyWith(selectedDeckId: to));
      }
    }
  }

  /// Creates a new public or private room using the currently selected deck.
  Future<RoomSummaryDto?> createRoom({
    required String title,
    required RoomVisibility visibility,
    bool allowSpectators = true,
    bool allowCoach = true,
  }) async {
    final ready = _readyOrNull();
    if (ready == null) {
      return null;
    }
    final deckId = ready.selectedDeckId;
    if (deckId == null || deckId.trim().isEmpty) {
      emit(ready.copyWith(errorMessage: 'Select a valid deck first.'));
      return null;
    }
    final trimmedTitle = title.trim();
    if (trimmedTitle.isEmpty) {
      emit(ready.copyWith(errorMessage: 'Enter a room title.'));
      return null;
    }

    emit(ready.copyWith(busy: true, errorMessage: null));
    final result = await _repository.createRoom(
      CreateRoomRequest(
        title: trimmedTitle,
        visibility: visibility,
        deckId: deckId,
        allowSpectators: allowSpectators,
        allowCoach: allowCoach,
      ),
    );
    if (isClosed) {
      return null;
    }
    final current = _readyOrNull();
    if (current == null) {
      return null;
    }

    switch (result) {
      case Ok(:final value):
        final updatedRooms = _upsertRoom(current.rooms, value);
        emit(
          current.copyWith(
            rooms: updatedRooms,
            busy: false,
            errorMessage: null,
            activeMatchId: value.matchId ?? current.activeMatchId,
          ),
        );
        return value;
      case Err(:final error):
        emit(current.copyWith(busy: false, errorMessage: error.message));
        _onRefused(error);
        return null;
    }
  }

  /// Joins a waiting room by its 6-character [code] using the selected deck.
  Future<RoomSummaryDto?> joinByCode(String code) async {
    final ready = _readyOrNull();
    if (ready == null) {
      return null;
    }
    final deckId = ready.selectedDeckId;
    if (deckId == null || deckId.trim().isEmpty) {
      emit(ready.copyWith(errorMessage: 'Select a valid deck first.'));
      return null;
    }
    final normalized = code.trim().toUpperCase();
    if (normalized.isEmpty) {
      emit(ready.copyWith(errorMessage: 'Enter a room code to join.'));
      return null;
    }

    emit(ready.copyWith(busy: true, errorMessage: null));
    final result = await _repository.joinRoom(
      JoinRoomRequest(code: normalized, deckId: deckId),
    );
    if (isClosed) {
      return null;
    }
    final current = _readyOrNull();
    if (current == null) {
      return null;
    }

    switch (result) {
      case Ok(:final value):
        final updatedRooms = _upsertRoom(current.rooms, value);
        emit(
          current.copyWith(
            rooms: updatedRooms,
            busy: false,
            errorMessage: null,
            activeMatchId: value.matchId ?? current.activeMatchId,
          ),
        );
        return value;
      case Err(:final error):
        emit(current.copyWith(busy: false, errorMessage: error.message));
        _onRefused(error);
        return null;
    }
  }

  /// Leaves or cancels a waiting room by [roomId].
  Future<bool> leaveRoom(String roomId) async {
    final ready = _readyOrNull();
    if (ready == null) {
      return false;
    }

    emit(ready.copyWith(busy: true, errorMessage: null));
    final result = await _repository.leaveRoom(roomId);
    if (isClosed) {
      return false;
    }
    final current = _readyOrNull();
    if (current == null) {
      return false;
    }

    switch (result) {
      case Ok():
        final remaining = [
          for (final room in current.rooms)
            if (room.id != roomId) room,
        ];
        emit(
          current.copyWith(rooms: remaining, busy: false, errorMessage: null),
        );
        return true;
      case Err(:final error):
        emit(current.copyWith(busy: false, errorMessage: error.message));
        return false;
    }
  }

  /// Enters Casual or Ranked matchmaking with the selected deck.
  Future<void> enqueue(QueueMode mode) async {
    final ready = _readyOrNull();
    if (ready == null) {
      return;
    }
    final deckId = ready.selectedDeckId;
    if (deckId == null || deckId.trim().isEmpty) {
      emit(ready.copyWith(errorMessage: 'Select a valid deck first.'));
      return;
    }

    emit(ready.copyWith(busy: true, errorMessage: null));
    final result = await _repository.enqueue(
      EnqueueMatchmakingRequest(mode: mode, deckId: deckId),
    );
    if (isClosed) {
      return;
    }
    final current = _readyOrNull();
    if (current == null) {
      return;
    }

    switch (result) {
      case Ok(:final value):
        emit(
          current.copyWith(
            queueStatus: value,
            busy: false,
            errorMessage: null,
            activeMatchId: value.matchedMatchId ?? current.activeMatchId,
          ),
        );
      case Err(:final error):
        emit(current.copyWith(busy: false, errorMessage: error.message));
        _onRefused(error);
    }
  }

  /// Cancels an active matchmaking queue ticket.
  Future<void> cancelQueue() async {
    final ready = _readyOrNull();
    if (ready == null) {
      return;
    }

    emit(ready.copyWith(busy: true, errorMessage: null));
    final result = await _repository.cancelQueue();
    if (isClosed) {
      return;
    }
    final current = _readyOrNull();
    if (current == null) {
      return;
    }

    switch (result) {
      case Ok(:final value):
        emit(
          current.copyWith(queueStatus: value, busy: false, errorMessage: null),
        );
      case Err(:final error):
        emit(current.copyWith(busy: false, errorMessage: error.message));
    }
  }

  /// Fetches the full deterministic replay payload for [matchId].
  Future<MatchReplayResponse?> loadReplay(String matchId) async {
    final ready = _readyOrNull();
    if (ready == null) {
      return null;
    }

    emit(ready.copyWith(busy: true, errorMessage: null));
    final result = await _repository.getReplay(matchId);
    if (isClosed) {
      return null;
    }
    final current = _readyOrNull();
    if (current == null) {
      return null;
    }

    switch (result) {
      case Ok(:final value):
        emit(current.copyWith(busy: false, errorMessage: null));
        return value;
      case Err(:final error):
        emit(current.copyWith(busy: false, errorMessage: error.message));
        return null;
    }
  }

  /// Clears [LobbyReady.activeMatchId] after navigation has handled it.
  void clearActiveMatch() {
    if (state case final LobbyReady ready) {
      if (ready.activeMatchId case final matchId?) {
        _openedMatchIds.add(matchId);
        emit(ready.copyWith(activeMatchId: null));
      }
    }
  }

  /// Clears a non-fatal [LobbyReady.errorMessage] banner.
  void clearError() {
    if (state case final LobbyReady ready when ready.errorMessage != null) {
      emit(ready.copyWith(errorMessage: null));
    }
  }

  void _ensureLiveSubscription() {
    _liveSubscription ??= _repository.liveSignals().listen(_onLiveSignal);
  }

  void _onLiveSignal(LiveSignal signal) {
    if (isClosed) {
      return;
    }
    switch (signal) {
      case LiveConnected():
        unawaited(_refreshAllSilent());
        unawaited(_refreshPlayers());
      case LiveLost():
        // Nobody says any more who comes and goes.
        _playersSeq++;
        if (_readyOrNull() case final current?) {
          emit(current.copyWith(onlinePlayers: const []));
        }
      case LiveReceived(:final event):
        if (event.type == CorsairLiveEvents.roomsChanged) {
          unawaited(_refreshRooms());
          // It also comes when a match starts or ends.
          unawaited(refreshActiveMatch());
          unawaited(_refreshPlayers());
        } else if (event.type == CorsairLiveEvents.playersChanged) {
          unawaited(_refreshPlayers());
        } else if (event.type == CorsairLiveEvents.matchmakingUpdated) {
          unawaited(_refreshQueueStatus());
        }
    }
  }

  Future<void> _refreshAllSilent() async {
    if (state is! LobbyReady) {
      return;
    }
    final mode = _leaderboardMode;
    final leaderboardSeq = ++_leaderboardSeq;
    final activeMatchSeq = ++_activeMatchSeq;
    final (
      roomsResult,
      queueResult,
      replaysResult,
      liveResult,
      activeResult,
      leaderboardResult,
    ) = await (
      _repository.listRooms(),
      _repository.getQueueStatus(),
      _repository.listReplays(),
      _repository.listLiveMatches(),
      _repository.getMyActiveMatch(),
      _repository.getLeaderboard(mode: mode),
    ).wait;
    if (isClosed) {
      return;
    }
    final current = _readyOrNull();
    if (current == null) {
      return;
    }
    final nextRooms = roomsResult.valueOrNull ?? current.rooms;
    final nextQueue = queueResult.valueOrNull ?? current.queueStatus;
    final nextReplays = replaysResult.valueOrNull ?? current.replays;
    final isLatestLeaderboard = leaderboardSeq == _leaderboardSeq;
    emit(
      current.copyWith(
        rooms: nextRooms,
        queueStatus: nextQueue,
        replays: nextReplays,
        liveMatches: liveResult.valueOrNull ?? current.liveMatches,
        activeMatch: _newestMatch(activeMatchSeq, activeResult, current),
        leaderboard: isLatestLeaderboard
            ? (leaderboardResult.valueOrNull?.entries ?? current.leaderboard)
            : current.leaderboard,
        leaderboardMode: isLatestLeaderboard
            ? (leaderboardResult.valueOrNull?.mode ?? mode)
            : current.leaderboardMode,
        leaderboardLoading: !isLatestLeaderboard && current.leaderboardLoading,
        activeMatchId: _resolveMatchId(
          queue: nextQueue,
          rooms: nextRooms,
          fallback: current.activeMatchId,
        ),
      ),
    );
  }

  /// Asks who is online. A server that does not know it is no error to show.
  Future<void> _refreshPlayers() async {
    if (state is! LobbyReady) {
      return;
    }
    final seq = ++_playersSeq;
    final result = await _repository.listOnlinePlayers();
    if (isClosed || seq != _playersSeq) {
      return;
    }
    if ((_readyOrNull(), result) case (final current?, Ok(:final value))) {
      emit(current.copyWith(onlinePlayers: value));
    }
  }

  Future<void> _refreshRooms() async {
    if (state is! LobbyReady) {
      _changedWhileLoading = true;
      return;
    }
    final (result, liveResult) = await (
      _repository.listRooms(),
      _repository.listLiveMatches(),
    ).wait;
    if (isClosed) {
      return;
    }
    final current = _readyOrNull();
    if (current == null) {
      return;
    }
    final nextLive = liveResult.valueOrNull ?? current.liveMatches;
    switch (result) {
      case Ok(:final value):
        emit(
          current.copyWith(
            rooms: value,
            liveMatches: nextLive,
            activeMatchId: _resolveMatchId(
              queue: current.queueStatus,
              rooms: value,
              fallback: current.activeMatchId,
            ),
          ),
        );
      case Err(:final error):
        emit(
          current.copyWith(liveMatches: nextLive, errorMessage: error.message),
        );
    }
  }

  Future<void> _refreshQueueStatus() async {
    if (state is! LobbyReady) {
      _changedWhileLoading = true;
      return;
    }
    final result = await _repository.getQueueStatus();
    if (isClosed) {
      return;
    }
    final current = _readyOrNull();
    if (current == null) {
      return;
    }
    switch (result) {
      case Ok(:final value):
        emit(
          current.copyWith(
            queueStatus: value,
            activeMatchId: _resolveMatchId(
              queue: value,
              rooms: current.rooms,
              fallback: current.activeMatchId,
            ),
          ),
        );
      case Err(:final error):
        emit(current.copyWith(errorMessage: error.message));
    }
  }

  String? _resolveMatchId({
    required MatchmakingStatusDto queue,
    required List<RoomSummaryDto> rooms,
    String? fallback,
  }) {
    if (queue.matchedMatchId case final matched?
        when !_openedMatchIds.contains(matched)) {
      return matched;
    }
    // Somebody has joined, maybe while this page was loading.
    for (final RoomSummaryDto(:isHost, :status, :matchId) in rooms) {
      if (isHost && status == .active && !_openedMatchIds.contains(matchId)) {
        return matchId;
      }
    }
    return fallback;
  }

  LobbyReady? _readyOrNull() => switch (state) {
    final LobbyReady ready => ready,
    LobbyLoading() || LobbyFailure() => null,
  };

  static List<RoomSummaryDto> _upsertRoom(
    List<RoomSummaryDto> existing,
    RoomSummaryDto room,
  ) {
    final updated = <RoomSummaryDto>[];
    var replaced = false;
    for (final item in existing) {
      if (item.id == room.id) {
        updated.add(room);
        replaced = true;
      } else {
        updated.add(item);
      }
    }
    if (!replaced) {
      updated.insert(0, room);
    }
    return updated;
  }

  @override
  Future<void> close() async {
    await _liveSubscription?.cancel();
    _liveSubscription = null;
    await super.close();
  }
}
