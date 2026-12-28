import 'package:realm_core/realm_core.dart';

/// Minimum trimmed character length of a Corsair player handle.
const minHandleLength = 3;

/// Maximum trimmed character length of a Corsair player handle.
const maxHandleLength = 24;

/// Validates an account email address using `realm_core` normalization.
String? validatePlayerEmail(String? value) {
  final text = value ?? '';
  if (normalizeEmail(text) == null) {
    return 'Enter a valid email address.';
  }
  return null;
}

/// Validates a player handle (3–24 trimmed characters).
String? validatePlayerHandle(String? value) {
  final trimmed = (value ?? '').trim();
  final length = trimmed.runes.length;
  if (length < minHandleLength || length > maxHandleLength) {
    return 'Handle must be $minHandleLength–$maxHandleLength characters.';
  }
  return null;
}

/// Validates that a player who needs an invite has entered its code.
String? validateInviteCode(String? value) =>
    (value ?? '').trim().isEmpty ? 'Enter the code from your invite.' : null;

/// Says why a new password is refused.
String explainPasswordProblem(PasswordProblem problem) => switch (problem) {
  .tooShort => 'Password must be at least $minPasswordLength characters.',
  .tooLong => 'Password must be at most $maxPasswordLength characters.',
  .tooCommon => 'Choose a less common password.',
};

/// Validates a password against the `realm_auth` length policy (12–128 chars)
/// and, when [isRegistration] is true, checks common-password rules as well.
String? validatePlayerPassword(
  String? value, {
  required bool isRegistration,
  String? email,
}) {
  final text = value ?? '';
  final length = text.runes.length;
  if (length < minPasswordLength) {
    return 'Password must be at least $minPasswordLength characters.';
  }
  if (length > maxPasswordLength) {
    return 'Password must be at most $maxPasswordLength characters.';
  }
  if (isRegistration) {
    return switch (checkNewPassword(text, email: email)) {
      null => null,
      final problem => explainPasswordProblem(problem),
    };
  }
  return null;
}

/// Validates a non-negative integer avatar seed input.
String? validateAvatarSeed(String? value) {
  final parsed = int.tryParse((value ?? '').trim());
  if (parsed == null || parsed < 0) {
    return 'Enter a whole number (0 or higher).';
  }
  return null;
}
