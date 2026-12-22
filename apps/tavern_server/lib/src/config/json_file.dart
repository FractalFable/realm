import 'dart:convert';
import 'dart:io';

/// Reads a JSON object from [file] and decodes it with [decode].
///
/// Throws a [FormatException] naming the file if it is missing or [decode]
/// refuses it, so a broken file never reaches guests.
T readJsonFile<T>(File file, T Function(Map<String, Object?> json) decode) {
  try {
    final json = jsonDecode(file.readAsStringSync());
    if (json is! Map<String, Object?>) {
      throw const FormatException('Expected a JSON object.');
    }
    return decode(json);
    // Realm's fromJson factories report bad data as ArgumentError.
    // ignore: avoid_catching_errors
  } on ArgumentError catch (e) {
    throw FormatException('${file.path}: $e');
  } on FormatException catch (e) {
    throw FormatException('${file.path}: ${e.message}');
  } on FileSystemException {
    throw FormatException('${file.path}: cannot read this file.');
  }
}
