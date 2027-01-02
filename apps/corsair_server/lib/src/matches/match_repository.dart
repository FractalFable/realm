import 'dart:math' as math;

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:meta/meta.dart';
import 'package:postgres/postgres.dart';
import 'package:realm_protocol/realm_protocol.dart';

import '../db/uuid.dart';

/// Persisted metadata for a single Corsair match row.
@immutable
class MatchRow {
  /// Creates a [MatchRow].
  const MatchRow({
    required this.id,
    required this.mode,
    required this.p1AccountId,
    required this.p2AccountId,
    required this.seed,
    required this.packVersion,
    required this.p1Deck,
    required this.p2Deck,
    required this.allowSpectators,
    required this.allowCoach,
    required this.status,
    required this.startedAt,
    this.coachedSeats = const {},
    this.terms = .standard,
    this.winnerSeat,
    this.endReason,
    this.endedAt,
    this.endsAt,
    this.lastTurn,
  });

  /// Stable match UUID.
  final String id;

  /// Match category (`room`, `casual`, `ranked`, `arena`, or `tournament`).
  final String mode;

  /// Account ID for Player 1.
  final String p1AccountId;

  /// Account ID for Player 2.
  final String p2AccountId;

  /// Deterministic PRNG seed passed to [GameEngine.createMatch].
  final int seed;

  /// Card pack semantic version used for this match.
  final String packVersion;

  /// Player 1 deck snapshot.
  final DeckList p1Deck;

  /// Player 2 deck snapshot.
  final DeckList p2Deck;

  /// Whether spectators may connect and view completed replays.
  final bool allowSpectators;

  /// Whether the players may ask the bot for advice.
  final bool allowCoach;

  /// Who has asked it so far.
  final Set<PlayerSeat> coachedSeats;

  /// What the engine needs to play it again. A match from before players chose
  /// every target themselves still goes the way it went.
  final MatchTerms terms;

  /// Lifecycle status (`active` or `finished`).
  final String status;

  /// Winning seat once finished.
  final PlayerSeat? winnerSeat;

  /// End reason once finished.
  final EndReason? endReason;

  /// Match start timestamp (UTC).
  final DateTime startedAt;

  /// Match completion timestamp (UTC), or `null` while active.
  final DateTime? endedAt;

  /// When its last turns begin, or `null` if it may take as long as it wants.
  final DateTime? endsAt;

  /// The turn after which it ends, once [endsAt] is over.
  final int? lastTurn;

  /// Whether this match has finished.
  bool get isFinished => status == 'finished';

  /// Returns a copy of this row in which the player at [seat] has asked the bot.
  MatchRow coachedAt(PlayerSeat seat) =>
      _copy(coachedSeats: {...coachedSeats, seat});

  /// Returns a copy of this row that ends after [lastTurn].
  MatchRow endingAfter(int lastTurn) => _copy(lastTurn: lastTurn);

  /// Returns an updated copy of this row after completion.
  MatchRow finish({
    required PlayerSeat winnerSeat,
    required EndReason endReason,
    required DateTime endedAt,
  }) => _copy(
    status: 'finished',
    winnerSeat: winnerSeat,
    endReason: endReason,
    endedAt: endedAt.toUtc(),
  );

  MatchRow _copy({
    Set<PlayerSeat>? coachedSeats,
    String? status,
    PlayerSeat? winnerSeat,
    EndReason? endReason,
    DateTime? endedAt,
    int? lastTurn,
  }) => MatchRow(
    id: id,
    mode: mode,
    p1AccountId: p1AccountId,
    p2AccountId: p2AccountId,
    seed: seed,
    packVersion: packVersion,
    p1Deck: p1Deck,
    p2Deck: p2Deck,
    allowSpectators: allowSpectators,
    allowCoach: allowCoach,
    coachedSeats: coachedSeats ?? this.coachedSeats,
    terms: terms,
    status: status ?? this.status,
    winnerSeat: winnerSeat ?? this.winnerSeat,
    endReason: endReason ?? this.endReason,
    startedAt: startedAt,
    endedAt: endedAt ?? this.endedAt,
    endsAt: endsAt,
    lastTurn: lastTurn ?? this.lastTurn,
  );
}

