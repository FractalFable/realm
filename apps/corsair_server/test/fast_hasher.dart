import 'package:realm_auth/realm_auth.dart';

/// Does not hash at all, so that a test does not wait each time somebody signs
/// in. The tests of `realm_auth` cover the real one, and the end-to-end tests in
/// `scripts/` sign in with it.
class const FastHasher() implements PasswordHasher {
  static const _form = r'$argon2id$test$';

  @override
  Future<String> hash(String password) async => '$_form$password';

  @override
  Future<bool> verify(String password, String? stored) async =>
      stored == '$_form$password';

  @override
  bool needsRehash(String stored) => !stored.startsWith(_form);
}
