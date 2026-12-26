import 'dart:collection';

/// Reads a JSON object that somebody outside this repository wrote, and refuses
/// what it does not know: a misspelled or newer field that is skipped would
/// make a card or a rule do something else than its author wrote.
///
/// All methods throw an [ArgumentError] that says where the mistake is.
final class JsonFields {
  /// Wraps [value], which has to be an object. [where] names it in errors.
  JsonFields(Object? value, this.where) : _json = asObject(value, where);

  final Map<String, Object?> _json;
  final _read = <String>{};

  /// What this object is, for errors.
  final String where;

  /// [value] as an object, or an error about [where].
  static Map<String, Object?> asObject(Object? value, String where) {
    if (value is Map && value.keys.every((key) => key is String)) {
      return value.cast<String, Object?>();
    }
    throw ArgumentError.value(value, where, '$where must be an object.');
  }

  /// All names in this object. Counts as reading them.
  Iterable<String> get names {
    _read.addAll(_json.keys);
    return _json.keys;
  }

  /// Whether [name] is there.
  bool has(String name) => _json[name] != null;

  /// The raw value of [name].
  Object? operator [](String name) {
    _read.add(name);
    return _json[name];
  }

  /// Refuses this object because of [name].
  Never refuse(String name, String problem) => throw ArgumentError.value(
    _json[name],
    name,
    '"$name" of $where $problem',
  );

  T? _optional<T>(String name, String type) {
    final value = this[name];
    if (value is T?) {
      return value;
    }
    refuse(name, 'must be $type.');
  }

  /// A text that is not empty.
  String text(String name) {
    final value = optionalText(name);
    if (value == null || value.trim().isEmpty) {
      refuse(name, 'is missing.');
    }
    return value;
  }

  String? optionalText(String name) => _optional<String>(name, 'a text');

  int number(String name, {int? min}) =>
      optionalNumber(name, min: min) ?? refuse(name, 'is missing.');

  int? optionalNumber(String name, {int? min}) {
    final value = _optional<int>(name, 'a whole number');
    if (value != null && min != null && value < min) {
      refuse(name, 'must be at least $min.');
    }
    return value;
  }

  bool flag(String name, {bool orElse = false}) =>
      _optional<bool>(name, 'true or false') ?? orElse;

  /// One of [values], by its name.
  T choice<T extends Enum>(String name, List<T> values, {T? orElse}) {
    final value = optionalText(name);
    if (value == null) {
      return orElse ?? refuse(name, 'is missing.');
    }
    return values.asNameMap()[value] ??
        refuse(name, 'must be one of ${values.map((v) => v.name).join(', ')}.');
  }

  /// A list, or an empty one if it is not there.
  List<Object?> list(String name) =>
      _optional<List<Object?>>(name, 'a list') ?? const [];

  List<String> texts(String name) => [
    for (final item in list(name))
      if (item is String) item else refuse(name, 'may only have texts.'),
  ];

  /// The object at [name], or an empty one if it is not there.
  JsonFields object(String name) =>
      JsonFields(this[name] ?? const <String, Object?>{}, '"$name" of $where');

  /// Refuses this object if it has a field that nobody asked for.
  void done() {
    for (final name in _json.keys) {
      if (!_read.contains(name)) {
        refuse(name, 'is not something that this version knows.');
      }
    }
  }
}

/// Decodes [value] with [decode], and refuses what [decode] did not look at.
/// Every error is an [ArgumentError] that names [where].
T readStrictly<T>(
  Object? value,
  String where,
  T Function(Map<String, Object?> json) decode,
) {
  final json = _Watched(JsonFields.asObject(value, where));
  final T result;
  try {
    result = decode(json);
    // Decoders report a mistake as an ArgumentError or a failed cast.
    // ignore: avoid_catching_errors
  } on ArgumentError catch (error) {
    throw ArgumentError.value(
      error.invalidValue,
      error.name,
      '${error.message} (in $where, "${error.name}")',
    );
    // A failed cast is a TypeError.
    // ignore: avoid_catching_errors
  } on TypeError catch (error) {
    throw ArgumentError.value(value, where, '$where has a wrong type: $error');
  }
  if (json.unread() case final name?) {
    throw ArgumentError.value(
      value,
      name,
      '"$name" of $where is not something that this version knows.',
    );
  }
  return result;
}

/// An object that remembers which of its fields were read.
class _Watched extends UnmodifiableMapBase<String, Object?> {
  _Watched(this._json);

  final Map<String, Object?> _json;
  final _seen = <String, Object?>{};

  static Object? _watch(Object? value) => switch (value) {
    final Map<Object?, Object?> map
        when map.keys.every((key) => key is String) =>
      _Watched(map.cast<String, Object?>()),
    final List<Object?> list => [for (final item in list) _watch(item)],
    _ => value,
  };

  @override
  Object? operator [](Object? key) {
    if (key is! String || !_json.containsKey(key)) {
      return null;
    }
    return _seen.putIfAbsent(key, () => _watch(_json[key]));
  }

  @override
  Iterable<String> get keys => _json.keys;

  /// The path of a field that nobody read, or `null`.
  String? unread() {
    for (final key in _json.keys) {
      if (!_seen.containsKey(key)) {
        return key;
      }
      if (_unreadIn(_seen[key]) case final path?) {
        return '$key.$path';
      }
    }
    return null;
  }

  static String? _unreadIn(Object? value) => switch (value) {
    final _Watched object => object.unread(),
    final List<Object?> list => list.map(_unreadIn).nonNulls.firstOrNull,
    _ => null,
  };
}
