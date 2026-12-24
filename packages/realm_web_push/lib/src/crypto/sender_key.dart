import 'dart:convert';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

import 'p256.dart';

/// The key that a server proves with that a notification is its own (VAPID, RFC
/// 8292). A browser that subscribed with [publicKey] hears from no other server.
final class SenderKey._(final ECPrivateKey _key) {
  /// Makes a new random key.
  factory SenderKey.generate() => SenderKey._(newPrivateKey());

  /// Reads what [secret] returned. Throws a [FormatException], which never
  /// quotes it, if this is not a key.
  factory SenderKey.parse(String secret) {
    ECPrivateKey? key;
    try {
      key = privateKeyFrom(base64Url.decode(base64Url.normalize(secret)));
    } on FormatException {
      // Its message quotes the key.
    }
    return key == null
        ? throw const FormatException('This is not the key of a sender.')
        : SenderKey._(key);
  }

  /// The key itself. Store it encrypted, and never log it.
  String get secret => _encode(to32Bytes(_key.d!));

  /// What a browser needs to subscribe, as `applicationServerKey`.
  late final String publicKey = _encode(encodePoint(publicPointOf(_key)));

  /// The `Authorization` header for the push service at [audience], such as
  /// `https://push.example.com`. It is valid until [expiresAt], at most a day
  /// from now. [contact] is where the push service reaches the operator: an
  /// `https` or `mailto` address.
  String authorize({
    required String audience,
    required DateTime expiresAt,
    required Uri contact,
  }) {
    final content = [
      {'typ': 'JWT', 'alg': 'ES256'},
      {
        'aud': audience,
        'exp': expiresAt.millisecondsSinceEpoch ~/ 1000,
        'sub': '$contact',
      },
    ].map((part) => _encode(utf8.encode(jsonEncode(part)))).join('.');
    // Without randomness, so a bad random number cannot give the key away.
    final signer = ECDSASigner(SHA256Digest(), HMac(SHA256Digest(), 64))
      ..init(true, PrivateKeyParameter<ECPrivateKey>(_key));
    final signature =
        signer.generateSignature(ascii.encode(content)) as ECSignature;
    final signed = _encode([
      ...to32Bytes(signature.r),
      ...to32Bytes(signature.s),
    ]);
    return 'vapid t=$content.$signed, k=$publicKey';
  }

  static String _encode(List<int> bytes) =>
      base64Url.encode(Uint8List.fromList(bytes)).replaceAll('=', '');

  /// Without the private key, which must not end up in a log.
  @override
  String toString() => 'SenderKey($publicKey)';
}