/// What came of [MatchRepository.addCheckpoint].
enum CheckpointOutcome { added, noSuchMatch, noSuchMoment, full }

/// Persistence layer for `matches` and `match_actions`.
class MatchRepository(final Pool<void> _pool) {
  /// Lets only one match start at a time, until the end of [tx]. A player can be
  /// in several rooms, in the queue, and at a rematch, so matches that start at
  /// once would otherwise wait for each other's rows, or both get the player.
  /// Whoever starts one calls this before anything else.
  static Future<void> lockStarts(TxSession tx) => tx.execute(
    "SELECT pg_advisory_xact_lock(hashtext('corsair_match_start'))",
  );

  /// Whether any of [accountIds] is in a match. After [lockStarts], this stays
  /// so until the end of the transaction.
  static Future<bool> arePlaying(TxSession tx, List<String> accountIds) async {
    final rows = await tx.execute(
      Sql.named('''
SELECT 1 FROM matches
WHERE status = 'active'
  AND (p1_account_id = ANY(@ids:_uuid) OR p2_account_id = ANY(@ids:_uuid))
LIMIT 1'''),
      parameters: {'ids': accountIds},
    );
    return rows.isNotEmpty;
  }

  /// The error if any of [accountIds] was removed from this server, although a
  /// request of theirs or a connection still goes on. Ask after [lockStarts],
  /// which `PlayerAccessService` takes too, so nobody slips through.
  static Future<ApiError?> whyRemoved(
    TxSession tx,
    List<String> accountIds,
  ) async {
    final rows = await tx.execute(
      Sql.named('''
SELECT 1 FROM accounts
WHERE id = ANY(@ids:_uuid) AND disabled_at IS NOT NULL
LIMIT 1'''),
      parameters: {'ids': accountIds},
    );
    return rows.isEmpty
        ? null
        : ApiError(
            code: .forbidden,
            message: accountIds.length == 1
                ? 'You cannot play on this server any more.'
                : 'One of you cannot play on this server any more.',
          );
  }

  /// Inserts a new active match row on [session], after [lockStarts].
  Future<MatchRow> insertMatch(
    TxSession session, {
    required String mode,
    required String p1AccountId,
    required String p2AccountId,
    required int seed,
    required String packVersion,
    required DeckList p1Deck,
    required DeckList p2Deck,
    required bool allowSpectators,
    required bool allowCoach,
    required DateTime startedAt,
    DateTime? endsAt,
    String? tournamentId,
  }) async {
    // Whoever plays does not wait for others any more, or somebody could join
    // them in the middle of this match. The room that led here gets its match
    // right after, and matchmaking changes its own tickets.
    await session.execute(
      Sql.named('''
WITH closed AS (
  UPDATE rooms SET status = 'finished'
  WHERE status = 'waiting' AND host_account_id IN (@p1:uuid, @p2:uuid)
), stopped AS (
  UPDATE arena_runs SET waiting_since = NULL, asked_at = NULL
  WHERE waiting_since IS NOT NULL AND account_id IN (@p1:uuid, @p2:uuid)
)
DELETE FROM matchmaking_queue
WHERE @mode:text IN ('room', 'arena', 'tournament')
  AND matched_match_id IS NULL
  AND account_id IN (@p1:uuid, @p2:uuid)'''),
      parameters: {'mode': mode, 'p1': p1AccountId, 'p2': p2AccountId},
    );
    final rows = await session.execute(
      Sql.named('''
INSERT INTO matches (
  mode, p1_account_id, p2_account_id, seed, pack_version,
  p1_deck_jsonb, p2_deck_jsonb, allow_spectators, allow_coach, status,
  started_at, players_choose, players_place, players_place_at_once,
  players_order, one_end, makes_room, ends_at, tournament_id
)
VALUES (
  @mode, @p1:uuid, @p2:uuid, @seed, @packVersion,
  @p1Deck:jsonb, @p2Deck:jsonb, @allowSpectators:boolean, @allowCoach:boolean,
  'active',
  @startedAt:timestamptz, true, true, true, true, true, true,
  @endsAt:timestamptz,
  @tournament:uuid
)
RETURNING id::text, mode, p1_account_id::text, p2_account_id::text, seed,
  pack_version, p1_deck_jsonb, p2_deck_jsonb, allow_spectators, status,
  winner_seat, end_reason, started_at, ended_at, allow_coach,
  p1_coached, p2_coached, players_choose, players_place, ends_at, last_turn,
  players_place_at_once, players_order, one_end, makes_room'''),
      parameters: {
        'mode': mode,
        'p1': p1AccountId,
        'p2': p2AccountId,
        'seed': seed,
        'packVersion': packVersion,
        'p1Deck': p1Deck.toJson(),
        'p2Deck': p2Deck.toJson(),
        'allowSpectators': allowSpectators,
        'allowCoach': allowCoach,
        'startedAt': startedAt.toUtc(),
        'endsAt': endsAt?.toUtc(),
        'tournament': tournamentId,
      },
    );
    return _matchFromRow(rows.single);
  }

