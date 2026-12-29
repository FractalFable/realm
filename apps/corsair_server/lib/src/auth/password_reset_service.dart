import 'package:meta/meta.dart';
import 'package:postgres/postgres.dart';
import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';

import 'player_lookup.dart';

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
    final FoundPlayer player;
    switch (await findPlayer(_pool, emailOrHandle)) {
      case Err(:final error):
        return Err(error);
      case Ok(:final value):
        player = value;
    }
    final FoundPlayer(:email, :handle, :isDisabled) = player;
    if (isDisabled) {
      return Err(
        ApiError(code: .conflict, message: 'The account $email is disabled.'),
      );
    }
    return (await _accounts.inviteAgainFromHost(email)).map(
      (link) => PasswordReset(
        email: email,
        handle: handle,
        token: link.token,
        expiresAt: link.expiresAt,
      ),
    );
  }
}
