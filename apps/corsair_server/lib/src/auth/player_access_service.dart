import 'package:meta/meta.dart';
import 'package:postgres/postgres.dart';
import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';

import '../matches/match_repository.dart';
import 'player_lookup.dart';

/// Somebody with an account on this server.
@immutable
class const PlayerAccess({
  required final String email,

  /// `null` if the account has no profile yet.
  required final String? handle,
  required final DateTime joinedAt,

  /// `null` if this player was not removed.
  required final DateTime? removedAt,
});

/// Lets the owner of the server see who can play here, and change it.
///
/// Only for someone with access to the server itself.
class PlayerAccessService(
  final Pool<void> _pool,
  final AccountService _accounts,
) {
  /// Every player, those who came first at the top. Admins are not among them.
  Future<List<PlayerAccess>> list() async {
    final rows = await _pool.execute('''
SELECT a.email, p.handle, a.created_at, a.disabled_at
FROM accounts a LEFT JOIN player_profiles p ON p.account_id = a.id
WHERE a.role = 'member' ORDER BY a.created_at, a.email''');
    return [
      for (final row in rows)
        PlayerAccess(
          email: row[0]! as String,
          handle: row[1] as String?,
          joinedAt: row[2]! as DateTime,
          removedAt: row[3] as DateTime?,
        ),
    ];
  }

  /// Signs the player with this email address or handle out everywhere, and
  /// refuses them from now on. Their decks and matches stay.
  Future<ApiResult<FoundPlayer>> remove(String emailOrHandle) =>
      _set(emailOrHandle, isDisabled: true);

  /// Lets a removed player in again, with the same password if there is one.
  Future<ApiResult<FoundPlayer>> restore(String emailOrHandle) =>
      _set(emailOrHandle, isDisabled: false);

  Future<ApiResult<FoundPlayer>> _set(
    String emailOrHandle, {
    required bool isDisabled,
  }) async {
    final FoundPlayer player;
    switch (await findPlayer(_pool, emailOrHandle)) {
      case Err(:final error):
        return Err(error);
      case Ok(:final value):
        player = value;
    }
    final changed = await _accounts.setDisabledFromHost(
      player.email,
      isDisabled: isDisabled,
    );
    if (changed case Err(:final error)) {
      return Err(error);
    }
    if (isDisabled) {
      await _stopWaiting(player.email);
    }
    return Ok(player);
  }

  /// Nobody should be matched with somebody who can no longer come. A request
  /// from before the removal has either stored its room or ticket when this gets
  /// the lock, or finds out about the removal after it.
  Future<void> _stopWaiting(String email) => _pool.runTx((tx) async {
    await MatchRepository.lockStarts(tx);
    for (final statement in const [
      '''
DELETE FROM matchmaking_queue WHERE matched_match_id IS NULL
  AND account_id = (SELECT id FROM accounts WHERE email = @email)''',
      '''
UPDATE arena_runs SET waiting_since = NULL, asked_at = NULL
WHERE account_id = (SELECT id FROM accounts WHERE email = @email)''',
      '''
UPDATE rooms SET status = 'finished' WHERE status = 'waiting'
  AND host_account_id = (SELECT id FROM accounts WHERE email = @email)''',
    ]) {
      await tx.execute(Sql.named(statement), parameters: {'email': email});
    }
  });
}
