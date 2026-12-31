import 'dart:async';
import 'dart:math';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:meta/meta.dart';
import 'package:postgres/postgres.dart' show TxSession;
import 'package:realm_protocol/realm_protocol.dart';

import '../profiles/profile_service.dart';
import 'match_repository.dart';

/// In-memory authoritative state and serialized execution queue for one match.
class ActiveMatch {
  /// Creates an [ActiveMatch].
  ActiveMatch({
    required this.meta,
    required this.state,
    required this.p1Handle,
    required this.p2Handle,
  });

  /// Persisted match metadata row.
  MatchRow meta;

  /// Latest authoritative [GameState].
  GameState state;

  /// Player 1 display handle.
  final String p1Handle;

  /// Player 2 display handle.
  final String p2Handle;

  Future<void> _queue = Future<void>.value();

  /// Runs [action] strictly sequentially for this match so concurrent sockets
  /// cannot interleave state transitions or sequence numbers.
  Future<T> runSerialized<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _queue = _queue.then((_) async {
      try {
        completer.complete(await action());
      } on Object catch (error, stackTrace) {
        completer.completeError(error, stackTrace);
      }
    });
    return completer.future;
  }

  /// Resolves [accountId] to its [ViewerRole], or `null` if access is denied.
  ViewerRole? viewerFor(String accountId) {
    if (accountId == meta.p1AccountId) {
      return .p1;
    }
    if (accountId == meta.p2AccountId) {
      return .p2;
    }
    return meta.allowSpectators ? .spectator : null;
  }
}

/// Outcome of submitting a player action to [MatchService.submitAction].
@immutable
sealed class MatchActionOutcome {
  const MatchActionOutcome();
}

/// Action succeeded and was persisted.
final class const MatchActionAccepted(final ActiveMatch match)
    extends MatchActionOutcome;

/// Action was rejected by sequence check, seat authorization, or rules engine.
final class const MatchActionRejected(final MatchActionRejectedMessage message)
    extends MatchActionOutcome;

