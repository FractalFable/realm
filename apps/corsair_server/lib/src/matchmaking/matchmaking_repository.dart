import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:postgres/postgres.dart';
import 'package:realm_protocol/realm_protocol.dart';

import '../db/uuid.dart';
import '../matches/match_repository.dart';

/// Persistence layer for the Casual/Ranked matchmaking queue.
class MatchmakingRepository(final Pool<void> _pool) {
  /// Enqueues [accountId] or immediately pairs them with the closest-MMR
  /// compatible opponent waiting in the same [mode].
  Future<ApiResult<MatchmakingStatusDto>> enqueue({
    required String accountId,
    required QueueMode mode,
    required DeckList deck,
    required int mmr,
    required DateTime now,
    required Future<ApiResult<MatchRow>> Function(
      TxSession tx, {
      required String p1AccountId,
      required DeckList p1Deck,
      required String p2AccountId,
      required DeckList p2Deck,
    })
    createMatchInTx,
  }) => _pool.runTx((tx) async {
    await MatchRepository.lockStarts(tx);
    if (await MatchRepository.whyRemoved(tx, [accountId]) case final error?) {
      return Err(error);
    }
    if (await MatchRepository.arePlaying(tx, [accountId])) {
      return Err(
        ApiError(
          code: .conflict,
          message:
              'Finish or rejoin your active match before starting another.',
        ),
      );
    }
    final opponentRows = await tx.execute(
      Sql.named('''
SELECT account_id::text, deck_jsonb, enqueued_at
FROM matchmaking_queue
WHERE mode = @mode
  AND matched_match_id IS NULL
  AND account_id <> @accountId:uuid
  AND account_id IN (SELECT id FROM accounts WHERE disabled_at IS NULL)
ORDER BY abs(mmr - @mmr) ASC, enqueued_at ASC
LIMIT 1
FOR UPDATE SKIP LOCKED'''),
      parameters: {'mode': mode.name, 'accountId': accountId, 'mmr': mmr},
    );

    if (opponentRows.isNotEmpty) {
      final opp = opponentRows.single;
      final opponentAccountId = opp[0]! as String;
      final opponentDeck = DeckList.fromJson(
        Map<String, Object?>.from(opp[1]! as Map),
      );

      final matchResult = await createMatchInTx(
        tx,
        p1AccountId: opponentAccountId,
        p1Deck: opponentDeck,
        p2AccountId: accountId,
        p2Deck: deck,
      );
      final MatchRow match;
      switch (matchResult) {
        case Err(:final error):
          return Err(error);
        case Ok(:final value):
          match = value;
      }

      await tx.execute(
        Sql.named('''
UPDATE matchmaking_queue
SET matched_match_id = @matchId:uuid
WHERE account_id = @opponentId:uuid'''),
        parameters: {'matchId': match.id, 'opponentId': opponentAccountId},
      );

      await tx.execute(
        Sql.named('''
INSERT INTO matchmaking_queue (
  account_id, mode, deck_jsonb, mmr, enqueued_at, matched_match_id
)
VALUES (
  @accountId:uuid, @mode, @deck:jsonb, @mmr, @now:timestamptz, @matchId:uuid
)
ON CONFLICT (account_id) DO UPDATE
SET mode = excluded.mode,
  deck_jsonb = excluded.deck_jsonb,
  mmr = excluded.mmr,
  enqueued_at = excluded.enqueued_at,
  matched_match_id = excluded.matched_match_id'''),
        parameters: {
          'accountId': accountId,
          'mode': mode.name,
          'deck': deck.toJson(),
          'mmr': mmr,
          'now': now.toUtc(),
          'matchId': match.id,
        },
      );

      return Ok(
        MatchmakingStatusDto(
          inQueue: false,
          mode: mode,
          matchedMatchId: match.id,
          queuedAt: now.toUtc(),
        ),
      );
    }

    await tx.execute(
      Sql.named('''
INSERT INTO matchmaking_queue (
  account_id, mode, deck_jsonb, mmr, enqueued_at, matched_match_id
)
VALUES (
  @accountId:uuid, @mode, @deck:jsonb, @mmr, @now:timestamptz, NULL
)
ON CONFLICT (account_id) DO UPDATE
SET mode = excluded.mode,
  deck_jsonb = excluded.deck_jsonb,
  mmr = excluded.mmr,
  enqueued_at = excluded.enqueued_at,
  matched_match_id = NULL'''),
      parameters: {
        'accountId': accountId,
        'mode': mode.name,
        'deck': deck.toJson(),
        'mmr': mmr,
        'now': now.toUtc(),
      },
    );

    return Ok(
      MatchmakingStatusDto(inQueue: true, mode: mode, queuedAt: now.toUtc()),
    );
  });

  /// Cancels any unmatched matchmaking entry for [accountId].
  Future<void> cancel(String accountId) async {
    if (!isUuid(accountId)) {
      return;
    }
    await _pool.execute(
      Sql.named('''
DELETE FROM matchmaking_queue
WHERE account_id = @id:uuid AND matched_match_id IS NULL'''),
      parameters: {'id': accountId},
    );
  }

  /// The decks of everyone who still waits for an opponent, by account ID.
  Future<Map<String, DeckList>> waitingDecks() async {
    final rows = await _pool.execute('''
SELECT account_id::text, deck_jsonb FROM matchmaking_queue
WHERE matched_match_id IS NULL''');
    return {
      for (final row in rows)
        row[0]! as String: DeckList.fromJson(
          Map<String, Object?>.from(row[1]! as Map),
        ),
    };
  }

  /// Returns the current matchmaking status for [accountId].
  Future<MatchmakingStatusDto> status(String accountId) async {
    if (!isUuid(accountId)) {
      return const MatchmakingStatusDto(inQueue: false);
    }
    final rows = await _pool.execute(
      Sql.named('''
SELECT q.mode, q.enqueued_at, q.matched_match_id::text, m.status
FROM matchmaking_queue q
LEFT JOIN matches m ON m.id = q.matched_match_id
WHERE q.account_id = @id:uuid'''),
      parameters: {'id': accountId},
    );
    if (rows.isEmpty) {
      return const MatchmakingStatusDto(inQueue: false);
    }
    final row = rows.single;
    final mode = QueueMode.fromName(row[0]! as String);
    final queuedAt = (row[1]! as DateTime).toUtc();
    final matchedId = row[2] as String?;
    final matchStatus = row[3] as String?;
    if (matchedId != null && matchStatus == 'finished') {
      return const MatchmakingStatusDto(inQueue: false);
    }
    return MatchmakingStatusDto(
      inQueue: matchedId == null,
      mode: mode,
      matchedMatchId: matchedId,
      queuedAt: queuedAt,
    );
  }
}