  /// Inserts a new active match in a transaction of its own. That is refused
  /// if a player was removed, or if they [mustBeFree] and one is in a match.
  Future<ApiResult<MatchRow>> createMatch({
    required String mode,
    required String p1AccountId,
    required String p2AccountId,
    required int seed,
    required String packVersion,
    required DeckList p1Deck,
    required DeckList p2Deck,
    required bool allowSpectators,
    required bool allowCoach,
    required DateTime startedAt,
    bool mustBeFree = false,
  }) => _pool.runTx((tx) async {
    await lockStarts(tx);
    final players = [p1AccountId, p2AccountId];
    if (await whyRemoved(tx, players) case final error?) {
      return Err(error);
    }
    if (mustBeFree && await arePlaying(tx, players)) {
      return Err(
        ApiError(
          code: .conflict,
          message: 'One of you is in another match already.',
        ),
      );
    }
    return Ok(
      await insertMatch(
        tx,
        mode: mode,
        p1AccountId: p1AccountId,
        p2AccountId: p2AccountId,
        seed: seed,
        packVersion: packVersion,
        p1Deck: p1Deck,
        p2Deck: p2Deck,
        allowSpectators: allowSpectators,
        allowCoach: allowCoach,
        startedAt: startedAt,
      ),
    );
  });

  /// Keeps that the player at [seat] asked the bot for advice in a match.
  Future<void> markCoached(String matchId, PlayerSeat seat) => _pool.execute(
    Sql.named('''
UPDATE matches
SET p1_coached = p1_coached OR @isP1:boolean,
  p2_coached = p2_coached OR NOT @isP1:boolean
WHERE id = @id:uuid'''),
    parameters: {'id': matchId, 'isP1': seat == .p1},
  );

  /// Keeps that a match ends after [lastTurn].
  Future<void> setLastTurn(String matchId, int lastTurn) => _pool.execute(
    Sql.named('UPDATE matches SET last_turn = @turn WHERE id = @id:uuid'),
    parameters: {'id': matchId, 'turn': lastTurn},
  );

  /// The IDs of all active matches that have to end in time.
  Future<List<String>> listTimed() async {
    final rows = await _pool.execute('''
SELECT id::text FROM matches
WHERE status = 'active' AND ends_at IS NOT NULL
ORDER BY ends_at, id''');
    return [for (final row in rows) row[0]! as String];
  }

  /// Whether the match with [matchId] belongs to a tournament that goes on.
  Future<bool> isInRunningTournament(String matchId) async {
    final rows = await _pool.execute(
      Sql.named('''
SELECT 1 FROM matches m JOIN tournaments t ON t.id = m.tournament_id
WHERE t.status = 'running' AND m.id = @id:uuid'''),
      parameters: {'id': matchId},
    );
    return rows.isNotEmpty;
  }

