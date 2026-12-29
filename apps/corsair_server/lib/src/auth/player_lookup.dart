import 'package:meta/meta.dart';
import 'package:postgres/postgres.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';

import 'player_registration_service.dart';

/// An account, as the owner of the server names it.
@immutable
class const FoundPlayer({
  required final String email,

  /// `null` if the account has no profile yet.
  required final String? handle,
  required final bool isDisabled,

  /// Not while a link for a new one is on its way.
  required final bool hasPassword,
});

/// Finds the player with this email address or handle.
///
/// An admin is none: whoever has the server itself uses `reset-admin` for that.
Future<ApiResult<FoundPlayer>> findPlayer(
  Session database,
  String emailOrHandle,
) async {
  final rows = await database.execute(
    Sql.named('''
SELECT a.email, p.handle, a.role, a.disabled_at IS NOT NULL,
  a.password_hash IS NOT NULL
FROM accounts a LEFT JOIN player_profiles p ON p.account_id = a.id
WHERE a.email = @email:text
  OR ${handleKey('p.handle')} = ${handleKey('@handle:text')}'''),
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
  return Ok(
    FoundPlayer(
      email: email,
      handle: row[1] as String?,
      isDisabled: row[3]! as bool,
      hasPassword: row[4]! as bool,
    ),
  );
}
