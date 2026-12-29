import 'package:corsair_core/corsair_core.dart';
import 'package:meta/meta.dart';
import 'package:postgres/postgres.dart';

/// The latest run of a player in the online arena, as it is stored.
@immutable
class const ArenaRow({
  required final String accountId,
  required final String runId,
  required final ArenaRun run,
  final int? best,

  /// Since when the player has been looking for an opponent, if they are.
  final DateTime? waitingSince,

  /// When their app last asked for one.
  final DateTime? askedAt,

  /// The match whose result does not count in [run] yet.
  final String? matchId,
}) {
  /// This row with another run, for a player who does not look for an opponent.
  ArenaRow withRun(ArenaRun run, {required int? best, String? matchId}) =>
      ArenaRow(
        accountId: accountId,
        runId: runId,
        run: run,
        best: best,
        matchId: matchId,
      );
}

/// How a match in the arena stands for one of its players. `hasWon` is `null` if
/// nobody has won it.
typedef ArenaMatchEnd = ({bool isOver, bool? hasWon});

/// Persistence layer for `arena_runs`.
class ArenaRepository(final Pool<void> _pool) {
  /// Runs [action] in a transaction.
  Future<T> runTx<T>(Future<T> Function(TxSession tx) action) =>
      _pool.runTx(action);

  /// The run of [accountId], which nobody else changes until the end of [tx].
  Future<ArenaRow?> load(TxSession tx, String accountId) async {
    final rows = await tx.execute(
      Sql.named('''
SELECT account_id::text, run_id::text, run_jsonb, best_wins, waiting_since,
  asked_at, match_id::text
FROM arena_runs WHERE account_id = @id:uuid
FOR UPDATE'''),
      parameters: {'id': accountId},
    );
    return rows.isEmpty ? null : _fromRow(rows.single);
  }

  /// Stores the first run of [accountId], unless another request was faster.
  Future<void> insert(TxSession tx, String accountId, ArenaRun run) =>
      tx.execute(
        Sql.named('''
INSERT INTO arena_runs (account_id, run_jsonb) VALUES (@id:uuid, @run:jsonb)
ON CONFLICT (account_id) DO NOTHING'''),
        parameters: {'id': accountId, 'run': run.toJson()},
      );

  /// Puts a new [run] in the place of the last one of [accountId], whose [best]
  /// result so far stays.
  Future<void> replace(
    TxSession tx,
    String accountId,
    ArenaRun run, {
    required int? best,
  }) => tx.execute(
    Sql.named('''
UPDATE arena_runs
SET run_id = gen_random_uuid(), run_jsonb = @run:jsonb,
  best_wins = @best:integer, waiting_since = NULL,
  asked_at = NULL, match_id = NULL
WHERE account_id = @id:uuid'''),
    parameters: {'id': accountId, 'run': run.toJson(), 'best': best},
  );

  /// Stores all of [row].
  Future<void> save(TxSession tx, ArenaRow row) => tx.execute(
    Sql.named('''
UPDATE arena_runs
SET run_jsonb = @run:jsonb, best_wins = @best:integer,
  waiting_since = @since:timestamptz, asked_at = @asked:timestamptz,
  match_id = @matchId:uuid
WHERE account_id = @id:uuid'''),
    parameters: {
      'id': row.accountId,
      'run': row.run.toJson(),
      'best': row.best,
      'since': row.waitingSince?.toUtc(),
      'asked': row.askedAt?.toUtc(),
      'matchId': row.matchId,
    },
  );

  /// How the match with [matchId] stands for [accountId].
  Future<ArenaMatchEnd> matchEnd(
    TxSession tx, {
    required String matchId,
    required String accountId,
  }) async {
    final rows = await tx.execute(
      Sql.named('''
SELECT status = 'finished',
  CASE winner_seat
    WHEN 'p1' THEN p1_account_id WHEN 'p2' THEN p2_account_id
  END = @accountId:uuid
FROM matches WHERE id = @id:uuid'''),
      parameters: {'id': matchId, 'accountId': accountId},
    );
    return rows.isEmpty
        ? (isOver: true, hasWon: null)
        : (isOver: rows.single[0]! as bool, hasWon: rows.single[1] as bool?);
  }

  /// Those who wait for an opponent like [row], the best one first: with as many
  /// wins, then with as many losses, then who has waited longest.
  ///
  /// For each [step] that one of the two has waited until [now], their wins may
  /// differ by one more. Nobody counts who has not asked since [askedAfter].
  Future<List<ArenaRow>> findOpponents(
    TxSession tx,
    ArenaRow row, {
    required DateTime now,
    required DateTime askedAfter,
    required Duration step,
  }) async {
    final rows = await tx.execute(
      Sql.named('''
SELECT account_id::text, run_id::text, run_jsonb, best_wins, waiting_since,
  asked_at, match_id::text
FROM arena_runs
WHERE waiting_since IS NOT NULL
  AND asked_at >= @askedAfter:timestamptz
  AND account_id <> @id:uuid
  AND account_id IN (SELECT id FROM accounts WHERE disabled_at IS NULL)
  AND abs((run_jsonb->>'wins')::integer - @wins:integer) <= floor(
    extract(epoch FROM
      @now:timestamptz - least(waiting_since, @since:timestamptz)
    ) / @step:integer
  )
ORDER BY abs((run_jsonb->>'wins')::integer - @wins:integer),
  abs((run_jsonb->>'losses')::integer - @losses:integer),
  waiting_since, account_id
LIMIT 20
FOR UPDATE'''),
      parameters: {
        'id': row.accountId,
        'wins': row.run.wins,
        'losses': row.run.losses,
        'now': now.toUtc(),
        'since': (row.waitingSince ?? now).toUtc(),
        'askedAfter': askedAfter.toUtc(),
        'step': step.inSeconds,
      },
    );
    return [for (final row in rows) _fromRow(row)];
  }
}

ArenaRow _fromRow(ResultRow row) => ArenaRow(
  accountId: row[0]! as String,
  runId: row[1]! as String,
  run: ArenaRun.fromJson(Map<String, Object?>.from(row[2]! as Map)),
  best: row[3] as int?,
  waitingSince: (row[4] as DateTime?)?.toUtc(),
  askedAt: (row[5] as DateTime?)?.toUtc(),
  matchId: row[6] as String?,
);
