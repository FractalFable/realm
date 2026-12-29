import 'dart:io';

import 'package:realm_core/realm_core.dart' show parseHttpUri;

/// Reads the settings of a server from its [environment].
///
/// Every method throws a [StateError] that explains a wrong value, so that a
/// typing mistake stops the server instead of going unnoticed.
class const ServerSettings(final Map<String, String> environment) {
  /// The setting [name], or `null` if it is unset or blank, as Docker Compose
  /// passes on a variable that nobody filled in.
  String? read(String name) {
    final value = environment[name]?.trim() ?? '';
    return value.isEmpty ? null : value;
  }

  /// A setting that is `true` or `false`.
  bool readSwitch(String name, {required bool ifUnset}) => switch (read(name)) {
    null => ifUnset,
    'true' => true,
    'false' => false,
    final other => throw StateError(
      '$name must be true or false, not "$other".',
    ),
  };

  /// A color such as `1D4ED8`, as opaque ARGB.
  int readColor(String name, {required int ifUnset}) {
    final text = read(name);
    if (text == null) {
      return ifUnset;
    }
    final digits = RegExp(r'^#?([0-9a-fA-F]{6})$').firstMatch(text)?[1];
    if (digits == null) {
      throw StateError('$name must be a color such as 1D4ED8, not "$text".');
    }
    return 0xFF000000 | int.parse(digits, radix: 16);
  }

  /// The folder that [name] points at, or else [ifUnset].
  Directory readFolder(String name, {required Directory ifUnset}) =>
      switch (read(name)) {
        null => ifUnset,
        final path => Directory(path),
      };

  /// `HOST`, where the server listens. By default only this computer reaches it.
  String get host => read('HOST') ?? '127.0.0.1';

  /// `PORT`, where `0` takes any free one.
  int readPort({int ifUnset = 8080}) {
    final text = read('PORT');
    if (text == null) {
      return ifUnset;
    }
    final port = int.tryParse(text);
    if (port == null || port < 0 || port > 65535) {
      throw StateError('PORT must be a number from 0 to 65535, not "$text".');
    }
    return port;
  }

  /// `TRUST_PROXY`, as for `RateLimiter`.
  bool get trustProxy => readSwitch('TRUST_PROXY', ifUnset: false);

  /// `PUBLIC_URL`, where people reach this server, or `null` if the operator has
  /// not said. The apps and their cookies need the root of the address.
  Uri? get publicUrl {
    final text = read('PUBLIC_URL');
    if (text == null) {
      return null;
    }
    try {
      final url = parseHttpUri(
        text,
        'PUBLIC_URL',
        allowFragment: false,
        allowQuery: false,
      );
      if (url.path.isEmpty || url.path == '/') {
        return url;
      }
      // Realm's validation reports a bad URI as ArgumentError.
      // ignore: avoid_catching_errors
    } on ArgumentError {
      // Explained below.
    }
    throw StateError(
      'PUBLIC_URL must be the root address of this server without a path, '
      'not "$text".',
    );
  }
}
