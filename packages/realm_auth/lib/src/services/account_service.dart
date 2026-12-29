import 'package:meta/meta.dart';
import 'package:postgres/postgres.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';

import '../crypto/secret_token.dart';
import '../repositories/one_time_token_repository.dart';
import 'auth_service.dart';

/// An invite that was just made. The [token] cannot be read again later.
@immutable
class const NewInvite({
  required final String accountId,
  required final String token,
  required final DateTime expiresAt,
});

/// What an admin did to an account, or to all of them.
enum AccountChange {
  created,
  invitedAgain,
  roleChanged,
  disabled,
  enabled,

  /// Sessions end after another time without use. This is about everyone.
  idleMinutesChanged,
}

/// Hears about an [AccountChange] that the account [by] made, as part of its
/// transaction. The [accountId] is `null` if it is about everyone.
typedef AccountChangeListener = Future<void> Function(
  TxSession tx,
  AccountChange change, {
  required String by,
  required String? accountId,
});

/// Manages other people's accounts, by the rules in `docs/ARCHITECTURE.md` §12.
///
/// Every change names the admin who asks for it, whom
/// `SessionAuthenticator.confirmedAdmin` let in. It looks at their session once
/// more when its turn comes, because they may have been locked out meanwhile.
/// It never leaves the server without an admin who can sign in.
class AccountService(
  final Pool<void> _database, {
  final DateTime Function() _clock = DateTime.now,

  /// Called for every change that an admin makes here, such as for a log. Not
  /// for [updateProfile], where the app itself makes the change, and not for
  /// commands on the server.
  final AccountChangeListener? _onChanged,
}) {
  /// How long an invite works.
  static const inviteLife = Duration(hours: 24);

  /// Creates an account without a password, and an invite for it.
  ///
  /// [addProfile] stores what the app itself knows about the person, in the
  /// same transaction.
  Future<ApiResult<NewInvite>> create(
    CurrentSession admin, {
    required String email,
    required AccountRole role,
    Future<void> Function(TxSession tx, String accountId)? addProfile,
  }) async {
    final address = normalizeEmail(email);
    if (address == null) {
      return Err(invalidEmail);
    }
    return await _asAdmin(admin, (tx) async {
      final rows = await tx.execute(
        Sql.named('''
INSERT INTO accounts (email, role) VALUES (@email, @role)
ON CONFLICT (email) DO NOTHING RETURNING id::text'''),
        parameters: {'email': address, 'role': role.name},
      );
      if (rows.isEmpty) {
        return Err(_emailTaken);
      }
      final id = rows.single[0]! as String;
      await addProfile?.call(tx, id);
      await _tell(tx, .created, admin, id);
      return Ok(await _invite(tx, id));
    });
  }

  /// Makes a new invite, for someone who lost their password or their device.
  ///
  /// The old password, sessions and invite stop working at once.
  Future<ApiResult<NewInvite>> inviteAgain(
    CurrentSession admin,
    String accountId,
  ) => _change(admin, accountId, (tx) async {
    final rows = await tx.execute(
      Sql.named('''
UPDATE accounts SET password_hash = NULL
WHERE id = @account:uuid AND disabled_at IS NULL RETURNING 1'''),
      parameters: {'account': accountId},
    );
    if (rows.isEmpty) {
      return Err(_isDisabled);
    }
    await signOutEverywhere(tx, accountId);
    await _tell(tx, .invitedAgain, admin, accountId);
    return Ok(await _invite(tx, accountId));
  });

  /// Creates a member's account and an invite for it, without an admin.
  ///
  /// Only for someone with access to the server itself, like
  /// `AuthService.resetAdmins`.
  Future<ApiResult<NewInvite>> createFromHost(String email) async {
    final address = normalizeEmail(email);
    if (address == null) {
      return Err(invalidEmail);
    }
    return await _database.runTx((tx) async {
      await lockAccounts(tx);
      final rows = await tx.execute(
        Sql.named('''
INSERT INTO accounts (email, role) VALUES (@email, 'member')
ON CONFLICT (email) DO NOTHING RETURNING id::text'''),
        parameters: {'email': address},
      );
      return rows.isEmpty
          ? Err(_emailTaken)
          : Ok(await _invite(tx, rows.single[0]! as String));
    });
  }

  /// Like [inviteAgain], without an admin. For members only: whoever lost an
  /// admin's password needs `AuthService.resetAdmins`.
  ///
  /// Only for someone with access to the server itself.
  Future<ApiResult<NewInvite>> inviteAgainFromHost(String email) async {
    final address = normalizeEmail(email);
    if (address == null) {
      return Err(invalidEmail);
    }
    return await _database.runTx((tx) async {
      await lockAccounts(tx);
      final rows = await tx.execute(
        Sql.named('''
UPDATE accounts SET password_hash = NULL
WHERE email = @email AND role = 'member' AND disabled_at IS NULL
RETURNING id::text'''),
        parameters: {'email': address},
      );
      if (rows.isEmpty) {
        return Err(_notFound);
      }
      final id = rows.single[0]! as String;
      await signOutEverywhere(tx, id);
      return Ok(await _invite(tx, id));
    });
  }

  /// Like [setDisabled], without an admin. For members only: whoever took over
  /// an admin's account is stopped with `AuthService.resetAdmins`.
  ///
  /// Only for someone with access to the server itself.
  Future<ApiResult<void>> setDisabledFromHost(
    String email, {
    required bool isDisabled,
  }) async {
    final address = normalizeEmail(email);
    if (address == null) {
      return Err(invalidEmail);
    }
    return await _database.runTx((tx) async {
      await lockAccounts(tx);
      final rows = await tx.execute(
        Sql.named('''
UPDATE accounts SET disabled_at = CASE WHEN @disabled:boolean
  THEN coalesce(disabled_at, @now:timestamptz) END
WHERE email = @email AND role = 'member' RETURNING id::text'''),
        parameters: {'email': address, 'disabled': isDisabled, 'now': _clock()},
      );
      if (rows.isEmpty) {
        return Err(_notFound);
      }
      if (isDisabled) {
        await signOutEverywhere(tx, rows.single[0]! as String);
      }
      return const Ok(null);
    });
  }

  /// Changes what the account may do, which ends its sessions.
  Future<ApiResult<void>> setRole(
    CurrentSession admin,
    String accountId,
    AccountRole role,
  ) => _change(admin, accountId, (tx) async {
    final changed = await tx.execute(
      Sql.named('''
UPDATE accounts SET role = @role WHERE id = @account:uuid AND role <> @role'''),
      parameters: {'account': accountId, 'role': role.name},
    );
    if (changed.affectedRows > 0) {
      await tx.execute(
        Sql.named('DELETE FROM sessions WHERE account_id = @account:uuid'),
        parameters: {'account': accountId},
      );
      await _tell(tx, .roleChanged, admin, accountId);
    }
    return const Ok(null);
  });

  /// Stops the account from signing in, or lets it again with the same
  /// password. Disabling ends its sessions and its invite.
  Future<ApiResult<void>> setDisabled(
    CurrentSession admin,
    String accountId, {
    required bool isDisabled,
  }) => _change(admin, accountId, (tx) async {
    final changed = await tx.execute(
      Sql.named('''
UPDATE accounts SET disabled_at = CASE WHEN @disabled:boolean
  THEN @now:timestamptz END
WHERE id = @account:uuid AND (disabled_at IS NOT NULL) <> @disabled:boolean'''),
      parameters: {
        'account': accountId,
        'disabled': isDisabled,
        'now': _clock(),
      },
    );
    if (isDisabled) {
      await signOutEverywhere(tx, accountId);
    }
    if (changed.affectedRows > 0) {
      await _tell(tx, isDisabled ? .disabled : .enabled, admin, accountId);
    }
    return const Ok(null);
  });

  /// Changes what the app itself knows about the person, with [save].
  Future<ApiResult<void>> updateProfile(
    CurrentSession admin,
    String accountId,
    Future<void> Function(TxSession tx) save,
  ) => _change(admin, accountId, (tx) async {
    await save(tx);
    return const Ok(null);
  });

  /// After how many unused minutes a session ends.
  Future<int> idleMinutes() => _idleMinutes(_database);

  static Future<int> _idleMinutes(Session session) async {
    final rows = await session.execute(
      'SELECT idle_minutes FROM auth_settings',
    );
    return rows.firstOrNull?[0] as int? ?? 30;
  }

  /// Sets after how many unused minutes a session ends, from 5 to 120.
  Future<ApiResult<void>> setIdleMinutes(
    CurrentSession admin,
    int minutes,
  ) async {
    if (minutes < 5 || minutes > 120) {
      return Err(
        ApiError(
          code: .validationFailed,
          message: 'Pick between 5 and 120 minutes.',
          fieldErrors: const {'idleMinutes': 'invalid'},
        ),
      );
    }
    return await _asAdmin(admin, (tx) async {
      final before = await _idleMinutes(tx);
      await tx.execute(
        Sql.named('''
INSERT INTO auth_settings (idle_minutes) VALUES (@minutes:int4)
ON CONFLICT (only_row) DO UPDATE SET idle_minutes = excluded.idle_minutes'''),
        parameters: {'minutes': minutes},
      );
      if (minutes != before) {
        await _tell(tx, .idleMinutesChanged, admin, null);
      }
      return const Ok(null);
    });
  }

  /// Runs [change] on an account that exists, and undoes it if that leaves
  /// nobody who can sign in as admin.
  Future<ApiResult<T>> _change<T>(
    CurrentSession admin,
    String accountId,
    Future<ApiResult<T>> Function(TxSession tx) change,
  ) async {
    if (!_uuid.hasMatch(accountId)) {
      return Err(_notFound);
    }
    return await _asAdmin(admin, (tx) async {
      final found = await tx.execute(
        Sql.named('SELECT 1 FROM accounts WHERE id = @account:uuid'),
        parameters: {'account': accountId},
      );
      if (found.isEmpty) {
        return Err(_notFound);
      }
      final result = await change(tx);
      if (result.isOk && !await hasAdmin(tx)) {
        await tx.rollback();
        return Err(_lastAdmin);
      }
      return result;
    });
  }

  /// Runs [change] when nobody else changes accounts, if [admin] still may.
  Future<ApiResult<T>> _asAdmin<T>(
    CurrentSession admin,
    Future<ApiResult<T>> Function(TxSession tx) change,
  ) => _database.runTx((tx) async {
    await lockAccounts(tx);
    // Whatever takes the role or the password away also ends the sessions.
    final rows = await tx.execute(
      Sql.named('''
SELECT 1 FROM sessions s JOIN accounts a ON a.id = s.account_id
WHERE s.id_hash = @id:bytea AND s.elevated_at IS NOT NULL
  AND a.role = 'admin' AND a.disabled_at IS NULL'''),
      parameters: {'id': admin.idHash},
    );
    return rows.isEmpty ? Err(sessionEnded) : await change(tx);
  });

  Future<void> _tell(
    TxSession tx,
    AccountChange change,
    CurrentSession admin,
    String? accountId,
  ) async => await _onChanged?.call(
    tx,
    change,
    by: admin.details.accountId,
    accountId: accountId,
  );

  Future<NewInvite> _invite(TxSession tx, String accountId) async {
    final token = newSecretToken();
    final expiresAt = _clock().add(inviteLife);
    await tx.execute(
      Sql.named('''
INSERT INTO one_time_tokens (token_hash, purpose, account_id, expires_at)
VALUES (@token:bytea, 'invite', @account:uuid, @expires:timestamptz)'''),
      parameters: {
        'token': hashSecretToken(token),
        'account': accountId,
        'expires': expiresAt,
      },
    );
    return NewInvite(accountId: accountId, token: token, expiresAt: expiresAt);
  }
}

final _uuid = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
);

/// The answer to an address that no account can have.
final invalidEmail = ApiError(
  code: .validationFailed,
  message: 'This is not an email address.',
  fieldErrors: const {'email': 'invalid'},
);
final _emailTaken = ApiError(
  code: .conflict,
  message: 'This address has an account already.',
  fieldErrors: const {'email': 'taken'},
);
final _notFound = ApiError(code: .notFound, message: 'No such account.');
final _isDisabled = ApiError(
  code: .conflict,
  message: 'This account is disabled.',
);
final _lastAdmin = ApiError(
  code: .conflict,
  message: 'Someone else has to be admin first.',
);
