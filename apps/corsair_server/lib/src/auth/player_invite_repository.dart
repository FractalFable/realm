import 'package:meta/meta.dart';
import 'package:postgres/postgres.dart';
import 'package:realm_auth/realm_auth.dart';

/// An invite that was just made. The [code] cannot be read again later.
@immutable
class const NewPlayerInvite({
  required final String code,
  required final DateTime expiresAt,
});

/// Invites that each let one new player register, in Postgres.
class PlayerInviteRepository(
  final Pool<void> _pool, {
  final DateTime Function() _clock = DateTime.now,
}) {
  /// How long an invite works.
  static const inviteLife = Duration(days: 7);

  /// The most invites that [create] makes at once.
  static const maxAtOnce = 50;

  /// Makes [count] invites, and deletes those that have ended.
  Future<List<NewPlayerInvite>> create({int count = 1}) async {
    RangeError.checkValueInInterval(count, 1, maxAtOnce, 'count');
    final now = _clock();
    final expiresAt = now.add(inviteLife);
    final invites = [
      for (var i = 0; i < count; i++)
        NewPlayerInvite(code: newSecretToken(), expiresAt: expiresAt),
    ];
    await _pool.runTx((tx) async {
      await tx.execute(
        Sql.named(
          'DELETE FROM player_invites WHERE expires_at <= @now:timestamptz',
        ),
        parameters: {'now': now},
      );
      for (final invite in invites) {
        await tx.execute(
          Sql.named('''
INSERT INTO player_invites (code_hash, created_at, expires_at)
VALUES (@code:bytea, @now:timestamptz, @expires:timestamptz)'''),
          parameters: {
            'code': hashSecretToken(invite.code),
            'now': now,
            'expires': expiresAt,
          },
        );
      }
    });
    return invites;
  }

  /// Whether [use] would accept [code] now.
  Future<bool> isValid(String code) async {
    final rows = await _pool.execute(
      Sql.named('''
SELECT 1 FROM player_invites
WHERE code_hash = @code:bytea AND expires_at > @now:timestamptz'''),
      parameters: {'code': hashSecretToken(code), 'now': _clock()},
    );
    return rows.isNotEmpty;
  }

  /// Uses up [code] as part of [tx], so that it still works if [tx] fails.
  ///
  /// Returns `false` if the invite was used already or has ended.
  Future<bool> use(TxSession tx, String code) async {
    final used = await tx.execute(
      Sql.named('''
DELETE FROM player_invites
WHERE code_hash = @code:bytea AND expires_at > @now:timestamptz'''),
      parameters: {'code': hashSecretToken(code), 'now': _clock()},
    );
    return used.affectedRows > 0;
  }
}