  /// Finds a match row by [matchId], or `null` if absent.
  Future<MatchRow?> findById(String matchId) async {
    if (!isUuid(matchId)) {
      return null;
    }
    final rows = await _pool.execute(
      Sql.named('''
SELECT id::text, mode, p1_account_id::text, p2_account_id::text, seed,
  pack_version, p1_deck_jsonb, p2_deck_jsonb, allow_spectators, status,
  winner_seat, end_reason, started_at, ended_at, allow_coach,
  p1_coached, p2_coached, players_choose, players_place, ends_at, last_turn,
  players_place_at_once, players_order, one_end, makes_room
FROM matches
WHERE id = @id:uuid'''),
      parameters: {'id': matchId},
    );
    return rows.isEmpty ? null : _matchFromRow(rows.single);
  }

  /// Loads all recorded actions for [matchId] in ascending sequence order.
  Future<List<ReplayActionEntry>> loadActions(String matchId) async {
    if (!isUuid(matchId)) {
      return const [];
    }
    final rows = await _pool.execute(
      Sql.named('''
SELECT seq, actor_seat, action_jsonb
FROM match_actions
WHERE match_id = @matchId:uuid
ORDER BY seq ASC'''),
      parameters: {'matchId': matchId},
    );
    return [
      for (final row in rows)
        ReplayActionEntry(
          seq: row[0]! as int,
          actor: PlayerSeat.fromName(row[1]! as String),
          action: GameAction.fromJson(
            Map<String, Object?>.from(row[2]! as Map),
          ),
        ),
    ];
  }

  /// Adds a checkpoint of [accountId] after [sequence], unless they have
  /// [limit] others in this match. One that is there already stays.
  Future<CheckpointOutcome> addCheckpoint({
    required String matchId,
    required String accountId,
    required int sequence,
    required int limit,
  }) async {
    if (!isUuid(matchId) || !isUuid(accountId)) {
      return .noSuchMatch;
    }
    return await _pool.runTx((session) async {
      final parameters = {'matchId': matchId, 'accountId': accountId};
      // One after another, or two at once could go past the limit. Moves only
      // need a weaker lock, so they don't wait.
      final match = await session.execute(
        Sql.named('''
SELECT status = 'finished' FROM matches
WHERE id = @matchId:uuid
  AND (p1_account_id = @accountId:uuid OR p2_account_id = @accountId:uuid)
FOR NO KEY UPDATE'''),
        parameters: parameters,
      );
      if (match.isEmpty) {
        return .noSuchMatch;
      }
      final actions = await session.execute(
        Sql.named('''
SELECT coalesce(max(seq), 0) FROM match_actions
WHERE match_id = @matchId:uuid'''),
        parameters: {'matchId': matchId},
      );
      final last = actions.single.single! as int;
      // A match that ends by the clock or a lost connection goes one further
      // without an action. See [MatchService].
      final isFinished = match.single.single! as bool;
      final seq = isFinished && sequence == last + 1 ? last : sequence;
      if (seq < 0 || seq > last) {
        return .noSuchMoment;
      }
      final counts = await session.execute(
        Sql.named('''
SELECT count(*)::int FROM match_checkpoints
WHERE match_id = @matchId:uuid AND account_id = @accountId:uuid
  AND seq <> @seq'''),
        parameters: {...parameters, 'seq': seq},
      );
      if ((counts.single.single! as int) >= limit) {
        return .full;
      }
      await session.execute(
        Sql.named('''
INSERT INTO match_checkpoints (match_id, account_id, seq)
VALUES (@matchId:uuid, @accountId:uuid, @seq)
ON CONFLICT DO NOTHING'''),
        parameters: {...parameters, 'seq': seq},
      );
      return .added;
    });
  }

