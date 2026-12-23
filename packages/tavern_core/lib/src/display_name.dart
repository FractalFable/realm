import 'one_line.dart';

/// The most characters that a staff member's name can have.
const maxDisplayNameLength = 80;

/// [input] as it is stored for a staff member, or `null` if it is too long,
/// looks blank, or has characters that could make it look like another name.
/// Two names can still look the same. The email tells them apart.
String? normalizeDisplayName(String input) =>
    normalizeLine(input, maxLength: maxDisplayNameLength);
