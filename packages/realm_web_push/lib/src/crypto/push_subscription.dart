import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:meta/meta.dart';
import 'package:pointycastle/export.dart';

import 'p256.dart';

/// Where one browser receives notifications, and the keys that only it can read
/// them with.
@immutable
class PushSubscription._(
  /// The address at the browser's push service. Whoever knows it can try to
  /// reach the browser, so keep it out of logs.
  final Uri endpoint,
  final ECPoint _browserKey,
  final Uint8List _secret,
) {
  /// Reads what a browser says about its subscription: the [endpoint], and
  /// [p256dh] and [auth] in Base64url. Returns `null` if any of it is invalid.
  ///
  /// The server calls [endpoint], so it has to belong to a push service that
  /// [isKnownPushService] knows. Anything else could be a way into the
  /// operator's own network.
  static PushSubscription? tryParse({
    required String endpoint,
    required String p256dh,
    required String auth,
  }) {
    final address = endpoint.length > maxEndpointLength
        ? null
        : Uri.tryParse(endpoint);
    final point = switch (_decode(p256dh)) {
      final bytes? => decodePoint(bytes),
      null => null,
    };
    final secret = _decode(auth);
    return address == null ||
            !isKnownPushService(address) ||
            point == null ||
            secret == null ||
            secret.length != 16
        ? null
        : PushSubscription._(address, point, secret);
  }

  /// The longest endpoint that is accepted. Real ones have a few hundred
  /// characters.
  static const maxEndpointLength = 1024;

  /// The longest text that [encrypt] takes, in bytes of UTF-8. A push service
  /// has to accept 4096 bytes in all.
  static const maxTextLength = 4096 - _headerLength - 16 - 1;

  static const _headerLength = 16 + 4 + 1 + pointLength;

  /// Encrypts [text] so that only this browser can read it, and not the push
  /// service (RFC 8291). The result is the body for `aes128gcm`.
  Uint8List encrypt(String text) {
    final random = Random.secure();
    return encryptWith(
      text,
      ephemeral: newPrivateKey(),
      salt: Uint8List.fromList([
        for (var i = 0; i < 16; i++) random.nextInt(256),
      ]),
    );
  }

  /// [encrypt] with a key and a [salt] that are known. Using either twice would
  /// break the encryption.
  @visibleForTesting
  Uint8List encryptWith(
    String text, {
    required ECPrivateKey ephemeral,
    required Uint8List salt,
  }) {
    final plaintext = utf8.encode(text);
    if (plaintext.length > maxTextLength) {
      throw ArgumentError('It has more than $maxTextLength bytes.', 'text');
    }
    final ourKey = encodePoint(publicPointOf(ephemeral));
    final agreement = ECDHBasicAgreement()..init(ephemeral);
    final shared = to32Bytes(
      agreement.calculateAgreement(ECPublicKey(_browserKey, p256)),
    );
    final ikm = _expand(_hmac(_secret, shared), [
      ...ascii.encode('WebPush: info\x00'),
      ...encodePoint(_browserKey),
      ...ourKey,
    ], 32);
    final prk = _hmac(salt, ikm);
    final key = _expand(
      prk,
      ascii.encode('Content-Encoding: aes128gcm\x00'),
      16,
    );
    final nonce = _expand(prk, ascii.encode('Content-Encoding: nonce\x00'), 12);
    final cipher = GCMBlockCipher(AESEngine())
      ..init(true, AEADParameters(KeyParameter(key), 128, nonce, Uint8List(0)));
    return Uint8List.fromList([
      ...salt,
      ...const [0, 0, 16, 0], // Records of 4096 bytes. There is only one.
      ourKey.length,
      ...ourKey,
      // The 2 marks the last record.
      ...cipher.process(Uint8List.fromList([...plaintext, 2])),
    ]);
  }

  /// Without the address, which must not end up in a log.
  @override
  String toString() => 'PushSubscription(${endpoint.host})';
}

/// Whether [endpoint] is an address at one of the push services that browsers
/// use: those of Google, Mozilla, Apple, and Microsoft.
bool isKnownPushService(Uri endpoint) {
  final host = endpoint.host;
  return endpoint.isScheme('https') &&
      endpoint.userInfo.isEmpty &&
      endpoint.port == 443 &&
      !endpoint.hasFragment &&
      // Nothing that another URL parser could read as another host.
      _plainHost.hasMatch(host) &&
      (host == 'fcm.googleapis.com' ||
          host.endsWith('.push.services.mozilla.com') ||
          host.endsWith('.push.apple.com') ||
          host.endsWith('.notify.windows.com'));
}

final _plainHost = RegExp(r'^[a-z0-9-]+(\.[a-z0-9-]+)+$');

Uint8List? _decode(String text) {
  if (text.length > 100) {
    return null;
  }
  try {
    return base64Url.decode(base64Url.normalize(text));
  } on FormatException {
    return null;
  }
}

Uint8List _hmac(Uint8List key, List<int> data) => (HMac(
  SHA256Digest(),
  64,
)..init(KeyParameter(key))).process(Uint8List.fromList(data));

/// The first [length] bytes, at most 32, of what HKDF makes from [key].
Uint8List _expand(Uint8List key, List<int> info, int length) =>
    Uint8List.sublistView(_hmac(key, [...info, 1]), 0, length);
