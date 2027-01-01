import 'dart:convert';

import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:postgres/postgres.dart';

/// How it went with a [PutSaveRequest].
sealed class PutSaveResult {
  const PutSaveResult();
}

/// The save is now as in [info].
final class const SavePut(final SaveInfoDto info) extends PutSaveResult;

/// Another device was faster, or has a newer version of the app.
final class const SaveMoved() extends PutSaveResult;

/// The account has no room for it.
final class const SaveTooMuch() extends PutSaveResult;

/// Stores what accounts keep for the devices of their players.
class SaveRepository(final Pool<void> _pool) {
  /// The saves of [accountId], the one that changed last at the end.
  Future<List<SaveInfoDto>> list(String accountId) async {
    final rows = await _pool.execute(
      Sql.named('''
SELECT name, revision, format, octet_length(data)
FROM account_saves
WHERE account_id = @account:uuid
ORDER BY revision'''),
      parameters: {'account': accountId},
    );
    return [
      for (final row in rows)
        SaveInfoDto(
          name: row[0]! as String,
          revision: row[1]! as int,
          format: row[2]! as int,
          size: row[3] as int?,
        ),
    ];
  }

  /// Those of [names] that [accountId] has or had, as many as fit into
  /// [maxBytes], and at least one.
  Future<List<SaveDto>> get(
    String accountId,
    List<String> names, {
    required int maxBytes,
  }) async {
    final rows = await _pool.execute(
      Sql.named('''
SELECT name, revision, format, data
FROM (
  SELECT *, sum(octet_length(data)) OVER in_order AS bytes,
    row_number() OVER in_order AS place
  FROM account_saves
  WHERE account_id = @account:uuid AND name = ANY(@names:_text)
  WINDOW in_order AS (ORDER BY revision)
) asked
WHERE place = 1 OR coalesce(bytes, 0) <= @most:int8'''),
      parameters: {'account': accountId, 'names': names, 'most': maxBytes},
    );
    return [
      for (final row in rows)
        SaveDto(
          name: row[0]! as String,
          revision: row[1]! as int,
          format: row[2]! as int,
          data: row[3] as String?,
        ),
    ];
  }

  /// Makes the change of [request], unless the save is not at its base any more.
  Future<PutSaveResult> put(
    String accountId,
    PutSaveRequest request, {
    required int maxCount,
    required int maxBytes,
  }) => _pool.runTx((tx) async {
    // One at a time for each player, because each gets a revision of its own. A
    // row that is not there yet can't be locked.
    await tx.execute(
      Sql.named(
        "SELECT pg_advisory_xact_lock(hashtext('corsair_saves:' || @account))",
      ),
      parameters: {'account': accountId},
    );
    final PutSaveRequest(:name, :base, :format, :data) = request;
    final before = await tx.execute(
      Sql.named('''
SELECT revision, format FROM account_saves
WHERE account_id = @account:uuid AND name = @name'''),
      parameters: {'account': accountId, 'name': name},
    );
    final (int revision, int known) = switch (before.firstOrNull) {
      final row? => (row[0]! as int, row[1]! as int),
      null => (0, 0),
    };
    if (revision != base || known > format) {
      return const SaveMoved();
    }
    final others = await tx.execute(
      Sql.named('''
SELECT count(data) FILTER (WHERE name <> @name),
  coalesce(sum(octet_length(data)) FILTER (WHERE name <> @name), 0)::int8,
  coalesce(max(revision), 0)
FROM account_saves
WHERE account_id = @account:uuid'''),
      parameters: {'account': accountId, 'name': name},
    );
    final row = others.single;
    final (count, bytes, last) = (
      row[0]! as int,
      row[1]! as int,
      row[2]! as int,
    );
    final size = data == null ? null : utf8.encode(data).length;
    if (size != null && (count >= maxCount || bytes + size > maxBytes)) {
      return const SaveTooMuch();
    }
    await tx.execute(
      Sql.named('''
INSERT INTO account_saves (account_id, name, revision, format, data)
VALUES (@account:uuid, @name, @revision:int8, @format:int4, @data:text)
ON CONFLICT (account_id, name) DO UPDATE
SET revision = excluded.revision,
  format = excluded.format,
  data = excluded.data,
  saved_at = excluded.saved_at'''),
      parameters: {
        'account': accountId,
        'name': name,
        'revision': last + 1,
        'format': format,
        'data': data,
      },
    );
    if (data == null) {
      // Or an account that deletes for ever would grow for ever. The newest row
      // stays, so that no revision comes twice.
      await tx.execute(
        Sql.named('''
DELETE FROM account_saves
WHERE account_id = @account:uuid AND data IS NULL AND revision <= (
  SELECT revision FROM account_saves
  WHERE account_id = @account:uuid AND data IS NULL
  ORDER BY revision DESC
  OFFSET @kept:int4 LIMIT 1
)'''),
        parameters: {'account': accountId, 'kept': maxCount},
      );
    }
    return SavePut(
      SaveInfoDto(name: name, revision: last + 1, format: format, size: size),
    );
  });
}
