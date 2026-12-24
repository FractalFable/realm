/// The end of [secret], such as `...a1b2`, so that an admin can tell which key
/// is saved. `null` if [secret] is too short to show a part of it, or if its
/// end is not plain text.
String? maskedKeyHint(String secret) {
  if (secret.length < 16) {
    return null;
  }
  final end = secret.substring(secret.length - 4);
  return RegExp(r'^[\x21-\x7E]{4}$').hasMatch(end) ? '...$end' : null;
}
