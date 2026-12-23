import 'one_line.dart';

/// The most characters that the name of a table or of a zone can have.
const maxTableNameLength = 40;

/// [input] as it is stored for a table or a zone, or `null` if it is too long,
/// looks blank, or has characters that could make it look like another name.
String? normalizeTableName(String input) =>
    normalizeLine(input, maxLength: maxTableNameLength);
