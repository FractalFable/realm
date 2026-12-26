import 'dart:convert';
import 'dart:typed_data';

import 'package:grimoire_core/grimoire_core.dart';

/// Reads [key] from [json], or throws an [ArgumentError] that names it.
T readField<T>(Map<String, Object?> json, String key) => switch (json[key]) {
  final T value => value,
  _ => throw ArgumentError.value('(hidden)', key, 'Expected $T.'),
};

/// Like [readField], for the id of a vault or a note.
String readId(Map<String, Object?> json, String key) =>
    checkId(readField(json, key), key);

/// Returns [id] if it is one, and throws an [ArgumentError] otherwise.
String checkId(String id, String name) => isBlobId(id)
    ? id
    : throw ArgumentError.value(id, name, 'Expected a UUID in lower case.');

/// Returns [value] if it is from [min] to [max].
int checkRange(int value, int min, int max, String name) =>
    value >= min && value <= max
    ? value
    : throw ArgumentError.value(value, name, 'Expected $min to $max.');

/// Decodes Base64 that has to be from [min] to [max] bytes long, and written
/// the way [base64Encode] does: the same bytes always have to be the same text,
/// because a save that is sent again is recognized by it.
Uint8List decodeBytes(String text, String name, {required int min, int? max}) {
  final Uint8List bytes;
  try {
    bytes = base64Decode(text);
  } on FormatException {
    throw ArgumentError.value('(hidden)', name, 'Expected Base64.');
  }
  if (base64Encode(bytes) != text) {
    throw ArgumentError.value('(hidden)', name, 'Expected plain Base64.');
  }
  checkRange(bytes.length, min, max ?? min, '$name length');
  return bytes;
}