  /// After which actions [accountId] set a checkpoint in [matchId], in order.
  Future<List<int>> loadCheckpoints({
    required String matchId,
    required String accountId,
  }) async {
    if (!isUuid(matchId) || !isUuid(accountId)) {
      return const [];
    }
    final rows = await _pool.execute(
      Sql.named('''
SELECT seq FROM match_checkpoints
WHERE match_id = @matchId:uuid AND account_id = @accountId:uuid
ORDER BY seq'''),
      parameters: {'matchId': matchId, 'accountId': accountId},
    );
    return [for (final row in rows) row[0]! as int];
  }

  /// The private log of a match, played again with [catalog], with the hidden
  /// cards of both players. `null` if there is no such match.
  ///
  /// Only for whoever runs the server. A match from before a change of the cards
  /// or rules may go another way now, which its problems then say. [packVersion]
  /// is that of [catalog].
  Future<MatchRecord?> loadLog(
    String matchId,
    CardCatalog catalog, {
    required String packVersion,
  }) async {
    final match = await findById(matchId);
    if (match == null) {
      return null;
    }
    final handles = await _pool.execute(
      Sql.named('''
SELECT p1.handle, p2.handle
FROM matches m
LEFT JOIN player_profiles p1 ON p1.account_id = m.p1_account_id
LEFT JOIN player_profiles p2 ON p2.account_id = m.p2_account_id
WHERE m.id = @id:uuid'''),
      parameters: {'id': matchId},
    );
    final times = await _pool.execute(
      Sql.named('''
SELECT created_at FROM match_actions
WHERE match_id = @id:uuid
ORDER BY seq ASC'''),
      parameters: {'id': matchId},
    );
    final record = ReplayRecord(
      matchId: match.id,
      packVersion: match.packVersion,
      seed: match.seed,
      p1Deck: match.p1Deck,
      p2Deck: match.p2Deck,
      terms: match.terms,
      actions: await loadActions(matchId),
    );
    final recorder = MatchRecorder.replay(catalog, record);
    final isComplete = recorder?.steps.length == record.actions.length + 1;
    final result = match.status == 'active'
        ? null
        : MatchResult(
            winner: match.winnerSeat,
            reason: match.endReason,
            turns: isComplete ? recorder!.state.turnNumber : 0,
          );
    MatchProblem changed(String text) => MatchProblem(
      step: math.max(0, (recorder?.steps.length ?? 0) - 1),
      kind: .changed,
      text: text,
    );
    final startedAt = match.startedAt.millisecondsSinceEpoch;
    int at(int step) => step == 0 || step > times.length
        ? 0
        : (times[step - 1][0]! as DateTime).millisecondsSinceEpoch - startedAt;
    return MatchRecord(
      id: match.id,
      mode: match.mode,
      p1Handle: handles.single[0] as String? ?? 'Player 1',
      p2Handle: handles.single[1] as String? ?? 'Player 2',
      startedAt: startedAt,
      cards: cardsChecksum(catalog, [match.p1Deck, match.p2Deck]),
      record: record,
      steps: [
        for (final (i, step) in (recorder?.steps ?? const []).indexed)
          MatchStep(at: at(i), check: step.check, log: step.log),
      ],
      problems: [
        ...?recorder?.problems,
        if (match.packVersion != packVersion)
          changed(
            'Played with version ${match.packVersion} of the cards, and this '
            'log was made with version $packVersion.',
          ),
        if (recorder == null)
          changed('The match cannot begin with the cards of today.')
        else if (isComplete && !(result?.fits(recorder.state) ?? true))
          changed(
            'The match ended with ${match.winnerSeat?.name ?? 'nobody'} as the '
            'winner, but not when it is played again.',
          ),
      ],
      result: result,
    );
  }

  /// The IDs of all matches, from the oldest to the newest.
  Future<List<String>> listIds() async {
    final rows = await _pool.execute(
      'SELECT id::text FROM matches ORDER BY started_at, id',
    );
    return [for (final row in rows) row[0]! as String];
  }

