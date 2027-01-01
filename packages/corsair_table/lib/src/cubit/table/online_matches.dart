part of '../table_cubit.dart';

/// Matches on a server, and what happens when the connection is lost.
mixin _OnlineMatches
    on
        _TableSession,
        _Emotes,
        _SharedLooks,
        _MatchLogs,
        _BotTurns,
        _LocalMatches,
        _Replays {
  /// Whether [openOnlineReplay] works: an online match is over.
  bool get canOpenOnlineReplay => switch (state) {
    TableActive(mode: .online, :final projectedState) =>
      _matchReplays != null && projectedState.isGameOver,
    _ => false,
  };

  /// Leaves the online match that is over, and opens its replay instead.
  /// Returns why it failed, or `null`.
  Future<String?> openOnlineReplay() async {
    final table = state;
    final replays = _matchReplays;
    if (!canOpenOnlineReplay || table is! TableActive || replays == null) {
      return null;
    }
    final generation = _reconnectGeneration;
    final answer = await replays.getReplay(table.projectedState.matchId);
    // The player has left meanwhile, or the rematch has begun.
    if (isClosed || generation != _reconnectGeneration) {
      return null;
    }
    switch (answer) {
      case Err(:final error):
        return error.message;
      case Ok(:final value):
        await loadReplay(
          record: value.record,
          p1Handle: table.p1Handle,
          p2Handle: table.p2Handle,
          viewer: table.projectedState.viewer,
          looks: table.looks,
          lookPictures: table.lookPictures,
        );
        return null;
    }
  }

  /// Connects to an authoritative online match session for [matchId].
  Future<void> joinOnlineMatch({required String matchId}) async {
    final repository = _onlineRepository;
    if (repository == null) {
      emit(const TableError('Online match transport is not configured.'));
      return;
    }
    _stopSessionTimers();
    final generation = _reconnectGeneration;
    _activeMatchId = matchId;
    final hasLeft = _disconnectOnline();
    // Not only once the last connection has closed: the page is there already.
    if (!isClosed) emit(TableConnecting(matchId: matchId));
    await hasLeft;
    if (isClosed || generation != _reconnectGeneration) return;
    _closeBotThinker();
    _clearLocalMatch();
    _p1Connected = _p2Connected = true;
    _p1ReconnectDeadlineMs = _p2ReconnectDeadlineMs = null;
    _emotesMuted = false;
    _forgetToldLook();
    _lookPictures = const {};
    _comingPictures.clear();
    _onlineSubscription = repository.messages.listen(
      _handleServerMessage,
      onError: (Object error) =>
          unawaited(_onUnexpectedDisconnect(generation, error: error)),
    );
    _disconnectSubscription = repository.disconnects.listen(
      (_) => unawaited(_onUnexpectedDisconnect(generation)),
    );
    try {
      await repository.connect(matchId);
      if (generation != _reconnectGeneration) return;
      if (isClosed) {
        await repository.disconnect();
        return;
      }
      _initialConnectSucceeded = true;
      // Repository implementations may throw platform-specific connection errors.
      // ignore: avoid_catches_without_on_clauses
    } catch (error) {
      if (generation == _reconnectGeneration) {
        _cancelReconnect();
        await _disconnectOnline();
        if (!isClosed) {
          emit(TableError('Failed to connect to match "$matchId": $error'));
        }
      }
    }
  }

  /// Asks the opponent of an online match that is over for another one. The
  /// answer of the server is in [TableActive.rematch].
  Future<void> askForRematch() async {
    final current = state;
    final repository = _onlineRepository;
    if (current is! TableActive ||
        current.rematch == null ||
        current.reconnecting ||
        repository == null) {
      return;
    }
    final generation = _reconnectGeneration;
    try {
      await repository.send(const AskForRematchMessage());
      // Repository implementations may throw platform-specific transport errors.
      // ignore: avoid_catches_without_on_clauses
    } catch (error) {
      if (isClosed || generation != _reconnectGeneration) return;
      if (state case final TableActive table) {
        emit(table.copyWith(errorBanner: 'You did not ask: $error'));
      }
    }
  }

  /// Asks the server what the viewer of an online match could do now, after
  /// action [sequence]. Everybody at the table sees that they did.
  ///
  /// `null` if they have nothing to choose, and for a question that is off: the
  /// connection is lost, the player left, or they asked again. Fails if there is
  /// no advice.
  Future<CoachAdvice?> askOnlineCoach(int sequence) async {
    final repository = _onlineRepository;
    if (repository == null) {
      throw StateError('There is no server to ask.');
    }
    _dropCoachQuestion();
    final answer = Completer<CoachAdvice?>();
    final question = _coachQuestion = (sequence: sequence, answer: answer);
    try {
      // It fails while nobody listens if the connection is lost meanwhile.
      answer.future.ignore();
      await repository.send(AskCoachMessage(sequence: sequence));
      return await answer.future.timeout(TableCubit.coachPatience);
    } finally {
      if (_coachQuestion == question) _coachQuestion = null;
    }
  }

  /// Whether an online match is connected, or tries to be again.
  bool get isOnline => _activeMatchId != null;

  /// Leaves the online match [matchId], unless the table has another one by now.
  Future<void> leaveOnlineMatch(String matchId) async {
    if (_activeMatchId == matchId) {
      await reset();
    }
  }

  // ---------------------------------------------------------------------------
  // Online server message handling
  // ---------------------------------------------------------------------------

  void _handleServerMessage(MatchServerMessage message) {
    if (isClosed) return;
    switch (message) {
      case MatchSnapshotMessage(
        state: final projected,
        :final p1Handle,
        :final p2Handle,
        :final p1Connected,
        :final p2Connected,
        :final turnClock,
        :final gameClock,
        :final allowsCoach,
        :final coachedSeats,
        :final ownDeck,
      ):
        // The table cannot show a card that is missing here.
        if (projected.unknownCards(_catalog).isNotEmpty) {
          _cancelReconnect();
          unawaited(_disconnectOnline());
          emit(
            const TableError(
              'This match has cards that the app did not get from the '
              'server. Open the app again to go on with it.',
            ),
          );
          return;
        }
        // Most snapshots leave it out.
        _onlineDeck = ownDeck ?? _onlineDeck;
        _p1Connected = p1Connected;
        _p2Connected = p2Connected;
        if (p1Connected) _p1ReconnectDeadlineMs = null;
        if (p2Connected) _p2ReconnectDeadlineMs = null;
        final prev = state;
        final before = prev is TableActive && prev.mode == .online
            ? prev
            : null;
        final same =
            before?.projectedState.sequence == projected.sequence &&
                before?.projectedState.matchId == projected.matchId
            ? before
            : null;
        emit(
          TableActive(
            mode: .online,
            projectedState: projected,
            p1Handle: p1Handle,
            p2Handle: p2Handle,
            opponentConnected: _opponentConnectedFor(projected.viewer),
            reconnecting: _reconnecting,
            opponentReconnectDeadlineMs: _opponentReconnectDeadlineFor(
              projected.viewer,
            ),
            turnDeadline: turnClock == null
                ? null
                : (
                    seat: turnClock.seat,
                    deadlineMs: _nowMs() + turnClock.remainingMs,
                  ),
            gameDeadline: gameClock == null
                ? null
                : (
                    deadlineMs: _nowMs() + gameClock.remainingMs,
                    lastTurn: gameClock.lastTurn,
                  ),
            emotes: before?.emotes ?? const {},
            emotesMuted: _emotesMuted,
            emoteCoolingDown: before?.emoteCoolingDown ?? false,
            rematch: before?.rematch,
            legalHints: TableLegalHints.fromProjectedState(projected, _catalog),
            allowsCoach: allowsCoach,
            coachedSeats: coachedSeats,
            looks: _looks ?? const {},
            lookPictures: _lookPictures,
            // The match has not gone on, for example when the opponent asks the
            // coach, so the player goes on with what they do.
            selectedHandInstanceId: same?.selectedHandInstanceId,
            selectedAttackerInstanceId: same?.selectedAttackerInstanceId,
            attachingEnergy: same?.attachingEnergy ?? false,
          ),
        );
        _updateLooks();
      case CoachAnswerMessage(:final sequence, :final advice, :final failed):
        if (_coachQuestion case (sequence: final asked, :final answer)?
            when asked == sequence) {
          _coachQuestion = null;
          failed
              ? answer.completeError(StateError('The server has no advice.'))
              : answer.complete(advice);
        }
      case MatchActionRejectedMessage(:final message):
        final current = state;
        if (current is TableActive) {
          emit(
            current.copyWith(
              errorBanner: message,
              isErrorBrief: true,
              clearSelectedHand: true,
              clearSelectedAttacker: true,
              attachingEnergy: false,
            ),
          );
        }
      case MatchPresenceMessage(
        :final seat,
        :final connected,
        :final reconnectRemainingMs,
      ):
        final deadlineMs = connected || reconnectRemainingMs == null
            ? null
            : _nowMs() + reconnectRemainingMs;
        if (seat == .p1) {
          _p1Connected = connected;
          _p1ReconnectDeadlineMs = deadlineMs;
        } else {
          _p2Connected = connected;
          _p2ReconnectDeadlineMs = deadlineMs;
        }
        final current = state;
        if (current is TableActive) {
          final deadline = _opponentReconnectDeadlineFor(
            current.projectedState.viewer,
          );
          emit(
            current.copyWith(
              opponentConnected: _opponentConnectedFor(
                current.projectedState.viewer,
              ),
              opponentReconnectDeadlineMs: deadline,
              clearOpponentReconnectDeadline: deadline == null,
            ),
          );
        }
      case MatchPongMessage():
        break;
      case MatchClosedMessage():
        _cancelReconnect();
        unawaited(_disconnectOnline());
        final table = state;
        if (table is! TableActive) {
          emit(const TableError('This match is over.'));
        } else {
          emit(
            table.copyWith(
              reconnecting: false,
              // At the end, everything is said already.
              errorBanner: table.projectedState.isGameOver
                  ? null
                  : '${table.p1Handle} has left the table, so there is nothing '
                        'more to watch.',
            ),
          );
        }
      case MatchLooksMessage(:final looks):
        _looks = looks;
        if (state case final TableActive table when table.mode == .online) {
          emit(table.copyWith(looks: looks));
          _checkGivenPictures();
          _updateLooks();
        }
      case MatchRematchMessage():
        if (state case final TableActive table when table.mode == .online) {
          emit(table.copyWith(rematch: message));
        }
      case MatchEmoteMessage(:final seat, :final emote, :final sentAtMs):
        final current = state;
        if (current is! TableActive) break;
        final isOwn = seat == current.projectedState.viewer.seat;
        // The server counts from when it got the reaction.
        if (isOwn) _startEmoteCooldown();
        if (isOwn || !current.emotesMuted) {
          _showEmote(seat, emote, sentAtMs: sentAtMs);
        }
    }
  }

  Future<void> _onUnexpectedDisconnect(int generation, {Object? error}) async {
    final matchId = _activeMatchId;
    final repository = _onlineRepository;
    if (isClosed ||
        generation != _reconnectGeneration ||
        _reconnecting ||
        !_initialConnectSucceeded ||
        matchId == null ||
        repository == null) {
      return;
    }
    _reconnecting = true;
    _forgetToldLook();
    _dropCoachQuestion();
    final current = state;
    if (current is TableActive && !current.reconnecting) {
      emit(current.copyWith(reconnecting: true));
    }
    for (final delay in _reconnectDelays) {
      await _reconnectDelay(delay);
      if (isClosed || generation != _reconnectGeneration) return;
      try {
        await repository.connect(matchId);
        if (generation != _reconnectGeneration) return;
        if (isClosed) {
          await repository.disconnect();
          return;
        }
        await repository.send(const RequestResyncMessage());
        if (!isClosed && generation == _reconnectGeneration) {
          _reconnecting = false;
        }
        return;
        // Repository implementations may throw platform-specific transport errors.
        // ignore: avoid_catches_without_on_clauses
      } catch (_) {}
    }
    if (isClosed || generation != _reconnectGeneration) return;
    _cancelReconnect();
    final afterCancel = _reconnectGeneration;
    await _disconnectOnline();
    if (isClosed || _reconnectGeneration != afterCancel) return;
    final suffix = error == null ? '' : ' ($error)';
    final message =
        'The connection is lost. Go back to the lobby to try again.$suffix';
    final latest = state;
    emit(
      latest is TableActive
          ? latest.copyWith(
              reconnecting: false,
              errorBanner: message,
              clearRematch: true,
            )
          : TableError(message),
    );
  }

  bool _opponentConnectedFor(ViewerRole viewer) => switch (viewer) {
    .p1 => _p2Connected,
    .p2 => _p1Connected,
    .spectator => _p1Connected && _p2Connected,
  };

  int? _opponentReconnectDeadlineFor(ViewerRole viewer) {
    final p1 = _p1Connected ? null : _p1ReconnectDeadlineMs;
    final p2 = _p2Connected ? null : _p2ReconnectDeadlineMs;
    return switch (viewer) {
      .p1 => p2,
      .p2 => p1,
      .spectator => p1 != null && p2 != null ? (p1 < p2 ? p1 : p2) : (p1 ?? p2),
    };
  }

  void _cancelReconnect() {
    _reconnectGeneration++;
    _reconnecting = _initialConnectSucceeded = false;
    _activeMatchId = null;
    _p1ReconnectDeadlineMs = _p2ReconnectDeadlineMs = null;
  }
}
