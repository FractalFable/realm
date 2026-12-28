import 'package:meta/meta.dart';
import 'package:postgres/postgres.dart';
import 'package:realm_auth/realm_auth.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';

import 'player_registration_service.dart';

/// A link that lets a player choose a new password, and whom it is for.
@immutable
class const PasswordReset({
  required final String email,

  /// `null` if the account has no profile yet.
  required final String? handle,

  /// Cannot be read again later.
  required final String token,
  required final DateTime expiresAt,
});

/// Lets the owner of the server help players who forgot their password.
///
/// Only for someone with access to the server itself.
class PasswordResetService(
  final Pool<void> _pool,
  final AccountService _accounts,
) {
  /// Makes a link for the player with this email address or handle.
  ///
  /// Their old password, sessions, and earlier links stop working at once.
  Future<ApiResult<PasswordReset>> create(String emailOrHandle) async {
    final rows = await _pool.execute(
      Sql.named('''
SELECT a.email, p.handle, a.role, a.disabled_at IS NOT NULL
FROM accounts a LEFT JOIN player_profiles p ON p.account_id = a.id
WHERE a.email = @email:text OR lower(p.handle) = lower(@handle:text)'''),
      parameters: {
        // No handle has an @, so at most one of them can match.
        'email': normalizeEmail(emailOrHandle),
        'handle': normalizeHandle(emailOrHandle),
      },
    );
    if (rows.isEmpty) {
      return Err(
        ApiError(
          code: .notFound,
          message:
              'There is no player with the email address or name '
              '"$emailOrHandle".',
        ),
      );
    }
    final row = rows.single;
    final email = row[0]! as String;
    if (AccountRole.fromName(row[2]! as String) == .admin) {
      return Err(
        ApiError(
          code: .conflict,
          message: '$email is an admin. Use reset-admin for that.',
        ),
      );
    }
    if (row[3]! as bool) {
      return Err(
        ApiError(code: .conflict, message: 'The account $email is disabled.'),
      );
    }
    return (await _accounts.inviteAgainFromHost(email)).map(
      (link) => PasswordReset(
        email: email,
        handle: row[1] as String?,
        token: link.token,
        expiresAt: link.expiresAt,
      ),
    );
  }
}
