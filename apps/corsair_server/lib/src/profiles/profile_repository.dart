import 'dart:math';

import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:postgres/postgres.dart';

import '../auth/player_registration_service.dart';
import '../db/uuid.dart';

/// Persistence layer for `player_profiles`.
class ProfileRepository(final Pool<void> _pool) {
  /// Returns the profile for [accountId], or `null` if none exists.
  Future<PlayerProfileDto?> findByAccountId(String accountId) async {
    if (!isUuid(accountId)) {
      return null;
    }
    final rows = await _pool.execute(
      Sql.named('''
SELECT account_id::text, handle, avatar_seed, mmr_casual, mmr_ranked, wins, losses
FROM player_profiles
WHERE account_id = @accountId:uuid'''),
      parameters: {'accountId': accountId},
    );
    return rows.isEmpty ? null : _fromRow(rows.single);
  }

  /// Returns the profile for [accountId], creating a default one from
  /// [fallbackEmail] if the account was created via invite/setup without one.
  Future<PlayerProfileDto> getOrCreate(
    String accountId, {
    required String fallbackEmail,
  }) async {
    final existing = await findByAccountId(accountId);
    if (existing != null) {
      return existing;
    }
    final base = _defaultHandleBase(fallbackEmail);
    final random = Random.secure();
    for (var attempt = 0; attempt < 8; attempt++) {
      final candidate = attempt == 0
          ? base
          : '${base.substring(0, min(base.length, 18))}_${random.nextInt(90000) + 10000}';
      final rows = await _pool.execute(
        Sql.named(
          '''
INSERT INTO player_profiles (account_id, handle, avatar_seed)
VALUES (@accountId:uuid, @handle, @avatarSeed)
ON CONFLICT DO NOTHING
RETURNING account_id::text, handle, avatar_seed, mmr_casual, mmr_ranked, wins, losses''',
        ),
        parameters: {
          'accountId': accountId,
          'handle': candidate,
          'avatarSeed': random.nextInt(1 << 30) + 1,
        },
      );
      if (rows.isNotEmpty) {
        return _fromRow(rows.single);
      }
      final loaded = await findByAccountId(accountId);
      if (loaded != null) {
        return loaded;
      }
    }
    throw StateError('Could not allocate a unique default handle.');
  }

  /// Updates [handle] and [avatarSeed] for [accountId].
  ///
  /// Returns `null` if another player has the same handle, as [handleKey] sees
  /// it.
  Future<PlayerProfileDto?> updateProfile(
    String accountId, {
    required String handle,
    required int avatarSeed,
  }) async {
    if (!isUuid(accountId)) {
      return null;
    }
    try {
      return await _pool.runTx((tx) async {
        final conflict = await tx.execute(
          Sql.named('''
SELECT 1 FROM player_profiles
WHERE ${handleKey('handle')} = ${handleKey('@handle:text')}
  AND account_id <> @accountId:uuid'''),
          parameters: {'handle': handle, 'accountId': accountId},
        );
        if (conflict.isNotEmpty) {
          return null;
        }
        final rows = await tx.execute(
          Sql.named(
            '''
UPDATE player_profiles
SET handle = @handle, avatar_seed = @avatarSeed
WHERE account_id = @accountId:uuid
RETURNING account_id::text, handle, avatar_seed, mmr_casual, mmr_ranked, wins, losses''',
          ),
          parameters: {
            'accountId': accountId,
            'handle': handle,
            'avatarSeed': avatarSeed,
          },
        );
        return rows.isEmpty ? null : _fromRow(rows.single);
      });
    } on ServerException catch (e) {
      if (e.code == '23505') {
        return null;
      }
      rethrow;
    }
  }

  /// Resolves display handles for [accountIds].
  Future<Map<String, String>> findHandles(Iterable<String> accountIds) async {
    final ids = accountIds.where(isUuid).toSet().toList();
    if (ids.isEmpty) {
      return const {};
    }
    final rows = await _pool.execute(
      Sql.named('''
SELECT account_id::text, handle
FROM player_profiles
WHERE account_id = ANY(@ids:_text::uuid[])'''),
      parameters: {'ids': ids},
    );
    return {for (final row in rows) row[0]! as String: row[1]! as String};
  }

