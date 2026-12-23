/// The most characters that a staff member's name can have.
const maxDisplayNameLength = 80;

/// [input] as it is stored for a staff member, or `null` if it is too long,
/// looks blank, or has characters that could make it look like another name.
String? normalizeDisplayName(String input) {
  final name = input.trim();
  return name.runes.length > maxDisplayNameLength ||
          !name.contains(_visible) ||
          name.contains(_misleading)
      ? null
      : name;
}

final _visible = RegExp(r'[\p{L}\p{N}\p{P}\p{S}]', unicode: true);

/// Control characters, line breaks, those that turn the text around, and those
/// that nobody sees. Joiners (U+200C and U+200D) are fine, because some names
/// and emoji need them, so two names can still look the same. The email tells
/// them apart.
final _misleading = RegExp(
  r'[\u0000-\u001f\u007f-\u009f\u00ad\u061c\u115f\u1160\u200b\u200e\u200f'
  r'\u2028-\u202e\u2060-\u206f\u2800\u3164\ufeff\uffa0]',
);
