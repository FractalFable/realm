import 'dart:math';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:postgres/postgres.dart';
import 'package:realm_protocol/realm_protocol.dart';

import '../db/uuid.dart';
import '../matches/match_repository.dart';

/// Persistence layer for multiplayer game rooms.
class RoomRepository(final Pool<void> _pool) {
  static const _codeAlphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  final Random _random = Random.secure();

  /// Lists public waiting/active rooms plus any waiting/active rooms that
  /// [accountId] hosts or joined. A room whose match is over is not active,
  /// even if the server stopped before it could say so in the room.
  Future<List<RoomSummaryDto>> listVisibleFor(String accountId) async {
    if (!isUuid(accountId)) {
      return const [];
    }
    final rows = await _pool.execute(
      Sql.named('''
SELECT r.id::text, r.code, r.title, r.visibility, r.status,
  coalesce(h.handle, 'Host'),
  g.handle,
  r.allow_spectators,
  r.match_id::text,
  r.created_at,
  r.host_account_id = @accountId:uuid,
  r.allow_coach,
  r.format_id
FROM rooms r
LEFT JOIN player_profiles h ON h.account_id = r.host_account_id
LEFT JOIN player_profiles g ON g.account_id = r.guest_account_id
LEFT JOIN matches m ON m.id = r.match_id
WHERE r.status IN ('waiting', 'active')
  AND m.status IS DISTINCT FROM 'finished'
  AND (
    r.visibility = 'publicRoom'
    OR r.host_account_id = @accountId:uuid
    OR r.guest_account_id = @accountId:uuid
  )
ORDER BY r.created_at DESC'''),
      parameters: {'accountId': accountId},
    );
    return [for (final row in rows) _summaryFromRow(row)];
  }

  /// Creates a new waiting room with a secure 6-character join code.
  Future<ApiResult<RoomSummaryDto>> create({
    required String hostAccountId,
    required String title,
    required RoomVisibility visibility,
    required DeckList hostDeck,
    required bool allowSpectators,
    required bool allowCoach,
    required String? formatId,
    required DateTime createdAt,
  }) => _pool.runTx((tx) async {
    await MatchRepository.lockStarts(tx);
    if (await MatchRepository.whyRemoved(tx, [hostAccountId])
        case final error?) {
      return Err(error);
    }
    for (var attempt = 0; attempt < 10; attempt++) {
      final code = _generateCode();
      final rows = await tx.execute(
        Sql.named('''
WITH inserted AS (
  INSERT INTO rooms (
    code, title, visibility, status, host_account_id, host_deck_jsonb,
    allow_spectators, allow_coach, format_id, created_at
  )
  VALUES (
    @code, @title, @visibility, 'waiting', @host:uuid, @deck:jsonb,
    @allowSpectators:boolean, @allowCoach:boolean, @formatId:text,
    @createdAt:timestamptz
  )
  ON CONFLICT (code) DO NOTHING
  RETURNING id, code, title, visibility, status, host_account_id,
    guest_account_id, allow_spectators, allow_coach, format_id, match_id,
    created_at
)
SELECT i.id::text, i.code, i.title, i.visibility, i.status,
  coalesce(h.handle, 'Host'),
  NULL::text,
  i.allow_spectators,
  i.match_id::text,
  i.created_at,
  true,
  i.allow_coach,
  i.format_id
FROM inserted i
LEFT JOIN player_profiles h ON h.account_id = i.host_account_id'''),
        parameters: {
          'code': code,
          'title': title,
          'visibility': visibility.name,
          'host': hostAccountId,
          'deck': hostDeck.toJson(),
          'allowSpectators': allowSpectators,
          'allowCoach': allowCoach,
          'formatId': formatId,
          'createdAt': createdAt.toUtc(),
        },
      );
      if (rows.isNotEmpty) {
        return Ok(_summaryFromRow(rows.single));
      }
    }
    throw StateError('Failed to allocate a unique room code.');
  });

  /// Joins a waiting room by [code] and atomically inserts the authoritative
  /// match row via [createMatchInTx].
  Future<ApiResult<RoomSummaryDto>> joinByCode({
    required String code,
    required String guestAccountId,
    required DeckList guestDeck,
    required Future<ApiResult<MatchRow>> Function(
      TxSession tx, {
      required String hostAccountId,
      required DeckList hostDeck,
      required String guestAccountId,
      required DeckList guestDeck,
      required bool allowSpectators,
      required bool allowCoach,
      required String? formatId,
    })
    createMatchInTx,
  }) => _pool.runTx((tx) async {
    await MatchRepository.lockStarts(tx);
    final rows = await tx.execute(
      Sql.named('''
SELECT id::text, code, title, visibility, status, host_account_id::text,
  host_deck_jsonb, allow_spectators, allow_coach, format_id
FROM rooms
WHERE code = @code
FOR UPDATE'''),
      parameters: {'code': code},
    );
    if (rows.isEmpty) {
      return Err(ApiError(code: .notFound, message: 'Room not found.'));
    }
    final row = rows.single;
    final roomId = row[0]! as String;
    final status = RoomStatus.fromName(row[4]! as String);
    final hostAccountId = row[5]! as String;
    final hostDeck = DeckList.fromJson(
      Map<String, Object?>.from(row[6]! as Map),
    );
    final allowSpectators = row[7]! as bool;
    final allowCoach = row[8]! as bool;
    final formatId = row[9] as String?;

    if (status != .waiting) {
      return Err(
        ApiError(
          code: .conflict,
          message: 'Room is no longer accepting players.',
        ),
      );
    }
    if (hostAccountId == guestAccountId) {
      return Err(
        ApiError(code: .badRequest, message: 'You cannot join your own room.'),
      );
    }
    final players = [hostAccountId, guestAccountId];
    if (await MatchRepository.whyRemoved(tx, players) case final error?) {
      return Err(error);
    }
    if (await MatchRepository.arePlaying(tx, players)) {
      return Err(
        ApiError(
          code: .conflict,
          message: 'One of you is in another match already.',
        ),
      );
    }

    final matchResult = await createMatchInTx(
      tx,
      hostAccountId: hostAccountId,
      hostDeck: hostDeck,
      guestAccountId: guestAccountId,
      guestDeck: guestDeck,
      allowSpectators: allowSpectators,
      allowCoach: allowCoach,
      formatId: formatId,
    );
    final MatchRow match;
    switch (matchResult) {
      case Err(:final error):
        return Err(error);
      case Ok(:final value):
        match = value;
    }

    final updated = await tx.execute(
      Sql.named('''
WITH updated AS (
  UPDATE rooms
  SET status = 'active',
    guest_account_id = @guest:uuid,
    match_id = @matchId:uuid
  WHERE id = @id:uuid
  RETURNING id, code, title, visibility, status, host_account_id,
    guest_account_id, allow_spectators, allow_coach, format_id, match_id,
    created_at
)
SELECT u.id::text, u.code, u.title, u.visibility, u.status,
  coalesce(h.handle, 'Host'),
  g.handle,
  u.allow_spectators,
  u.match_id::text,
  u.created_at,
  false,
  u.allow_coach,
  u.format_id
FROM updated u
LEFT JOIN player_profiles h ON h.account_id = u.host_account_id
LEFT JOIN player_profiles g ON g.account_id = u.guest_account_id'''),
      parameters: {'id': roomId, 'guest': guestAccountId, 'matchId': match.id},
    );
    return Ok(_summaryFromRow(updated.single));
  });

