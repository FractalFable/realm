import 'dart:typed_data';

import 'package:meta/meta.dart';
import 'package:postgres/postgres.dart';
import 'package:realm_protocol/realm_protocol.dart';

/// One row of `accounts`.
@immutable
class const Account({
  required final String id,
  required final String email,
  required final AccountRole role,

  /// `null` until the person has picked a password.
  required final String? passwordHash,
  required final bool isDisabled,
});

/// The sign-in tables in Postgres.
///
/// Every time comes from the caller, so tests can choose it.
class AuthRepository(
  final Pool<void> _database, {

  /// How long a session can go unused, or `null` for what the admin has set
  /// (30 minutes at first).
  final Duration? _idleLimit,
}) {
  /// The account with this normalized [email], or `null`.
  Future<Account?> findByEmail(String email) =>
      _findAccount('email = @value', email);

  /// The account with this [id], or `null`.
  Future<Account?> findById(String id) => _findAccount('id = @value:uuid', id);

  Future<Account?> _findAccount(String condition, String value) async {
    final rows = await _database.execute(
      Sql.named('''
SELECT id::text, email, role, password_hash, disabled_at IS NOT NULL
FROM accounts WHERE $condition'''),
      parameters: {'value': value},
    );
    return switch (rows.firstOrNull) {
      null => null,
      final row => Account(
        id: row[0]! as String,
        email: row[1]! as String,
        role: AccountRole.fromName(row[2]! as String),
        passwordHash: row[3] as String?,
        isDisabled: row[4]! as bool,
      ),
    };
  }

  /// The ids of the accounts that signed in before from the browser with this
  /// device token. Staff share a tablet, so there can be many.
  Future<Set<String>> accountsOnDevice(
    Uint8List deviceHash,
    DateTime now,
  ) async {
    final rows = await _database.execute(
      Sql.named('''
SELECT account_id::text FROM known_devices
WHERE token_hash = @device:bytea AND expires_at > @now:timestamptz'''),
      parameters: {'device': deviceHash, 'now': now},
    );
    return {for (final row in rows) row[0]! as String};
  }

  /// Starts a session for [account] and remembers the browser.
  ///
  /// Returns `false`, and does nothing, if the account was disabled or got
  /// another password since [account] was read: checking a password takes a
  /// while, and must not undo that.
  Future<bool> createSession(
    Account account, {
    required Uint8List idHash,
    required Uint8List deviceHash,
    required DateTime now,
    required DateTime expiresAt,
    required DateTime deviceExpiresAt,
  }) => _database.runTx((tx) async {
    final current = await tx.execute(
      Sql.named('''
SELECT 1 FROM accounts WHERE id = @account:uuid
  AND disabled_at IS NULL AND password_hash = @hash FOR UPDATE'''),
      parameters: {'account': account.id, 'hash': account.passwordHash},
    );
    if (current.isEmpty) {
      return false;
    }
    await tx.execute(
      Sql.named('DELETE FROM sessions WHERE expires_at <= @now:timestamptz'),
      parameters: {'now': now},
    );
    await tx.execute(
      Sql.named(
        'DELETE FROM known_devices WHERE expires_at <= @now:timestamptz',
      ),
      parameters: {'now': now},
    );
    await tx.execute(
      Sql.named('''
INSERT INTO sessions (id_hash, account_id, created_at, last_used_at, expires_at)
VALUES (@id:bytea, @account:uuid, @now:timestamptz, @now:timestamptz,
  @expires:timestamptz)'''),
      parameters: {
        'id': idHash,
        'account': account.id,
        'now': now,
        'expires': expiresAt,
      },
    );
    await tx.execute(
      Sql.named('''
INSERT INTO known_devices (token_hash, account_id, expires_at)
VALUES (@device:bytea, @account:uuid, @expires:timestamptz)
ON CONFLICT (token_hash, account_id) DO UPDATE
  SET expires_at = excluded.expires_at'''),
      parameters: {
        'device': deviceHash,
        'account': account.id,
        'expires': deviceExpiresAt,
      },
    );
    return true;
  });

  /// Who the session belongs to, or `null` if it has ended.
  ///
  /// Counts as use, so the idle time starts again, unless it happens
  /// [inBackground]. With [asAdmin], so does the idle time of a confirmed
  /// password.
  Future<SessionDto?> useSession(
    Uint8List idHash,
    DateTime now, {
    bool asAdmin = false,
    bool inBackground = false,
  }) async {
    // What a screen asks by itself changes nothing, so it only reads. A write
    // each time would make all that one screen asks at once wait for each other.
    final isRead = inBackground && !asAdmin;
    const columns =
        'u.id::text, u.email, u.role, u.idle_minutes, u.is_elevated';
    final rows = await _database.execute(
      Sql.named('''
WITH settings AS (
  SELECT coalesce(@limit:int4, (SELECT idle_minutes FROM auth_settings), 30)
    AS idle_minutes
), usable AS (
  SELECT s.id_hash, a.id, a.email, a.role, idle_minutes,
    a.role = 'admin'
      AND coalesce(s.elevated_at > @now:timestamptz - interval '8 hours', false)
      AND s.elevated_last_used_at > @now:timestamptz - interval '30 minutes'
      AS is_elevated
  FROM sessions s JOIN accounts a ON a.id = s.account_id CROSS JOIN settings
  WHERE s.id_hash = @id:bytea AND a.disabled_at IS NULL
    AND s.expires_at > @now:timestamptz
    AND s.last_used_at > @now:timestamptz - make_interval(mins => idle_minutes)
)
${isRead ? 'SELECT $columns FROM usable u' : '''
UPDATE sessions s SET last_used_at = CASE WHEN @inBackground:boolean
    THEN s.last_used_at ELSE @now:timestamptz END,
  elevated_last_used_at = CASE WHEN @asAdmin:boolean AND u.is_elevated
    THEN @now:timestamptz ELSE s.elevated_last_used_at END
FROM usable u WHERE s.id_hash = u.id_hash
RETURNING $columns'''}'''),
      parameters: {
        'id': idHash,
        'now': now,
        'limit': _idleLimit?.inMinutes,
        if (!isRead) ...{'asAdmin': asAdmin, 'inBackground': inBackground},
      },
    );
    return switch (rows.firstOrNull) {
      null => null,
      final row => SessionDto(
        accountId: row[0]! as String,
        email: row[1]! as String,
        role: AccountRole.fromName(row[2]! as String),
        idleMinutes: row[3]! as int,
        isElevated: row[4]! as bool,
      ),
    };
  }

  /// Ends one session, if it is there.
  Future<void> endSession(Uint8List idHash) => _database.execute(
    Sql.named('DELETE FROM sessions WHERE id_hash = @id:bytea'),
    parameters: {'id': idHash},
  );

  /// Notes that the admin confirmed the password with [passwordHash].
  ///
  /// Returns `false` if that is no longer the password.
  Future<bool> elevate(
    Uint8List idHash,
    String passwordHash,
    DateTime now,
  ) async {
    final result = await _database.execute(
      Sql.named(
        '''
UPDATE sessions s SET elevated_at = @now:timestamptz,
  elevated_last_used_at = @now:timestamptz
FROM accounts a WHERE s.id_hash = @id:bytea AND a.id = s.account_id
  AND a.password_hash = @hash AND a.role = 'admin' AND a.disabled_at IS NULL''',
      ),
      parameters: {'id': idHash, 'hash': passwordHash, 'now': now},
    );
    return result.affectedRows == 1;
  }

  /// Replaces the password and ends every session but [keep].
  ///
  /// Returns `false`, and does nothing, if [from] is no longer the password.
  Future<bool> changePassword(
    String accountId, {
    required String from,
    required String to,
    required Uint8List keep,
  }) => _database.runTx((tx) async {
    if (!await _replaceHash(tx, accountId, from, to)) {
      return false;
    }
    await tx.execute(
      Sql.named(
        '''
DELETE FROM sessions WHERE account_id = @account:uuid AND id_hash <> @id:bytea''',
      ),
      parameters: {'account': accountId, 'id': keep},
    );
    return true;
  });

  /// Stores the same password with a new cost, unless it changed meanwhile.
  Future<void> updateHash(String accountId, String from, String to) =>
      _replaceHash(_database, accountId, from, to);

  Future<bool> _replaceHash(
    Session session,
    String accountId,
    String from,
    String to,
  ) async {
    final result = await session.execute(
      Sql.named('''
UPDATE accounts SET password_hash = @to
WHERE id = @account:uuid AND password_hash = @from AND disabled_at IS NULL'''),
      parameters: {'account': accountId, 'from': from, 'to': to},
    );
    return result.affectedRows == 1;
  }
}
