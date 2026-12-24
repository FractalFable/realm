import 'dart:convert';
import 'dart:typed_data';

/// The server's master keys, which encrypt the key of every secret. They are
/// never in the database, so a leaked backup reveals no secret.
///
/// There is more than one only while the operator changes the master key.
final class MasterKeys._(final Map<int, Uint8List> _byVersion) {
  /// Reads the setting that holds the master keys.
  ///
  /// It is either one key (32 random bytes in Base64), which gets version 1, or
  /// a list such as `2:<new key>,1:<old key>`. The highest version encrypts.
  ///
  /// Throws a [FormatException], which never quotes the setting.
  factory MasterKeys.parse(String setting) {
    final entries = setting
        .split(RegExp(r'[\s,]+'))
        .where((entry) => entry.isNotEmpty)
        .toList();
    if (entries.isEmpty) {
      throw const FormatException('There is no master key.');
    }
    final byVersion = <int, Uint8List>{};
    for (final entry in entries) {
      final (version, key) = switch (entry.split(':')) {
        [final key] when entries.length == 1 => (1, key),
        [final version, final key] => (_version(version), key),
        _ => throw const FormatException(
          'Write several master keys as 2:<new key>,1:<old key>.',
        ),
      };
      if (byVersion.containsKey(version)) {
        throw FormatException('There are two master keys $version.');
      }
      final bytes = _decode(key);
      if (byVersion.values.any((other) => _isSame(other, bytes))) {
        throw const FormatException('Two versions have the same master key.');
      }
      byVersion[version] = bytes;
    }
    return MasterKeys._(byVersion);
  }

  /// The version that encrypts.
  late final int current = _byVersion.keys.reduce((a, b) => a > b ? a : b);

  /// The key with this [version], or `null` if the operator removed it.
  Uint8List? operator [](int version) => _byVersion[version];

  static int _version(String text) {
    // At most nine digits, so that it fits a Postgres integer.
    if (!RegExp(r'^[1-9][0-9]{0,8}$').hasMatch(text)) {
      throw const FormatException(
        'The version of a master key must be a number from 1.',
      );
    }
    return int.parse(text);
  }

  static Uint8List _decode(String text) {
    Uint8List? bytes;
    try {
      bytes = base64.decode(base64.normalize(text));
    } on FormatException {
      // Its message quotes the key.
    }
    // One repeated byte is a placeholder and not a random key.
    if (bytes == null || bytes.length != 32 || bytes.toSet().length == 1) {
      throw const FormatException(
        'A master key must be 32 random bytes in Base64. '
        'Make one with `openssl rand -base64 32`.',
      );
    }
    return bytes;
  }

  static bool _isSame(Uint8List a, Uint8List b) =>
      Iterable<int>.generate(a.length).every((i) => a[i] == b[i]);

  /// Without the keys, which must not end up in a log.
  @override
  String toString() => 'MasterKeys(versions: ${_byVersion.keys.join(', ')})';
}