  /// Persists one authoritative action row.
  Future<void> appendAction({
    required String matchId,
    required int seq,
    required PlayerSeat actor,
    required GameAction action,
    required DateTime createdAt,
  }) => _pool.execute(
    Sql.named('''
INSERT INTO match_actions (match_id, seq, actor_seat, action_jsonb, created_at)
VALUES (@matchId:uuid, @seq, @actor, @action:jsonb, @createdAt:timestamptz)'''),
    parameters: {
      'matchId': matchId,
      'seq': seq,
      'actor': actor.name,
      'action': action.toJson(),
      'createdAt': createdAt.toUtc(),
    },
  );

  /// Marks an active match as finished. Returns `true` only on the transition
  /// from `active` to `finished`, ensuring rating updates run once.
  Future<bool> finishMatch({
    required String matchId,
    required PlayerSeat winnerSeat,
    required EndReason endReason,
    required DateTime endedAt,
  }) async {
    if (!isUuid(matchId)) {
      return false;
    }
    final result = await _pool.execute(
      Sql.named('''
UPDATE matches
SET status = 'finished',
  winner_seat = @winner,
  end_reason = @reason,
  ended_at = @endedAt:timestamptz
WHERE id = @id:uuid AND status = 'active' '''),
      parameters: {
        'id': matchId,
        'winner': winnerSeat.name,
        'reason': endReason.name,
        'endedAt': endedAt.toUtc(),
      },
    );
    return result.affectedRows == 1;
  }

  /// The IDs of all matches that are still being played.
  Future<List<String>> listActiveIds() async {
    final rows = await _pool.execute(
      "SELECT id::text FROM matches WHERE status = 'active'",
    );
    return [for (final row in rows) row[0]! as String];
  }

  /// Ends an active match that nobody won.
  Future<void> abandonMatch(String matchId, {required DateTime endedAt}) =>
      _pool.execute(
        Sql.named('''
UPDATE matches SET status = 'finished', ended_at = @endedAt:timestamptz
WHERE id = @id:uuid AND status = 'active' '''),
        parameters: {'id': matchId, 'endedAt': endedAt.toUtc()},
      );

  /// Lists recent finished matches participated in by [accountId].
  Future<List<ReplaySummaryDto>> listCompletedForPlayer(
    String accountId, {
    int limit = 50,
  }) async {
    if (!isUuid(accountId)) {
      return const [];
    }
    final rows = await _pool.execute(
      Sql.named('''
SELECT m.id::text,
  coalesce(p1.handle, 'Player 1'),
  coalesce(p2.handle, 'Player 2'),
  m.winner_seat,
  m.end_reason,
  (SELECT count(*)::int FROM match_actions a WHERE a.match_id = m.id),
  m.started_at,
  m.ended_at
FROM matches m
LEFT JOIN player_profiles p1 ON p1.account_id = m.p1_account_id
LEFT JOIN player_profiles p2 ON p2.account_id = m.p2_account_id
WHERE m.status = 'finished'
  AND (m.p1_account_id = @accountId:uuid OR m.p2_account_id = @accountId:uuid)
ORDER BY m.ended_at DESC NULLS LAST, m.started_at DESC
LIMIT @limit'''),
      parameters: {'accountId': accountId, 'limit': limit},
    );
    return [
      for (final row in rows)
        ReplaySummaryDto(
          matchId: row[0]! as String,
          p1Handle: row[1]! as String,
          p2Handle: row[2]! as String,
          winnerSeat: row[3] == null
              ? null
              : PlayerSeat.fromName(row[3]! as String),
          endReason: row[4] == null
              ? null
              : EndReason.fromName(row[4]! as String),
          actionCount: row[5]! as int,
          startedAt: (row[6]! as DateTime).toUtc(),
          endedAt: (row[7] as DateTime?)?.toUtc(),
        ),
    ];
  }

