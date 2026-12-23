import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/dart.dart' show DartSha256;

/// 256 random bits as text that fits in a cookie and in a link.
String newSecretToken() {
  final random = Random.secure();
  final bytes = List.generate(32, (_) => random.nextInt(256));
  return base64Url.encode(bytes).replaceAll('=', '');
}

/// What the database keeps instead of the [token] itself. One quick hash is
/// enough, because nobody can guess a random token of 128 bits or more.
Uint8List hashSecretToken(String token) =>
    Uint8List.fromList(const DartSha256().hashSync(utf8.encode(token)).bytes);