  /// Lists top players ordered by rating for [mode], wins, and account ID.
  ///
  /// [limit] is clamped to `1..100`.
  Future<List<LeaderboardEntryDto>> listLeaderboard(
    QueueMode mode, {
    int limit = 25,
  }) async {
    final clamped = limit.clamp(1, 100);
    final sql = switch (mode) {
      .ranked => Sql.named('''
SELECT account_id::text, handle, avatar_seed, mmr_ranked, wins, losses
FROM player_profiles
ORDER BY mmr_ranked DESC, wins DESC, account_id ASC
LIMIT @limit'''),
      .casual => Sql.named('''
SELECT account_id::text, handle, avatar_seed, mmr_casual, wins, losses
FROM player_profiles
ORDER BY mmr_casual DESC, wins DESC, account_id ASC
LIMIT @limit'''),
    };
    final rows = await _pool.execute(sql, parameters: {'limit': clamped});
    return [
      for (var i = 0; i < rows.length; i++)
        LeaderboardEntryDto(
          rank: i + 1,
          accountId: rows[i][0]! as String,
          handle: rows[i][1]! as String,
          avatarSeed: rows[i][2]! as int,
          mmr: rows[i][3]! as int,
          wins: rows[i][4]! as int,
          losses: rows[i][5]! as int,
        ),
    ];
  }

  /// Records a completed match outcome and applies Elo rating deltas for
  /// `casual` and `ranked` modes.
  Future<void> recordMatchOutcome({
    required String winnerAccountId,
    required String loserAccountId,
    required String mode,
  }) async {
    if (!isUuid(winnerAccountId) ||
        !isUuid(loserAccountId) ||
        winnerAccountId == loserAccountId) {
      return;
    }
    await _pool.runTx((tx) async {
      // Lock both profiles in deterministic account_id order to avoid deadlocks.
      final rows = await tx.execute(
        Sql.named('''
SELECT account_id::text, mmr_casual, mmr_ranked
FROM player_profiles
WHERE account_id IN (@winner:uuid, @loser:uuid)
ORDER BY account_id ASC
FOR UPDATE'''),
        parameters: {'winner': winnerAccountId, 'loser': loserAccountId},
      );
      if (rows.length < 2) {
        return;
      }
      final ratings = <String, ({int casual, int ranked})>{
        for (final row in rows)
          row[0]! as String: (casual: row[1]! as int, ranked: row[2]! as int),
      };
      final winnerRatings = ratings[winnerAccountId]!;
      final loserRatings = ratings[loserAccountId]!;

      final newWinnerCasual = mode == 'casual'
          ? _eloAfter(winnerRatings.casual, loserRatings.casual, won: true)
          : winnerRatings.casual;
      final newLoserCasual = mode == 'casual'
          ? _eloAfter(loserRatings.casual, winnerRatings.casual, won: false)
          : loserRatings.casual;
      final newWinnerRanked = mode == 'ranked'
          ? _eloAfter(winnerRatings.ranked, loserRatings.ranked, won: true)
          : winnerRatings.ranked;
      final newLoserRanked = mode == 'ranked'
          ? _eloAfter(loserRatings.ranked, winnerRatings.ranked, won: false)
          : loserRatings.ranked;

      await tx.execute(
        Sql.named('''
UPDATE player_profiles
SET wins = wins + 1, mmr_casual = @casual, mmr_ranked = @ranked
WHERE account_id = @accountId:uuid'''),
        parameters: {
          'accountId': winnerAccountId,
          'casual': newWinnerCasual,
          'ranked': newWinnerRanked,
        },
      );
      await tx.execute(
        Sql.named('''
UPDATE player_profiles
SET losses = losses + 1, mmr_casual = @casual, mmr_ranked = @ranked
WHERE account_id = @accountId:uuid'''),
        parameters: {
          'accountId': loserAccountId,
          'casual': newLoserCasual,
          'ranked': newLoserRanked,
        },
      );
    });
  }
}

PlayerProfileDto _fromRow(ResultRow row) => PlayerProfileDto(
  accountId: row[0]! as String,
  handle: row[1]! as String,
  avatarSeed: row[2]! as int,
  mmrCasual: row[3]! as int,
  mmrRanked: row[4]! as int,
  wins: row[5]! as int,
  losses: row[6]! as int,
);

int _eloAfter(int self, int opponent, {required bool won}) {
  const k = 32.0;
  final expected = 1.0 / (1.0 + pow(10.0, (opponent - self) / 400.0));
  final score = won ? 1.0 : 0.0;
  final next = self + (k * (score - expected)).round();
  return next < 100 ? 100 : next;
}

String _defaultHandleBase(String email) {
  final prefix = email
      .split('@')
      .first
      .replaceAll(RegExp('[^A-Za-z0-9_-]'), '');
  if (prefix.length >= 3) {
    return prefix.substring(0, min(prefix.length, 20));
  }
  return 'CorsairPlayer';
}
