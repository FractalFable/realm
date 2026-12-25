import 'package:postgres/postgres.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../../db/uuid.dart';
import '../../venue_code/repositories/venue_code_repository.dart';

/// Stores in Postgres which songs guests want to hear.
class SongRepository(final Pool<void> _database) {
  static const _counts =
      'requested_at > now() - make_interval(secs => @lifetime:int4)';
  static final _lifetime = {'lifetime': songRequestLifetime.inSeconds};

  /// In small letters, also those that a database without a language does not
  /// know, such as in "Šank".
  static String _folded(String text) => 'lower($text COLLATE "und-x-icu")';

  /// Adds [song] for the table with this [code], unless it waits for that one
  /// already. Returns whether it did.
  ///
  /// [checkVenueCode] sees the venue's code, if there is one yet, and says
  /// whether the guest may ask with theirs. It is not asked about a song that is
  /// there already, or if `null`.
  Future<ApiResult<bool>> add(
    TableCode code,
    SongDto song, {
    required ApiError? Function(VenueCode? now)? checkVenueCode,
  }) => _database.runTx((tx) async {
    // One request at a time for each table, so that the limit holds.
    final tables = await tx.execute(
      Sql.named('''
SELECT id::text FROM venue_tables WHERE code = @code FOR NO KEY UPDATE'''),
      parameters: {'code': code.value},
    );
    if (tables.isEmpty) {
      return Err(_noTable);
    }
    final table = tables.single.first! as String;
    final counted = await tx.execute(
      Sql.named('''
SELECT count(*), count(*) FILTER (
  WHERE ${_folded('title')} = ${_folded('@title:text')}
    AND ${_folded('artist')} IS NOT DISTINCT FROM ${_folded('@artist:text')}
)
FROM song_requests
WHERE table_id = @table:uuid AND status = 'waiting' AND $_counts'''),
      parameters: {
        'table': table,
        'title': song.title,
        'artist': song.artist,
        ..._lifetime,
      },
    );
    final [waiting as int, same as int] = counted.single;
    if (same > 0) {
      return const Ok(false);
    }
    if (checkVenueCode != null) {
      final now = await VenueCodeRepository.read(tx);
      if (checkVenueCode(now?.code) case final error?) {
        return Err(error);
      }
    }
    if (waiting >= maxWaitingSongs) {
      return Err(_tooManyWaiting);
    }
    // Nobody needs the old ones any more.
    await tx.execute(
      Sql.named('DELETE FROM song_requests WHERE NOT ($_counts)'),
      parameters: _lifetime,
    );
    await tx.execute(
      Sql.named('''
INSERT INTO song_requests (table_id, title, artist)
VALUES (@table:uuid, @title:text, @artist:text)'''),
      parameters: {'table': table, 'title': song.title, 'artist': song.artist},
    );
    return const Ok(true);
  });

  /// What the table with this [code] has asked for, newest first.
  Future<ApiResult<MySongsDto>> at(TableCode code) async {
    final rows = await _database.execute(
      Sql.named('''
SELECT s.title, s.artist, s.status FROM venue_tables t
LEFT JOIN song_requests s ON s.table_id = t.id AND s.$_counts
WHERE t.code = @code
ORDER BY s.requested_at DESC, s.id'''),
      parameters: {'code': code.value, ..._lifetime},
    );
    return rows.isEmpty
        ? Err(_noTable)
        : Ok(
            MySongsDto([
              for (final row in rows)
                if (row[0] case final String title)
                  MySongDto(
                    song: SongDto(title: title, artist: row[1] as String?),
                    status: .fromName(row[2]! as String),
                  ),
            ]),
          );
  }

  /// What all tables have asked for, oldest first.
  Future<SongRequestListDto> all() async {
    final rows = await _database.execute(
      Sql.named('''
SELECT s.id::text, s.title, s.artist, s.status, s.requested_at,
  t.name::text, t.zone::text
FROM song_requests s JOIN venue_tables t ON t.id = s.table_id
WHERE s.$_counts
ORDER BY s.requested_at, s.id'''),
      parameters: _lifetime,
    );
    return SongRequestListDto([
      for (final row in rows)
        SongRequestDto(
          id: row[0]! as String,
          song: SongDto(title: row[1]! as String, artist: row[2] as String?),
          status: .fromName(row[3]! as String),
          requestedAt: row[4]! as DateTime,
          table: GuestTableDto(
            name: row[5]! as String,
            zone: row[6] as String?,
          ),
        ),
    ]);
  }

  /// Says what becomes of a song. Returns whether that is new.
  Future<ApiResult<bool>> setStatus(String id, SongRequestStatus status) async {
    if (!isUuid(id)) {
      return Err(_notFound);
    }
    final rows = await _database.execute(
      Sql.named('''
WITH found AS (
  SELECT id, status FROM song_requests
  WHERE id = @id:uuid AND $_counts FOR UPDATE
), changed AS (
  UPDATE song_requests s SET status = @status:text FROM found f
  WHERE s.id = f.id AND f.status <> @status:text
  RETURNING 1
)
SELECT EXISTS (SELECT 1 FROM changed) FROM found'''),
      parameters: {'id': id, 'status': status.name, ..._lifetime},
    );
    return rows.isEmpty ? Err(_notFound) : Ok(rows.single.first! as bool);
  }
}

final _noTable = ApiError(
  code: .notFound,
  message: 'This code does not belong to a table any more.',
);
final _tooManyWaiting = ApiError(
  code: .conflict,
  message: 'This table waits for $maxWaitingSongs songs already.',
  fieldErrors: const {'song': 'tooMany'},
);
final _notFound = ApiError(code: .notFound, message: 'No such song request.');
