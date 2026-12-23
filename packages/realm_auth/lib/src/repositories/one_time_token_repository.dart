import 'dart:typed_data';

import 'package:postgres/postgres.dart';
import 'package:realm_protocol/realm_protocol.dart' show AccountRole;

import 'auth_repository.dart';

/// The links that work once, in Postgres. Only hashes of their tokens are kept.
class OneTimeTokenRepository(final Pool<void> _database) {
  /// Stores a new setup token instead of the previous one.
  ///
  /// Returns `false`, and does nothing, if someone can sign in as admin.
  Future<bool> createSetup(Uint8List tokenHash, DateTime expiresAt) =>
      _database.runTx((tx) async {
        await lockAccounts(tx);
        if (await hasAdmin(tx)) {
          return false;
        }
        await _replaceSetup(tx, tokenHash, expiresAt);
        return true;
      });

  /// Takes the password, the sessions, the known browsers and the invites from
  /// every admin, and stores a setup token.
  Future<void> resetAdmins(Uint8List tokenHash, DateTime expiresAt) =>
      _database.runTx((tx) async {
        await lockAccounts(tx);
        final admins = await tx.execute(
          '''
UPDATE accounts SET password_hash = NULL WHERE role = 'admin' RETURNING id::text''',
        );
        for (final admin in admins) {
          await signOutEverywhere(tx, admin[0]! as String);
        }
        await _replaceSetup(tx, tokenHash, expiresAt);
      });

  /// Whether [completeSetup] would accept this token now.
  Future<bool> isSetupValid(Uint8List tokenHash, DateTime now) async {
    final rows = await _database.execute(
      Sql.named('''
SELECT 1 FROM one_time_tokens WHERE token_hash = @token:bytea
  AND purpose = 'setup' AND expires_at > @now:timestamptz'''),
      parameters: {'token': tokenHash, 'now': now},
    );
    return rows.isNotEmpty;
  }

  /// Uses up the setup token, and makes [email] an admin with this password.
  /// The address may have an account already, for example after [resetAdmins].
  ///
  /// Returns `null`, and does nothing, if the token has ended or someone else
  /// has become admin.
  Future<Account?> completeSetup(
    Uint8List tokenHash, {
    required String email,
    required String passwordHash,
    required DateTime now,
  }) => _database.runTx((tx) async {
    await lockAccounts(tx);
    if (await hasAdmin(tx)) {
      return null;
    }
    final used = await tx.execute(
      Sql.named('''
DELETE FROM one_time_tokens WHERE token_hash = @token:bytea
  AND purpose = 'setup' AND expires_at > @now:timestamptz'''),
      parameters: {'token': tokenHash, 'now': now},
    );
    if (used.affectedRows == 0) {
      return null;
    }
    final rows = await tx.execute(
      Sql.named('''
INSERT INTO accounts (email, role, password_hash)
VALUES (@email, 'admin', @hash)
ON CONFLICT (email) DO UPDATE
  SET role = 'admin', password_hash = @hash, disabled_at = NULL
RETURNING id::text'''),
      parameters: {'email': email, 'hash': passwordHash},
    );
    final id = rows.single[0]! as String;
    await signOutEverywhere(tx, id);
    return Account(
      id: id,
      email: email,
      role: .admin,
      passwordHash: passwordHash,
      isDisabled: false,
    );
  });

  /// The address of the account that [acceptInvite] would set up with this
  /// token now, or `null`.
  Future<String?> findInvited(Uint8List tokenHash, DateTime now) async {
    final rows = await _database.execute(
      Sql.named('''
SELECT a.email FROM one_time_tokens t JOIN accounts a ON a.id = t.account_id
WHERE t.token_hash = @token:bytea AND t.purpose = 'invite'
  AND t.expires_at > @now:timestamptz AND a.disabled_at IS NULL'''),
      parameters: {'token': tokenHash, 'now': now},
    );
    return rows.firstOrNull?[0] as String?;
  }

  /// Uses up an invite and stores the password of its account.
  ///
  /// Returns `null`, and does nothing, if the invite has ended or the account
  /// is disabled.
  Future<Account?> acceptInvite(
    Uint8List tokenHash, {
    required String passwordHash,
    required DateTime now,
  }) => _database.runTx((tx) async {
    // A row lock alone could deadlock with an admin who changes the account.
    await lockAccounts(tx);
    final rows = await tx.execute(
      Sql.named('''
SELECT a.id::text, a.email, a.role FROM accounts a
WHERE a.disabled_at IS NULL AND a.id = (
  SELECT account_id FROM one_time_tokens WHERE token_hash = @token:bytea)'''),
      parameters: {'token': tokenHash},
    );
    if (rows.isEmpty) {
      return null;
    }
    final used = await tx.execute(
      Sql.named('''
DELETE FROM one_time_tokens WHERE token_hash = @token:bytea
  AND purpose = 'invite' AND expires_at > @now:timestamptz'''),
      parameters: {'token': tokenHash, 'now': now},
    );
    if (used.affectedRows == 0) {
      return null;
    }
    final row = rows.single;
    final id = row[0]! as String;
    await tx.execute(
      Sql.named(
        'UPDATE accounts SET password_hash = @hash WHERE id = @account:uuid',
      ),
      parameters: {'account': id, 'hash': passwordHash},
    );
    return Account(
      id: id,
      email: row[1]! as String,
      role: AccountRole.fromName(row[2]! as String),
      passwordHash: passwordHash,
      isDisabled: false,
    );
  });
}

/// Ends the sessions of [accountId], forgets its browsers, and voids its invite.
Future<void> signOutEverywhere(TxSession tx, String accountId) async {
  for (final table in const ['sessions', 'known_devices', 'one_time_tokens']) {
    await tx.execute(
      Sql.named('DELETE FROM $table WHERE account_id = @account:uuid'),
      parameters: {'account': accountId},
    );
  }
}

/// Makes everything that decides who is admin wait for its turn. Reading and
/// signing in with an older account go on.
Future<void> lockAccounts(TxSession tx) =>
    tx.execute('LOCK TABLE accounts IN SHARE ROW EXCLUSIVE MODE');

/// Whether someone can sign in as admin.
Future<bool> hasAdmin(TxSession tx) async {
  final rows = await tx.execute('''
SELECT 1 FROM accounts WHERE role = 'admin' AND password_hash IS NOT NULL
  AND disabled_at IS NULL LIMIT 1''');
  return rows.isNotEmpty;
}

Future<void> _replaceSetup(
  TxSession tx,
  Uint8List tokenHash,
  DateTime expiresAt,
) async {
  await tx.execute("DELETE FROM one_time_tokens WHERE purpose = 'setup'");
  await tx.execute(
    Sql.named('''
INSERT INTO one_time_tokens (token_hash, purpose, expires_at)
VALUES (@token:bytea, 'setup', @expires:timestamptz)'''),
    parameters: {'token': tokenHash, 'expires': expiresAt},
  );
}
