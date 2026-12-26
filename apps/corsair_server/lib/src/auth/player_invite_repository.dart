import 'package:meta/meta.dart';
import 'package:postgres/postgres.dart';
import 'package:realm_auth/realm_auth.dart';

/// An invite that was just made. The [code] cannot be read again later.
@immutable
class const NewPlayerInvite({
  required final String code,
  required final DateTime expiresAt,
}) {
  /// What [PlayerInviteRepository.list] calls this invite.
  String get id => [
    for (final byte in hashSecretToken(code).take(4))
      byte.toRadixString(16).padLeft(2, '0'),
  ].join();
}

/// An invite that can still be used. Its code is not known any more.
@immutable
class const PlayerInvite({
  /// The first 8 hexadecimal digits of the hash of the code. They tell invites
  /// apart, and are of no use for registering.
  required final String id,
  required final DateTime createdAt,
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

  /// The invites that can still be used, oldest first.
  Future<List<PlayerInvite>> list() async {
    final rows = await _pool.execute(
      Sql.named('''
SELECT $_id, created_at, expires_at FROM player_invites
WHERE expires_at > @now:timestamptz
ORDER BY created_at, code_hash'''),
      parameters: {'now': _clock()},
    );
    return [
      for (final row in rows)
        PlayerInvite(
          id: row[0]! as String,
          createdAt: row[1]! as DateTime,
          expiresAt: row[2]! as DateTime,
        ),
    ];
  }

  /// Stops one invite from working, by its id, its code, or a link with it.
  ///
  /// Returns `false` if there is none that can still be used.
  Future<bool> cancel(String idOrLink) async {
    final text = idOrLink.trim();
    final isId = _idPattern.hasMatch(text);
    final code = _linkPattern.firstMatch(text)?[1] ?? text;
    final cancelled = await _pool.execute(
      Sql.named('''
DELETE FROM player_invites
WHERE ${isId ? '$_id = @id:text' : 'code_hash = @code:bytea'}
  AND expires_at > @now:timestamptz'''),
      parameters: {
        if (isId) 'id': text.toLowerCase() else 'code': hashSecretToken(code),
        'now': _clock(),
      },
    );
    return cancelled.affectedRows > 0;
  }

  /// Stops every invite from working. Returns how many could still be used.
  Future<int> cancelAll() async {
    final cancelled = await _pool.execute(
      Sql.named(
        'DELETE FROM player_invites WHERE expires_at > @now:timestamptz',
      ),
      parameters: {'now': _clock()},
    );
    return cancelled.affectedRows;
  }

  static const _id = "encode(substring(code_hash FROM 1 FOR 4), 'hex')";
  static final _idPattern = RegExp(r'^[0-9a-fA-F]{8}$');
  static final _linkPattern = RegExp('/invite/([A-Za-z0-9_-]+)');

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
