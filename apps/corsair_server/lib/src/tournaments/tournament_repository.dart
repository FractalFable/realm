import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:meta/meta.dart';
import 'package:postgres/postgres.dart';

import '../db/uuid.dart';

/// Somebody who has signed up for a tournament, with the deck they play.
typedef TournamentEntry = ({String accountId, DeckList deck});

/// A tournament as it is stored.
@immutable
class const TournamentRow({
  required final String id,
  required final String name,
  required final TournamentStatus status,
  required final String hostAccountId,
  required final int? bracketSize,

  /// `null` until it starts.
  required final Tournament? tournament,

  /// Who has signed up, by their number.
  required final Map<int, TournamentEntry> players,

  /// The format that the decks have to fit when it starts, or `null` if every
  /// deck is allowed, as in those from before there were formats.
  required final String? formatId,
}) {
  /// The number of [accountId], or `null` if they have not signed up.
  int? numberOf(String accountId) => players.entries
      .where((entry) => entry.value.accountId == accountId)
      .firstOrNull
      ?.key;

  /// Whether [accountId] plays in it, or will.
  bool isPlayedBy(String accountId) {
    final number = numberOf(accountId);
    return number != null &&
        switch (status) {
          .signUp => true,
          .running => !tournament!.player(number).isOut,
          _ => false,
        };
  }

  /// This row with other values.
  TournamentRow copyWith({TournamentStatus? status, Tournament? tournament}) =>
      TournamentRow(
        id: id,
        name: name,
        status: status ?? this.status,
        hostAccountId: hostAccountId,
        bracketSize: bracketSize,
        tournament: tournament ?? this.tournament,
        players: players,
        formatId: formatId,
      );
}

/// Persistence layer for `tournaments` and `tournament_players`.
class TournamentRepository(final Pool<void> _pool) {
  /// Runs [action] in a transaction.
  Future<T> runTx<T>(Future<T> Function(TxSession tx) action) =>
      _pool.runTx(action);

  static const _columns = '''
id::text, name, status, host_account_id::text, bracket_size, tournament_jsonb,
format_id''';

  /// The tournament with [id], which nobody else changes until the end of [tx].
  Future<TournamentRow?> load(TxSession tx, String id) async {
    if (!isUuid(id)) {
      return null;
    }
    final rows = await tx.execute(
      Sql.named(
        'SELECT $_columns FROM tournaments WHERE id = @id:uuid FOR UPDATE',
      ),
      parameters: {'id': id},
    );
    return (await _withPlayers(tx, rows)).firstOrNull;
  }

  /// Those that are open, the oldest first, and then the last [finished] ones.
  Future<List<TournamentRow>> list({int finished = 20}) =>
      _pool.run((session) async {
        final open = await session.execute('''
SELECT $_columns FROM tournaments WHERE status IN ('signUp', 'running')
ORDER BY created_at, id''');
        final over = await session.execute(
          Sql.named('''
SELECT $_columns FROM tournaments WHERE status = 'finished'
ORDER BY changed_at DESC, id LIMIT @limit'''),
          parameters: {'limit': finished},
        );
        return await _withPlayers(session, [...open, ...over]);
      });

  /// Those that are open, as [tx] sees them.
  Future<List<TournamentRow>> listOpen(TxSession tx) async =>
      await _withPlayers(
        tx,
        await tx.execute('''
SELECT $_columns FROM tournaments WHERE status IN ('signUp', 'running')
ORDER BY created_at, id'''),
      );

  /// The IDs of all that are running.
  Future<List<String>> listRunning() async {
    final rows = await _pool.execute(
      "SELECT id::text FROM tournaments WHERE status = 'running'",
    );
    return [for (final row in rows) row[0]! as String];
  }

  Future<List<TournamentRow>> _withPlayers(
    Session session,
    List<ResultRow> rows,
  ) async {
    if (rows.isEmpty) {
      return const [];
    }
    final entries = await session.execute(
      Sql.named('''
SELECT tournament_id::text, number, account_id::text, deck_jsonb
FROM tournament_players WHERE tournament_id = ANY(@ids:_uuid)
ORDER BY number'''),
      parameters: {
        'ids': [for (final row in rows) row[0]! as String],
      },
    );
    final players = <String, Map<int, TournamentEntry>>{};
    for (final row in entries) {
      (players[row[0]! as String] ??= {})[row[1]! as int] = (
        accountId: row[2]! as String,
        deck: DeckList.fromJson(Map<String, Object?>.from(row[3]! as Map)),
      );
    }
    return [
      for (final row in rows)
        TournamentRow(
          id: row[0]! as String,
          name: row[1]! as String,
          status: TournamentStatus.fromName(row[2]! as String),
          hostAccountId: row[3]! as String,
          bracketSize: row[4] as int?,
          tournament: switch (row[5]) {
            final Map<Object?, Object?> json => Tournament.fromJson(
              Map<String, Object?>.from(json),
            ),
            _ => null,
          },
          players: players[row[0]] ?? const {},
          formatId: row[6] as String?,
        ),
    ];
  }