  /// How the matches of [accountId] that somebody won ended for them, the newest
  /// first. Of the opponent's deck, only the Leader is told, which they saw. The
  /// arena is left out, because its decks are no decks of the player.
  Future<List<PlayedResult>> listResultsForPlayer(
    String accountId, {
    int limit = PlayedResult.maxCount,
  }) async {
    if (!isUuid(accountId)) {
      return const [];
    }
    // Who goes first is always the first choice of a match.
    final rows = await _pool.execute(
      Sql.named('''
SELECT m.id::text,
  m.mode,
  m.started_at,
  CASE WHEN m.p1_account_id = @accountId:uuid THEN 'p1' ELSE 'p2' END,
  m.winner_seat,
  m.p1_deck_jsonb->>'leaderId',
  m.p2_deck_jsonb->>'leaderId',
  CASE WHEN m.p1_account_id = @accountId:uuid
    THEN m.p1_deck_jsonb->>'name' ELSE m.p2_deck_jsonb->>'name' END,
  a.actor_seat,
  CASE WHEN a.action_jsonb->>'kind' = 'chooseTurnOrder'
    THEN (a.action_jsonb->>'goFirst')::boolean END
FROM matches m
LEFT JOIN LATERAL (
  SELECT actor_seat, action_jsonb FROM match_actions
  WHERE match_id = m.id ORDER BY seq LIMIT 1
) a ON true
WHERE m.status = 'finished'
  AND m.winner_seat IS NOT NULL
  AND m.mode <> 'arena'
  AND (m.p1_account_id = @accountId:uuid OR m.p2_account_id = @accountId:uuid)
ORDER BY m.started_at DESC, m.id
LIMIT @limit'''),
      parameters: {'accountId': accountId, 'limit': limit},
    );
    return [
      for (final row in rows)
        PlayedResult(
          id: row[0]! as String,
          mode: row[1]! as String,
          startedAt: (row[2]! as DateTime).millisecondsSinceEpoch,
          deckName: row[7] as String? ?? 'Deck',
          leaderId: (row[3] == 'p1' ? row[5] : row[6])! as String,
          opponentLeaderId: (row[3] == 'p1' ? row[6] : row[5])! as String,
          wentFirst: switch (row[9]) {
            // Whoever chose to go first did, and so did the opponent of
            // whoever chose not to.
            final bool goFirst => (row[8] == row[3]) == goFirst,
            _ => null,
          },
          won: row[4] == row[3],
        ),
    ];
  }

  /// Lists active matches that allow spectators, newest first.
  ///
  /// [limit] is clamped to `1..100`.
  Future<List<LiveMatchSummaryDto>> listLiveMatches({int limit = 25}) async {
    final clamped = limit.clamp(1, 100);
    final rows = await _pool.execute(
      Sql.named('''
SELECT m.id::text,
  m.mode,
  coalesce(p1.handle, 'Player 1'),
  coalesce(p2.handle, 'Player 2'),
  (SELECT count(*)::int FROM match_actions a WHERE a.match_id = m.id),
  m.started_at
FROM matches m
LEFT JOIN player_profiles p1 ON p1.account_id = m.p1_account_id
LEFT JOIN player_profiles p2 ON p2.account_id = m.p2_account_id
WHERE m.status = 'active' AND m.allow_spectators = true
ORDER BY m.started_at DESC, m.id ASC
LIMIT @limit'''),
      parameters: {'limit': clamped},
    );
    return [
      for (final row in rows)
        LiveMatchSummaryDto(
          matchId: row[0]! as String,
          mode: row[1]! as String,
          p1Handle: row[2]! as String,
          p2Handle: row[3]! as String,
          actionCount: row[4]! as int,
          startedAt: (row[5]! as DateTime).toUtc(),
        ),
    ];
  }