  /// Closes or leaves a waiting room owned by [accountId].
  Future<ApiResult<EmptyPayload>> leave({
    required String roomId,
    required String accountId,
  }) async {
    if (!isUuid(roomId)) {
      return Err(ApiError(code: .notFound, message: 'Room not found.'));
    }
    return await _pool.runTx((tx) async {
      final rows = await tx.execute(
        Sql.named('''
SELECT host_account_id::text, guest_account_id::text, status
FROM rooms
WHERE id = @id:uuid
FOR UPDATE'''),
        parameters: {'id': roomId},
      );
      if (rows.isEmpty) {
        return Err(ApiError(code: .notFound, message: 'Room not found.'));
      }
      final row = rows.single;
      final hostId = row[0]! as String;
      final guestId = row[1] as String?;
      final status = RoomStatus.fromName(row[2]! as String);
      if (hostId != accountId && guestId != accountId) {
        return Err(
          ApiError(
            code: .forbidden,
            message: 'You are not a member of this room.',
          ),
        );
      }
      if (status == .waiting) {
        await tx.execute(
          Sql.named('''
UPDATE rooms
SET status = 'finished'
WHERE id = @id:uuid'''),
          parameters: {'id': roomId},
        );
      }
      return const Ok(EmptyPayload());
    });
  }

  /// The host's deck and the format of every room that waits for a guest.
  Future<List<({String roomId, DeckList deck, String? formatId})>>
  waitingDecks() async {
    final rows = await _pool.execute('''
SELECT id::text, host_deck_jsonb, format_id FROM rooms
WHERE status = 'waiting' ''');
    return [
      for (final row in rows)
        (
          roomId: row[0]! as String,
          deck: DeckList.fromJson(Map<String, Object?>.from(row[1]! as Map)),
          formatId: row[2] as String?,
        ),
    ];
  }

  /// Closes a room that still waits for a guest.
  Future<void> closeWaiting(String roomId) => _pool.execute(
    Sql.named('''
UPDATE rooms SET status = 'finished'
WHERE id = @id:uuid AND status = 'waiting' '''),
    parameters: {'id': roomId},
  );

  /// Marks waiting rooms created before [cutoff] as finished and returns the
  /// number of expired rooms.
  Future<int> expireWaitingOlderThan(DateTime cutoff) async {
    final result = await _pool.execute(
      Sql.named('''
UPDATE rooms
SET status = 'finished'
WHERE id IN (
  SELECT id FROM rooms
  WHERE status = 'waiting' AND created_at < @cutoff:timestamptz
  FOR UPDATE SKIP LOCKED
)'''),
      parameters: {'cutoff': cutoff.toUtc()},
    );
    return result.affectedRows;
  }

  /// Marks any room associated with [matchId] as finished.
  Future<void> markMatchFinished(String matchId) async {
    if (!isUuid(matchId)) {
      return;
    }
    await _pool.execute(
      Sql.named('''
UPDATE rooms
SET status = 'finished'
WHERE match_id = @matchId:uuid AND status <> 'finished' '''),
      parameters: {'matchId': matchId},
    );
  }

  String _generateCode() {
    final chars = List<String>.generate(
      6,
      (_) => _codeAlphabet[_random.nextInt(_codeAlphabet.length)],
    );
    return chars.join();
  }
}

RoomSummaryDto _summaryFromRow(ResultRow row) => RoomSummaryDto(
  id: row[0]! as String,
  code: row[1]! as String,
  title: row[2]! as String,
  visibility: RoomVisibility.fromName(row[3]! as String),
  status: RoomStatus.fromName(row[4]! as String),
  hostHandle: row[5]! as String,
  guestHandle: row[6] as String?,
  allowSpectators: row[7]! as bool,
  matchId: row[8] as String?,
  createdAt: (row[9]! as DateTime).toUtc(),
  isHost: row[10]! as bool,
  allowCoach: row[11]! as bool,
  formatId: row[12] as String?,
);