  /// Stores a new tournament, and returns its ID.
  Future<String> insert(
    TxSession tx, {
    required String name,
    required String hostAccountId,
    required int? bracketSize,
    required String? formatId,
    required DateTime now,
  }) async {
    final rows = await tx.execute(
      Sql.named('''
INSERT INTO tournaments (
  name, status, host_account_id, bracket_size, format_id, created_at, changed_at
)
VALUES (
  @name, 'signUp', @host:uuid, @size:integer, @format:text, @now:timestamptz,
  @now:timestamptz
)
RETURNING id::text'''),
      parameters: {
        'name': name,
        'host': hostAccountId,
        'size': bracketSize,
        'format': formatId,
        'now': now.toUtc(),
      },
    );
    return rows.single[0]! as String;
  }

  /// Signs [accountId] up, or gives them another [deck].
  Future<void> putPlayer(
    TxSession tx,
    String id,
    String accountId,
    DeckList deck,
  ) async {
    final parameters = {'id': id, 'account': accountId, 'deck': deck.toJson()};
    final changed = await tx.execute(
      Sql.named('''
UPDATE tournament_players SET deck_jsonb = @deck:jsonb
WHERE tournament_id = @id:uuid AND account_id = @account:uuid'''),
      parameters: parameters,
    );
    if (changed.affectedRows > 0) {
      return;
    }
    await tx.execute(
      Sql.named('''
WITH next AS (
  UPDATE tournaments SET last_number = last_number + 1
  WHERE id = @id:uuid RETURNING last_number
)
INSERT INTO tournament_players (tournament_id, account_id, number, deck_jsonb)
SELECT @id:uuid, @account:uuid, last_number, @deck:jsonb FROM next'''),
      parameters: parameters,
    );
  }

  /// The matches that go on although one of their players is out of the
  /// tournament, with the account of that player.
  Future<List<({String matchId, String accountId})>> listLost() async {
    final rows = await _pool.execute('''
SELECT m.id::text, p.account_id::text
FROM matches m
JOIN tournaments t ON t.id = m.tournament_id
JOIN tournament_players p ON p.tournament_id = t.id
  AND p.account_id IN (m.p1_account_id, m.p2_account_id)
WHERE m.status = 'active' AND EXISTS (
  SELECT 1 FROM jsonb_array_elements(t.tournament_jsonb->'players') AS player
  WHERE (player->>'number')::integer = p.number
    AND (player->>'isOut')::boolean
)''');
    return [
      for (final row in rows)
        (matchId: row[0]! as String, accountId: row[1]! as String),
    ];
  }

  /// Takes the player with [number] off the list.
  Future<void> removePlayer(TxSession tx, String id, int number) => tx.execute(
    Sql.named('''
DELETE FROM tournament_players
WHERE tournament_id = @id:uuid AND number = @number'''),
    parameters: {'id': id, 'number': number},
  );

  /// Stores the status and the rounds of [row].
  Future<void> save(TxSession tx, TournamentRow row, {required DateTime now}) =>
      tx.execute(
        Sql.named('''
UPDATE tournaments
SET status = @status, tournament_jsonb = @tournament:jsonb,
  changed_at = @now:timestamptz
WHERE id = @id:uuid'''),
        parameters: {
          'id': row.id,
          'status': row.status.name,
          'tournament': row.tournament?.toJson(),
          'now': now.toUtc(),
        },
      );

  /// Cancels those that nobody has started since [cutoff], and returns how many.
  Future<int> cancelOlderThan(DateTime cutoff) async {
    final result = await _pool.execute(
      Sql.named('''
UPDATE tournaments SET status = 'cancelled'
WHERE status = 'signUp' AND created_at < @cutoff:timestamptz'''),
      parameters: {'cutoff': cutoff.toUtc()},
    );
    return result.affectedRows;
  }

  /// Whether the match with [matchId] is over, and the account that won it.
  Future<({bool isOver, String? winner})> matchEnd(
    TxSession tx,
    String matchId,
  ) async {
    final rows = await tx.execute(
      Sql.named('''
SELECT status = 'finished',
  CASE winner_seat
    WHEN 'p1' THEN p1_account_id WHEN 'p2' THEN p2_account_id
  END::text
FROM matches WHERE id = @id:uuid'''),
      parameters: {'id': matchId},
    );
    return rows.isEmpty
        ? (isOver: true, winner: null)
        : (isOver: rows.single[0]! as bool, winner: rows.single[1] as String?);
  }
}
