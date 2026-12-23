/// Shortest password that an account may have, in characters.
const minPasswordLength = 12;

/// Longest password that an account may have. Hashing costs more for longer
/// ones, so the server refuses them first.
const maxPasswordLength = 128;

/// Why a new password is refused.
enum PasswordProblem {
  /// Fewer than [minPasswordLength] characters.
  tooShort,

  /// More than [maxPasswordLength] characters.
  tooLong,

  /// Among the first that an attacker would try.
  tooCommon,
}

/// Checks a new [password], and returns `null` if it is fine.
///
/// [email] is the account's address, which is not a good password either.
PasswordProblem? checkNewPassword(String password, {String? email}) {
  final length = password.runes.length;
  if (length < minPasswordLength) {
    return .tooShort;
  }
  if (length > maxPasswordLength) {
    return .tooLong;
  }
  final lower = password.toLowerCase();
  final plain = lower.replaceAll(_separators, '');
  final stem = lower.replaceFirst(_added, '');
  // P@$$w0rd is as well known as password.
  final spelled = stem.replaceAllMapped(_lookalikes, (m) => _letters[m[0]]!);
  final isGuessable =
      plain.runes.toSet().length < 5 ||
      _isRepeated(plain) ||
      _common.contains(plain) ||
      _common.contains(stem.replaceAll(_separators, '')) ||
      _common.contains(spelled.replaceAll(_separators, '')) ||
      _runs.any((run) => run.contains(plain)) ||
      (email != null &&
          plain == email.toLowerCase().replaceAll(_separators, ''));
  return isGuessable ? .tooCommon : null;
}

/// The form of [input] that names an account, or `null` if it is not an email
/// address that can have one. Only ASCII is allowed, so that two addresses that
/// look the same are the same.
String? normalizeEmail(String input) {
  // Before lower case, which turns a few other letters into ASCII ones.
  final email = input.trim();
  return email.length <= 254 && _email.hasMatch(email)
      ? email.toLowerCase()
      : null;
}

/// In lower case, this is the rule on `accounts.email` in the database.
final _email = RegExp(r'^[!-?A-~]+@[!-?A-~]+$');

final _separators = RegExp(r'[\s._\-!@#$%&*+?]');
final _lookalikes = RegExp(r'[@$013457!]');
const _letters = {
  ...{'@': 'a', r'$': 's', '0': 'o', '1': 'i', '3': 'e', '4': 'a'},
  ...{'5': 's', '7': 't', '!': 'i'},
};

/// Digits and symbols at the end, which are the usual way to make it longer.
final _added = RegExp(r'[^\p{L}]+$', unicode: true);

/// Whether [text] is one shorter piece over and over, such as `abcabcabcabc`.
bool _isRepeated(String text) =>
    text.length > 1 && (text + text).indexOf(text, 1) < text.length;

/// Straight lines over the alphabet, the digits and the keyboard.
final _runs = [
  for (final run in const [
    'abcdefghijklmnopqrstuvwxyz',
    '0123456789012345678901234567890',
    'qwertyuiopasdfghjklzxcvbnm',
    'qwertzuiopasdfghjklyxcvbnm',
    '1qaz2wsx3edc4rfv5tgb6yhn7ujm',
    '1q2w3e4r5t6y7u8i9o0p',
    'q1w2e3r4t5y6u7i8o9p0',
  ]) ...[run, run.split('').reversed.join()],
];

/// Common passwords that are long enough once digits or symbols are added.
/// Written without separators, and compared without digits at the end.
const _common = {
  ...['password', 'passwort', 'passwordpassword', 'mypassword', 'yourpassword'],
  ...['newpassword', 'password1234abcd', 'thisismypassword', 'passw0rd'],
  ...['p4ssw0rd', 'adminpassword', 'passwordadmin', 'defaultpassword'],
  ...['admin', 'administrator', 'adminadmin', 'superadmin', 'changeme'],
  ...['changemenow', 'pleasechangeme', 'letmein', 'letmeinnow', 'welcome'],
  ...['welcomeback', 'iloveyou', 'iloveyousomuch', 'iloveyouforever'],
  ...['correcthorsebatterystaple', 'qwerty', 'qwertz', 'qwertyqwerty'],
  ...['qwertyuiop', 'qwertzuiop', 'asdfghjkl', 'zxcvbnm', 'qwerty123456qwerty'],
  ...['abc', 'abcd', 'abcdef', 'football', 'basketball', 'baseball'],
  ...['princess', 'sunshine', 'superman', 'batman', 'starwars', 'dragon'],
  ...['monkey', 'master', 'shadow', 'trustno', 'whatever', 'computer'],
  ...['internet', 'facebook', 'secret', 'topsecret', 'mysecret', 'test'],
  ...['testtest', 'testing', 'guest', 'user', 'username', 'login', 'staff'],
  ...['staffpassword', 'restaurant', 'geslo', 'mojegeslo', 'novogeslo'],
  ...['geslogeslo', 'skrivnost', 'slovenija', 'ljubljana', 'maribor'],
  ...['dobrodosli', 'gostilna', 'ljubimte', 'ljubezen'],
};