  /// The names of those that [accountIds] have an active match against.
  Future<Map<String, String>> findActiveOpponents(
    Iterable<String> accountIds,
  ) async {
    final ids = accountIds.where(isUuid).toSet().toList();
    if (ids.isEmpty) {
      return const {};
    }
    final rows = await _pool.execute(
      Sql.named('''
SELECT m.p1_account_id::text,
  m.p2_account_id::text,
  coalesce(p1.handle, 'Player 1'),
  coalesce(p2.handle, 'Player 2')
FROM matches m
LEFT JOIN player_profiles p1 ON p1.account_id = m.p1_account_id
LEFT JOIN player_profiles p2 ON p2.account_id = m.p2_account_id
WHERE m.status = 'active'
  AND (m.p1_account_id = ANY(@ids:_text::uuid[])
    OR m.p2_account_id = ANY(@ids:_text::uuid[]))
ORDER BY m.started_at, m.id'''),
      parameters: {'ids': ids},
    );
    return {
      for (final row in rows) ...{
        if (ids.contains(row[0])) row[0]! as String: row[3]! as String,
        if (ids.contains(row[1])) row[1]! as String: row[2]! as String,
      },
    };
  }

  /// Returns the most recent active match for [accountId], or `null` if none.
  Future<ActiveMatchSummaryDto?> findActiveMatchForAccount(
    String accountId,
  ) async {
    if (!isUuid(accountId)) {
      return null;
    }
    final rows = await _pool.execute(
      Sql.named('''
SELECT m.id::text,
  m.mode,
  m.p1_account_id::text,
  coalesce(p1.handle, 'Player 1'),
  coalesce(p2.handle, 'Player 2'),
  m.started_at
FROM matches m
LEFT JOIN player_profiles p1 ON p1.account_id = m.p1_account_id
LEFT JOIN player_profiles p2 ON p2.account_id = m.p2_account_id
WHERE m.status = 'active'
  AND (m.p1_account_id = @accountId:uuid OR m.p2_account_id = @accountId:uuid)
ORDER BY m.started_at DESC, m.id ASC
LIMIT 1'''),
      parameters: {'accountId': accountId},
    );
    if (rows.isEmpty) {
      return null;
    }
    final row = rows.single;
    final isP1 = (row[2]! as String) == accountId;
    return ActiveMatchSummaryDto(
      matchId: row[0]! as String,
      seat: isP1 ? .p1 : .p2,
      mode: row[1]! as String,
      opponentHandle: (isP1 ? row[4] : row[3])! as String,
      startedAt: (row[5]! as DateTime).toUtc(),
    );
  }
}

MatchRow _matchFromRow(ResultRow row) => MatchRow(
  id: row[0]! as String,
  mode: row[1]! as String,
  p1AccountId: row[2]! as String,
  p2AccountId: row[3]! as String,
  seed: row[4]! as int,
  packVersion: row[5]! as String,
  p1Deck: DeckList.fromJson(Map<String, Object?>.from(row[6]! as Map)),
  p2Deck: DeckList.fromJson(Map<String, Object?>.from(row[7]! as Map)),
  allowSpectators: row[8]! as bool,
  status: row[9]! as String,
  winnerSeat: row[10] == null ? null : PlayerSeat.fromName(row[10]! as String),
  endReason: row[11] == null ? null : EndReason.fromName(row[11]! as String),
  startedAt: (row[12]! as DateTime).toUtc(),
  endedAt: (row[13] as DateTime?)?.toUtc(),
  allowCoach: row[14]! as bool,
  coachedSeats: {if (row[15]! as bool) .p1, if (row[16]! as bool) .p2},
  terms: row[17]! as bool
      ? MatchTerms(
          choosers: PlayerSeat.values.toSet(),
          choosersPlace: row[18]! as bool,
          placesAtOnce: row[21]! as bool,
          choosersOrder: row[22]! as bool,
          splitsEnds: !(row[23]! as bool),
          skipsWhenFull: !(row[24]! as bool),
        )
      : const MatchTerms(splitsEnds: true, skipsWhenFull: true),
  endsAt: (row[19] as DateTime?)?.toUtc(),
  lastTurn: row[20] as int?,
);