/// Authoritative match registry, rules runner, Elo updater, and replay service.
class MatchService(
  final MatchRepository _repository,
  final ProfileService _profiles,
  final CardCatalog _catalog, {
  final String packVersion = starterPackVersion,
  final DateTime Function() clock = DateTime.now,
  final Future<void> Function(String matchId)? onMatchFinished,
  final void Function()? onRematchStarted,
}) {
  final GameEngine _engine = GameEngine(_catalog);
  final Map<String, ActiveMatch> _matches = {};
  final Map<String, Future<ActiveMatch?>> _inFlightLoads = {};
  final Random _random = Random.secure();

  /// Returns an already-loaded active match from memory, if present.
  ActiveMatch? cachedMatch(String matchId) => _matches[matchId];

  /// Generates a secure 32-bit positive PRNG seed for a new match.
  int nextSeed() => _random.nextInt(0x7fffffff) + 1;

  /// Validates both decks and inserts a new match inside [session].
  ///
  /// [turnOrderChooser] says whether they go first; otherwise, it is chance who
  /// does. After [limit], its last turns begin ([enforceTime]). [tournamentId]
  /// names the tournament to which it belongs.
  ///
  /// Callers should follow up with [loadMatch] (or let the first WebSocket
  /// connect load it) after the enclosing transaction commits.
  Future<ApiResult<MatchRow>> insertValidatedMatch(
    TxSession session, {
    required String mode,
    required String p1AccountId,
    required String p2AccountId,
    required DeckList p1Deck,
    required DeckList p2Deck,
    required bool allowSpectators,
    bool allowCoach = true,
    PlayerSeat? turnOrderChooser,
    Duration? limit,
    String? tournamentId,
  }) async {
    final now = clock().toUtc();
    var seed = nextSeed();
    while (turnOrderChooser != null &&
        GameEngine.turnOrderChooser(seed) != turnOrderChooser) {
      seed = nextSeed();
    }
    final p1Issues = validateDeck(p1Deck, _catalog);
    if (p1Issues.isNotEmpty) {
      return Err(
        ApiError(
          code: .validationFailed,
          message: 'Player 1 deck is not legal: ${p1Issues.first.message}',
        ),
      );
    }
    final p2Issues = validateDeck(p2Deck, _catalog);
    if (p2Issues.isNotEmpty) {
      return Err(
        ApiError(
          code: .validationFailed,
          message: 'Player 2 deck is not legal: ${p2Issues.first.message}',
        ),
      );
    }
    final row = await _repository.insertMatch(
      session,
      mode: mode,
      p1AccountId: p1AccountId,
      p2AccountId: p2AccountId,
      seed: seed,
      packVersion: packVersion,
      p1Deck: p1Deck,
      p2Deck: p2Deck,
      allowSpectators: allowSpectators,
      allowCoach: allowCoach,
      startedAt: now,
      endsAt: limit == null ? null : now.add(limit),
      tournamentId: tournamentId,
    );
    return Ok(row);
  }

  /// Creates and caches a new authoritative match directly. It can be refused
  /// if a player is in another one ([mustBeFree]).
  Future<ApiResult<ActiveMatch>> createMatch({
    required String mode,
    required String p1AccountId,
    required String p2AccountId,
    required DeckList p1Deck,
    required DeckList p2Deck,
    bool allowSpectators = true,
    bool allowCoach = true,
    bool mustBeFree = false,
  }) async {
    final p1Issues = validateDeck(p1Deck, _catalog);
    if (p1Issues.isNotEmpty) {
      return Err(
        ApiError(
          code: .validationFailed,
          message: 'Player 1 deck is not legal: ${p1Issues.first.message}',
        ),
      );
    }
    final p2Issues = validateDeck(p2Deck, _catalog);
    if (p2Issues.isNotEmpty) {
      return Err(
        ApiError(
          code: .validationFailed,
          message: 'Player 2 deck is not legal: ${p2Issues.first.message}',
        ),
      );
    }
    final MatchRow row;
    switch (await _repository.createMatch(
      mode: mode,
      p1AccountId: p1AccountId,
      p2AccountId: p2AccountId,
      seed: nextSeed(),
      packVersion: packVersion,
      p1Deck: p1Deck,
      p2Deck: p2Deck,
      allowSpectators: allowSpectators,
      allowCoach: allowCoach,
      startedAt: clock().toUtc(),
      mustBeFree: mustBeFree,
    )) {
      case Err(:final error):
        return Err(error);
      case Ok(:final value):
        row = value;
    }
    final loaded = await _buildActiveMatch(row, const []);
    // A player can have come to it meanwhile. Both have to see the same one.
    return Ok(_matches[row.id] ??= loaded);
  }

  /// Starts another match between the players of [last], which is over, with the
  /// same decks and seats, or returns the one that they already have.
  ///
  /// It never changes ratings, whatever [last] was: two players who go on
  /// against each other could otherwise move them as they like.
  Future<ApiResult<String>> startRematch(ActiveMatch last) async {
    if (!last.state.isGameOver) {
      return Err(
        ApiError(code: .conflict, message: 'The match is still going on.'),
      );
    }
    final MatchRow(:p1AccountId, :p2AccountId) = last.meta;
    if (await findRematch(last) case final started?) {
      return Ok(started);
    }
    final created = await createMatch(
      mode: 'room',
      p1AccountId: p1AccountId,
      p2AccountId: p2AccountId,
      p1Deck: last.meta.p1Deck,
      p2Deck: last.meta.p2Deck,
      allowSpectators: last.meta.allowSpectators,
      allowCoach: last.meta.allowCoach,
      mustBeFree: true,
    );
    switch (created) {
      case Err(:final error):
        return Err(error);
      case Ok(:final value):
        onRematchStarted?.call();
        return Ok(value.meta.id);
    }
  }

  /// The match that the players of [last] are playing against each other now, or
  /// `null`.
  Future<String?> findRematch(ActiveMatch last) async {
    final MatchRow(:id, :p1AccountId, :p2AccountId) = last.meta;
    final active = await findActiveMatchForAccount(p1AccountId);
    if (active == null || active.matchId == id) {
      return null;
    }
    final row = await _repository.findById(active.matchId);
    final players = {row?.p1AccountId, row?.p2AccountId};
    return players.containsAll([p1AccountId, p2AccountId]) ? row?.id : null;
  }

  /// Loads an active or finished match from cache or reconstructs it from
  /// Postgres via deterministic replay, coalescing concurrent loads.
  Future<ActiveMatch?> loadMatch(String matchId) {
    final cached = _matches[matchId];
    if (cached != null) {
      return Future.value(cached);
    }
    final inFlight = _inFlightLoads[matchId];
    if (inFlight != null) {
      return inFlight;
    }
    final future = _loadFromDatabase(matchId);
    _inFlightLoads[matchId] = future;
    return future.whenComplete(() => _inFlightLoads.remove(matchId));
  }

  Future<ActiveMatch?> _loadFromDatabase(String matchId) async {
    final row = await _repository.findById(matchId);
    if (row == null) {
      return null;
    }
    final actions = await _repository.loadActions(matchId);
    final built = await _buildActiveMatch(row, actions);
    final existing = _matches[matchId];
    if (existing != null) {
      return existing;
    }
    if (!built.state.isGameOver) {
      _matches[matchId] = built;
    }
    return built;
  }

  /// Ends the active matches that the current cards cannot continue, without a
  /// winner, and returns how many there were.
  ///
  /// A player with an active match cannot start another. See
  /// `CorsairDatabase.adaptToCards`.
  Future<int> closeUnplayableMatches() async {
    var closed = 0;
    for (final matchId in await _repository.listActiveIds()) {
      final row = await _repository.findById(matchId);
      if (row == null) {
        continue;
      }
      final actions = await _repository.loadActions(matchId);
      bool canContinue;
      try {
        // With other cards, the same moves may already have ended it.
        final match = await _buildActiveMatch(row, actions);
        if (match.state
            case GameState(isGameOver: true, :final winner?, :final endReason)
            when row.packVersion == packVersion) {
          // The server stopped right after the last move.
          await _finalizeMatch(
            match,
            winnerSeat: winner,
            endReason: endReason ?? .concede,
          );
          continue;
        }
        canContinue = !match.state.isGameOver;
        // Thrown by it, and by the engine for a card that is gone.
        // ignore: avoid_catching_errors
      } on StateError {
        canContinue = false;
      }
      if (!canContinue) {
        await _repository.abandonMatch(matchId, endedAt: clock());
        await onMatchFinished?.call(matchId);
        closed++;
      }
    }
    return closed;
  }

  /// Applies [action] submitted by [accountId] if authorized, sequence-matched,
  /// and legal under [GameEngine]. Without an [expectedSequence], it counts
  /// whatever has happened meanwhile.
  Future<MatchActionOutcome> submitAction({
    required String matchId,
    required String accountId,
    required int? expectedSequence,
    required GameAction action,
  }) async {
    final match = await loadMatch(matchId);
    if (match == null) {
      return const MatchActionRejected(
        MatchActionRejectedMessage(
          code: .matchAlreadyOver,
          message: 'Match not found.',
          currentSequence: 0,
        ),
      );
    }
    return await match.runSerialized(() async {
      final viewer = match.viewerFor(accountId);
      final seat = viewer?.seat;
      if (seat == null) {
        return MatchActionRejected(
          MatchActionRejectedMessage(
            code: .notYourTurn,
            message: 'Spectators cannot submit match actions.',
            currentSequence: match.state.sequence,
          ),
        );
      }
      if (match.state.isGameOver) {
        return MatchActionRejected(
          MatchActionRejectedMessage(
            code: .matchAlreadyOver,
            message: 'Match is already over.',
            currentSequence: match.state.sequence,
          ),
        );
      }
      if (expectedSequence != null &&
          expectedSequence != match.state.sequence) {
        return MatchActionRejected(
          MatchActionRejectedMessage(
            code: .wrongPhase,
            message:
                'Stale action sequence (expected ${match.state.sequence}, '
                'got $expectedSequence).',
            currentSequence: match.state.sequence,
          ),
        );
      }

      GameState? lastTurnEnded;
      final engine = match.meta.lastTurn == null
          ? _engine
          : GameEngine(
              _catalog,
              onTurnEnded: (state) => lastTurnEnded ??= state,
            );
      switch (engine.applyAction(match.state, seat, action)) {
        case EngineErr(:final error):
          return MatchActionRejected(
            MatchActionRejectedMessage(
              code: error.code,
              message: error.message,
              currentSequence: match.state.sequence,
            ),
          );
        case EngineOk(value: final nextState):
          await _repository.appendAction(
            matchId: match.meta.id,
            seq: nextState.sequence,
            actor: seat,
            action: action,
            createdAt: clock().toUtc(),
          );
          match.state = nextState;
          if (nextState.isGameOver && nextState.winner != null) {
            await _finalizeMatch(
              match,
              winnerSeat: nextState.winner!,
              endReason: nextState.endReason ?? .concede,
            );
          } else if (match.meta.lastTurn case final last?
              when nextState.turnNumber > last) {
            // The next turn has begun, and its player has drawn a card.
            await _endOnTime(match, judged: lastTurnEnded);
          }
          return MatchActionAccepted(match);
      }
    });
  }

  /// Lets [accountId] give up [matchId], also when nobody is at the table.
  /// Returns the match, or `null` if it was over already.
  Future<ApiResult<ActiveMatch?>> giveUp({
    required String matchId,
    required String accountId,
  }) async {
    final row = await _repository.findById(matchId);
    if (row == null ||
        (row.p1AccountId != accountId && row.p2AccountId != accountId)) {
      return Err(ApiError(code: .notFound, message: 'Match not found.'));
    }
    // One that ended with the old cards may not load with the new ones.
    if (row.isFinished) {
      return const Ok(null);
    }
    final outcome = await submitAction(
      matchId: matchId,
      accountId: accountId,
      expectedSequence: null,
      action: const ConcedeAction(),
    );
    return switch (outcome) {
      MatchActionAccepted(:final match) => Ok(match),
      MatchActionRejected(message: MatchActionRejectedMessage(:final code))
          when code == .matchAlreadyOver =>
        const Ok(null),
      MatchActionRejected(:final message) => Err(
        ApiError(code: .conflict, message: message.message),
      ),
    };
  }

  /// Keeps that the player at [seat] asked the bot for advice, also after a
  /// restart. Returns whether that is new.
  Future<bool> markCoached(ActiveMatch match, PlayerSeat seat) async {
    if (match.meta.coachedSeats.contains(seat)) {
      return false;
    }
    await _repository.markCoached(match.meta.id, seat);
    match.meta = match.meta.coachedAt(seat);
    return true;
  }

  /// Ends an active match because [seat] did not come back in time. Returns
  /// `null` if it was already over.
  Future<ActiveMatch?> forfeitDisconnected(String matchId, PlayerSeat seat) =>
      _forfeit(matchId, seat, .disconnectForfeit);

  /// Ends an active match because [seat] took too long for the move after
  /// [sequence]. Returns `null` if it was already over, or if a move came after
  /// all.
  Future<ActiveMatch?> forfeitOutOfTime(
    String matchId,
    PlayerSeat seat, {
    required int sequence,
  }) => _forfeit(matchId, seat, .timeLimit, onlyAt: sequence);

  /// The IDs of all active matches for which [enforceTime] may have something to
  /// do.
  Future<List<String>> listTimed() => _repository.listTimed();

  /// Begins the last turns of a match whose time is over, or ends it if they
  /// take too long as well. Also ends one that was decided when the database did
  /// not answer. Returns `null` if nothing has changed.
  Future<ActiveMatch?> enforceTime(String matchId) async {
    final match = await loadMatch(matchId);
    if (match == null) {
      return null;
    }
    return await match.runSerialized(() async {
      final MatchRow(:endsAt, :lastTurn) = match.meta;
      final now = clock().toUtc();
      if (match.state case GameState(isGameOver: true, :final winner)) {
        if (match.meta.isFinished || winner == null) {
          return null;
        }
        await _finalizeMatch(
          match,
          winnerSeat: winner,
          endReason: match.state.endReason ?? .concede,
        );
        return match;
      }
      if (endsAt == null || now.isBefore(endsAt)) {
        return null;
      }
      if (lastTurn == null) {
        final last = match.state.turnNumber + TournamentRules.lastTurns;
        await _repository.setLastTurn(matchId, last);
        match.meta = match.meta.endingAfter(last);
        return match;
      }
      if (now.isBefore(endsAt.add(TournamentRules.lastTurnsTime))) {
        return null;
      }
      await _endOnTime(match);
      return match;
    });
  }

  /// Gives the match to whoever is ahead now, or was when it was as [judged].
  Future<void> _endOnTime(ActiveMatch match, {GameState? judged}) async {
    final winner = TournamentRules.winnerOnTime(judged ?? match.state);
    final ended = _applyForfeit(
      match.state,
      loser: winner.opponent,
      reason: .roundTime,
    );
    try {
      await _finalizeMatch(match, winnerSeat: winner, endReason: .roundTime);
    } finally {
      // It goes on if the database does not know that it is over.
      if (match.meta.isFinished) {
        match.state = ended;
      }
    }
  }

  Future<ActiveMatch?> _forfeit(
    String matchId,
    PlayerSeat loser,
    EndReason reason, {
    int? onlyAt,
  }) async {
    final match = await loadMatch(matchId);
    if (match == null) {
      return null;
    }
    return await match.runSerialized(() async {
      final before = match.state;
      if (before.isGameOver || (onlyAt != null && before.sequence != onlyAt)) {
        return null;
      }
      final lost = _applyForfeit(before, loser: loser, reason: reason);
      try {
        await _finalizeMatch(
          match,
          winnerSeat: loser.opponent,
          endReason: reason,
        );
      } finally {
        // It goes on if the database does not know that it is over.
        if (match.meta.isFinished) {
          match.state = lost;
        }
      }
      return match;
    });
  }

  /// Lists active matches open to spectators.
  Future<LiveMatchListResponse> listLiveMatches({int limit = 25}) async =>
      LiveMatchListResponse(
        matches: await _repository.listLiveMatches(limit: limit),
      );

  /// Returns the most recent active match for [accountId], or `null` if none.
  Future<ActiveMatchSummaryDto?> findActiveMatchForAccount(String accountId) =>
      _repository.findActiveMatchForAccount(accountId);

  /// Returns the signed-in player's most recent active match, if any.
  Future<ActiveMatchResponse> getMyActiveMatch(String accountId) async =>
      ActiveMatchResponse(match: await findActiveMatchForAccount(accountId));

  /// Lists completed replays for [accountId].
  Future<ReplayListResponse> listReplays(String accountId) async =>
      ReplayListResponse(
        replays: await _repository.listCompletedForPlayer(accountId),
      );

  /// Lists how the finished matches of [accountId] ended for them.
  Future<MatchResultsResponse> listResults(String accountId) async =>
      MatchResultsResponse(
        results: await _repository.listResultsForPlayer(accountId),
      );

  /// Marks the moment after [sequence] in a match of [accountId], for its replay.
  Future<ApiResult<EmptyPayload>> setCheckpoint({
    required String accountId,
    required String matchId,
    required int sequence,
  }) async => switch (await _repository.addCheckpoint(
    matchId: matchId,
    accountId: accountId,
    sequence: sequence,
    limit: SetCheckpointRequest.maxPerMatch,
  )) {
    .added => const Ok(EmptyPayload()),
    // Also of a match of others, which is nobody's business.
    .noSuchMatch => Err(ApiError(code: .notFound, message: 'Match not found.')),
    .noSuchMoment => Err(
      ApiError(
        code: .validationFailed,
        message: 'The match has not come that far.',
      ),
    ),
    .full => Err(
      ApiError(
        code: .conflict,
        message: 'This match has no room for more checkpoints.',
      ),
    ),
  };

  /// Returns a complete deterministic replay for a finished match.
  ///
  /// Refuses active matches (403) so private deck/hand/seed data cannot leak.
  /// Of the checkpoints, it has only those of the account that asks.
  Future<ApiResult<MatchReplayResponse>> getReplay({
    required String requesterAccountId,
    required String matchId,
  }) async {
    final row = await _repository.findById(matchId);
    if (row == null) {
      return Err(ApiError(code: .notFound, message: 'Match not found.'));
    }
    if (!row.isFinished) {
      return Err(
        ApiError(
          code: .forbidden,
          message: 'Replays are only available after a match has finished.',
        ),
      );
    }
    final isParticipant =
        requesterAccountId == row.p1AccountId ||
        requesterAccountId == row.p2AccountId;
    if (!isParticipant && !row.allowSpectators) {
      return Err(
        ApiError(
          code: .forbidden,
          message: 'You do not have access to this replay.',
        ),
      );
    }

    // It shows both decks, and everybody keeps theirs to the end.
    if (await _repository.isInRunningTournament(matchId)) {
      return Err(
        ApiError(
          code: .forbidden,
          message:
              'You can watch this again once the tournament is over, because '
              'it shows both decks.',
        ),
      );
    }

    final actions = await _repository.loadActions(matchId);
    final marked = await _repository.loadCheckpoints(
      matchId: matchId,
      accountId: requesterAccountId,
    );
    final handles = await _profiles.findHandles([
      row.p1AccountId,
      row.p2AccountId,
    ]);
    final summary = ReplaySummaryDto(
      matchId: row.id,
      p1Handle: handles[row.p1AccountId] ?? 'Player 1',
      p2Handle: handles[row.p2AccountId] ?? 'Player 2',
      winnerSeat: row.winnerSeat,
      endReason: row.endReason,
      actionCount: actions.length,
      startedAt: row.startedAt,
      endedAt: row.endedAt,
    );
    final record = ReplayRecord(
      matchId: row.id,
      packVersion: row.packVersion,
      seed: row.seed,
      p1Deck: row.p1Deck,
      p2Deck: row.p2Deck,
      terms: row.terms,
      actions: actions,
      checkpoints: [
        for (final sequence in marked)
          actions.where((entry) => entry.seq <= sequence).length,
      ],
    );
    return Ok(MatchReplayResponse(summary: summary, record: record));
  }

  Future<ActiveMatch> _buildActiveMatch(
    MatchRow row,
    List<ReplayActionEntry> actions,
  ) async {
    final record = ReplayRecord(
      matchId: row.id,
      packVersion: row.packVersion,
      seed: row.seed,
      p1Deck: row.p1Deck,
      p2Deck: row.p2Deck,
      terms: row.terms,
      actions: actions,
    );
    final replayed = replayToStep(_catalog, record, actions.length);
    var state = switch (replayed) {
      EngineOk(:final value) => value,
      EngineErr(:final error) => throw StateError(
        'Failed to reconstruct match ${row.id}: ${error.message}',
      ),
    };
    if (row.isFinished && !state.isGameOver && row.winnerSeat != null) {
      state = _applyForfeit(
        state,
        loser: row.winnerSeat!.opponent,
        reason: row.endReason ?? .disconnectForfeit,
      );
    }
    final handles = await _profiles.findHandles([
      row.p1AccountId,
      row.p2AccountId,
    ]);
    return ActiveMatch(
      meta: row,
      state: state,
      p1Handle: handles[row.p1AccountId] ?? 'Player 1',
      p2Handle: handles[row.p2AccountId] ?? 'Player 2',
    );
  }

  Future<void> _finalizeMatch(
    ActiveMatch match, {
    required PlayerSeat winnerSeat,
    required EndReason endReason,
  }) async {
    final endedAt = clock().toUtc();
    final transitioned = await _repository.finishMatch(
      matchId: match.meta.id,
      winnerSeat: winnerSeat,
      endReason: endReason,
      endedAt: endedAt,
    );
    match.meta = match.meta.finish(
      winnerSeat: winnerSeat,
      endReason: endReason,
      endedAt: endedAt,
    );
    _matches.remove(match.meta.id);
    if (!transitioned) {
      return;
    }
    final winnerAccountId = winnerSeat == .p1
        ? match.meta.p1AccountId
        : match.meta.p2AccountId;
    final loserAccountId = winnerSeat == .p1
        ? match.meta.p2AccountId
        : match.meta.p1AccountId;
    // The arena counts in its own runs, and not for the leaderboard.
    if (match.meta.mode != 'arena') {
      await _profiles.recordMatchOutcome(
        winnerAccountId: winnerAccountId,
        loserAccountId: loserAccountId,
        mode: match.meta.mode,
      );
    }
    await onMatchFinished?.call(match.meta.id);
  }
}

/// Ends a match without a move, so replays end one step before.
GameState _applyForfeit(
  GameState state, {
  required PlayerSeat loser,
  required EndReason reason,
}) {
  final sequence = state.sequence + 1;
  final name = loser.name.toUpperCase();
  return state.copyWith(
    phase: .gameOver,
    clearBattle: true,
    clearPrompt: true,
    sequence: sequence,
    winner: loser.opponent,
    endReason: reason,
    log: [
      ...state.log,
      GameLogEntry(
        sequence: sequence,
        turnNumber: state.turnNumber,
        actor: loser,
        type: reason.name,
        message: switch (reason) {
          .timeLimit => '$name ran out of time.',
          .roundTime =>
            'The time is over, and ${loser.opponent.name.toUpperCase()} is '
                'ahead.',
          _ => '$name forfeited by disconnect.',
        },
      ),
    ],
  );
}
