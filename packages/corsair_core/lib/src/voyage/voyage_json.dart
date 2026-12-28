import 'package:meta/meta.dart';

import '../deck.dart';

/// Reads one object of a pack's `voyage` part, and says where a mistake is.
///
/// Every mistake is a [FormatException], also a key that nobody knows, because
/// a misspelled one would otherwise do nothing.
@internal
class VoyageReader {
  /// Creates a [VoyageReader] for [json], which may have only [keys].
  VoyageReader(this.json, this.where, Set<String> keys) {
    for (final key in json.keys) {
      if (!keys.contains(key)) {
        throw FormatException('$where: unknown key "$key"');
      }
    }
  }

  /// Creates a [VoyageReader] for [json], whose keys are IDs of cards.
  VoyageReader.byCard(this.json, this.where) {
    final ids = <String>{};
    for (final id in json.keys) {
      if (!ids.add(id.toUpperCase())) {
        throw FormatException('$where: "$id" twice');
      }
    }
  }

  /// The object.
  final Map<String, Object?> json;

  /// Its place in the file, for messages.
  final String where;

  static final _id = RegExp(r'^[a-z0-9][a-z0-9_-]*$');

  Never _wrong(String key, String expected) =>
      throw FormatException('$where: "$key" should be $expected');

  /// A short name of small letters, digits, `_` and `-`.
  String id(String key) {
    final value = json[key];
    return value is String && _id.hasMatch(value)
        ? value
        : _wrong(key, 'an ID of small letters, digits, "_" and "-"');
  }

  /// A text that is not empty.
  String text(String key) => optionalText(key) ?? _wrong(key, 'a text');

  /// A text that is not empty, or `null` if there is none.
  String? optionalText(String key) => switch (json[key]) {
    null => null,
    final String value when value.trim().isNotEmpty => value.trim(),
    _ => _wrong(key, 'a text'),
  };

  /// A whole number, or [fallback] if there is none.
  int number(String key, {int fallback = 0, int? min, int? max}) {
    final value = json[key] ?? fallback;
    if (value is! int) {
      _wrong(key, 'a whole number');
    }
    if ((min != null && value < min) || (max != null && value > max)) {
      _wrong(key, switch ((min, max)) {
        (final min?, null) => 'at least $min',
        (null, final max?) => 'at most $max',
        _ => 'from $min to $max',
      });
    }
    return value;
  }

  /// A size from 0 to 1, or 0 if there is none.
  double size(String key) => switch (json[key]) {
    null => 0,
    final num value when value >= 0 && value <= 1 => value.toDouble(),
    _ => _wrong(key, 'from 0 to 1'),
  };

  static final _color = RegExp(r'^#(?:[0-9a-fA-F]{2})?[0-9a-fA-F]{6}$');

  /// A color as 0xAARRGGBB, written as `#RRGGBB` or `#AARRGGBB`.
  int color(String key) {
    final value = json[key];
    if (value is! String || !_color.hasMatch(value)) {
      _wrong(key, 'a color such as #1B6FA8');
    }
    final number = int.parse(value.substring(1), radix: 16);
    return value.length == 7 ? 0xFF000000 + number : number;
  }

  /// `true` or `false`; `false` if there is nothing.
  bool flag(String key) => switch (json[key]) {
    null => false,
    final bool value => value,
    _ => _wrong(key, 'true or false'),
  };

  /// A list of texts, empty if there is none.
  List<String> texts(String key) => switch (json[key]) {
    null => const [],
    final List<Object?> list when list.every((item) => item is String) =>
      list.cast<String>(),
    _ => _wrong(key, 'a list of texts'),
  };

  /// A list of objects, empty if there is none.
  List<Map<String, Object?>> objects(String key) => switch (json[key]) {
    null => const [],
    final List<Object?> list
        when list.every((item) => item is Map<String, Object?>) =>
      list.cast<Map<String, Object?>>(),
    _ => _wrong(key, 'a list of objects'),
  };

  /// An object, or `null` if there is none.
  Map<String, Object?>? object(String key) => switch (json[key]) {
    null => null,
    final Map<String, Object?> value => value,
    _ => _wrong(key, 'an object'),
  };

  /// One of [values], by its name, or [fallback] if there is none.
  T choice<T extends Enum>(String key, List<T> values, T fallback) {
    final name = json[key];
    if (name == null) {
      return fallback;
    }
    for (final value in values) {
      if (value.name == name) {
        return value;
      }
    }
    return _wrong(key, 'one of ${values.map((v) => v.name).join(', ')}');
  }

  /// The cards of a deck.
  List<DeckEntry> deck(String key) => [
    for (final entry in objects(key))
      VoyageReader(entry, '$where.$key', const {
        'cardId', 'count', //
      }).guard(key, () => DeckEntry.fromJson(entry)),
  ];

  /// What [read] makes of [key], with its mistakes turned into messages.
  T guard<T>(String key, T Function() read) {
    try {
      return read();
      // The readers of cards and abilities report mistakes this way.
      // ignore: avoid_catching_errors
    } on ArgumentError catch (error) {
      throw FormatException('$where: "$key": $error');
      // Some of them cast without looking.
      // ignore: avoid_catching_errors
    } on TypeError catch (error) {
      throw FormatException('$where: "$key": $error');
    }
  }
}
