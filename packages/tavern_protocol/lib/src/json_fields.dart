import 'dart:convert';
import 'dart:typed_data';

import 'package:tavern_core/tavern_core.dart';

/// Reads [key] from [json] as a [T], or throws an [ArgumentError] naming the
/// field, so bad wire data never becomes a cast error.
T field<T>(Map<String, Object?> json, String key) => switch (json[key]) {
  final T value => value,
  final other => throw ArgumentError.value(other, key, 'Expected $T.'),
};

/// Reads [key] as a list and decodes each element with [decode].
List<T> listField<S, T>(
  Map<String, Object?> json,
  String key,
  T Function(S element) decode,
) => [
  for (final element in field<List<Object?>>(json, key))
    switch (element) {
      final S value => decode(value),
      final other => throw ArgumentError.value(other, key, 'Expected $S.'),
    },
];

/// Like [listField], but empty if [key] is missing, such as in what an app from
/// before there was such a field sends.
List<T> listFieldOrEmpty<S, T>(
  Map<String, Object?> json,
  String key,
  T Function(S element) decode,
) => json[key] == null ? const [] : listField(json, key, decode);

/// Reads `station`, or `null` if there is none.
PrepStation? stationField(Map<String, Object?> json) =>
    switch (field<String?>(json, 'station')) {
      null => null,
      final name => PrepStation.fromName(name),
    };

/// Reads [key] as a date such as `2026-12-25`, as midnight UTC.
///
/// [DateTime.parse] alone accepts more, and turns 30 February into March.
DateTime dateField(Map<String, Object?> json, String key) {
  final text = field<String>(json, key);
  final date = DateTime.tryParse('${text}T00:00:00Z');
  if (date == null || dateText(date) != text) {
    throw ArgumentError.value(text, key, 'Expected a date as YYYY-MM-DD.');
  }
  return date;
}

/// The date of [date], such as `2026-12-25`.
String dateText(DateTime date) => date.toIso8601String().substring(0, 10);

/// Reads [key] as a file in Base64.
Uint8List bytesField(Map<String, Object?> json, String key) {
  try {
    return base64Decode(field(json, key));
  } on FormatException {
    // Without the value, which can be very long.
    throw ArgumentError.value('...', key, 'Expected Base64.');
  }
}

/// Whether [a] and [b] hold equal elements in the same order.
bool listEquals<T>(List<T> a, List<T> b) =>
    a.length == b.length &&
    Iterable<int>.generate(a.length).every((i) => a[i] == b[i]);
