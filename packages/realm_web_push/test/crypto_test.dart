import 'dart:convert';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';
import 'package:realm_web_push/realm_web_push.dart';
import 'package:realm_web_push/src/crypto/p256.dart';
import 'package:test/test.dart';

// The example in RFC 8291, section 5 and appendix A.
const _text = 'When I grow up, I want to be a watermelon';
const _browserKey =
    'BCVxsr7N_eNgVRqvHtD0zTZsEc6-VV-JvLexhqUzORcxaOzi6-AYWXvTBHm4bjyPjs7Vd8pZ'
    'GH6SRpkNtoIAiw4';
const _browserPrivateKey = 'q1dXpw3UpT5VOmu_cf_v6ih07Aems3njxI-JWgLcM94';
const _secret = 'BTBZMqHH6r4Tts7J_aSIgg';
const _message =
    'DGv6ra1nlYgDCS1FRnbzlwAAEABBBP4z9KsN6nGRTbVYI_c7VJSPQTBtkgcy27ml'
    'mlMoZIIgDll6e3vCYLocInmYWAmS6TlzAC8wEqKK6PBru3jl7A_yl95bQpu6cVPT'
    'pK4Mqgkf1CXztLVBSt2Ks3oZwbuwXPXLWyouBWLVWGNWQexSgSxsj_Qulcy4a-fN';

const _endpoint = 'https://fcm.googleapis.com/fcm/send/abc';

Uint8List _bytes(String text) => base64Url.decode(base64Url.normalize(text));

PushSubscription? _parse({
  String endpoint = _endpoint,
  String p256dh = _browserKey,
  String auth = _secret,
}) => .tryParse(endpoint: endpoint, p256dh: p256dh, auth: auth);

/// Decrypts [body] as the browser of the example does.
String _decrypt(Uint8List body) {
  final browserKey = privateKeyFrom(_bytes(_browserPrivateKey))!;
  final senderKey = body.sublist(21, 86);
  final shared = (ECDHBasicAgreement()..init(browserKey)).calculateAgreement(
    ECPublicKey(decodePoint(senderKey), p256),
  );
  Uint8List hkdf(List<int> salt, List<int> key, List<int> info, int length) {
    final hkdf = HKDFKeyDerivator(SHA256Digest())
      ..init(
        HkdfParameters(
          Uint8List.fromList(key),
          length,
          Uint8List.fromList(salt),
          Uint8List.fromList(info),
        ),
      );
    return hkdf.process(Uint8List(0));
  }

  final ikm = hkdf(_bytes(_secret), to32Bytes(shared), [
    ...ascii.encode('WebPush: info\x00'),
    ..._bytes(_browserKey),
    ...senderKey,
  ], 32);
  final salt = body.sublist(0, 16);
  final cipher = GCMBlockCipher(AESEngine())
    ..init(
      false,
      AEADParameters(
        KeyParameter(
          hkdf(salt, ikm, ascii.encode('Content-Encoding: aes128gcm\x00'), 16),
        ),
        128,
        hkdf(salt, ikm, ascii.encode('Content-Encoding: nonce\x00'), 12),
        Uint8List(0),
      ),
    );
  final padded = cipher.process(body.sublist(86));
  expect(padded.last, 2);
  return utf8.decode(padded.sublist(0, padded.length - 1));
}

void main() {
  test('encrypts the example of RFC 8291', () {
    final body = _parse()!.encryptWith(
      _text,
      ephemeral: privateKeyFrom(
        _bytes('yfWPiYE-n46HLnH0KqZOF1fJJU3MYrct3AELtAQ-oRw'),
      )!,
      salt: _bytes('DGv6ra1nlYgDCS1FRnbzlw'),
    );
    expect(base64Url.encode(body).replaceAll('=', ''), _message);
    expect(_decrypt(body), _text);
  });

  test('uses a new key and salt each time, up to the longest text', () {
    final subscription = _parse()!;
    final longest = 'č' * (PushSubscription.maxTextLength ~/ 2);
    final first = subscription.encrypt(longest);
    final second = subscription.encrypt(longest);
    expect(first.length, lessThanOrEqualTo(4096));
    expect(first.sublist(0, 16), isNot(second.sublist(0, 16)));
    expect(first.sublist(21, 86), isNot(second.sublist(21, 86)));
    expect(_decrypt(first), longest);
    expect(_decrypt(subscription.encrypt('')), '');
    expect(() => subscription.encrypt('$longest--'), throwsArgumentError);
  });

  test('refuses keys that a browser would not have', () {
    final key = _bytes(_browserKey);
    String changed(int index, int value) =>
        base64Url.encode([...key]..[index] = value);
    for (final p256dh in [
      '',
      'not base64!',
      _browserKey.substring(0, 80),
      changed(64, key[64] ^ 1), // Not on the curve.
      changed(0, 2),
      base64Url.encode([4, ...List.filled(64, 0)]),
      base64Url.encode([4, ...List.filled(64, 255)]),
      base64Url.encode([...key, 0]),
      'A' * 100000,
    ]) {
      expect(_parse(p256dh: p256dh), isNull, reason: p256dh);
    }
    for (final auth in ['', '!', 'BTBZMqHH6r4Tts7J_aSI', '${_secret}AA']) {
      expect(_parse(auth: auth), isNull, reason: auth);
    }
  });

  test('calls only push services that browsers use', () {
    for (final endpoint in [
      _endpoint,
      'https://updates.push.services.mozilla.com/wpush/v2/abc',
      'https://web.push.apple.com/abc',
      'https://wns2-par02p.notify.windows.com/w/?token=abc%2b',
    ]) {
      expect(_parse(endpoint: endpoint), isNotNull, reason: endpoint);
    }
    for (final endpoint in [
      '',
      'http://fcm.googleapis.com/fcm/send/abc',
      'https://fcm.googleapis.com:8443/fcm/send/abc',
      'https://user@fcm.googleapis.com/fcm/send/abc',
      'https://fcm.googleapis.com@localhost/fcm/send/abc',
      'https://localhost/fcm.googleapis.com',
      'https://169.254.169.254/',
      'https://localhost#.push.apple.com/abc',
      'https://localhost?.push.apple.com/abc',
      r'https://localhost\.push.apple.com/abc',
      'https://localhost%2f.push.apple.com/abc',
      'https://localhost%00.push.apple.com/abc',
      'https://web.push.apple.com/abc#fragment',
      'https://web.push.apple.com.example.com/abc',
      'https://push.apple.com.example.com/abc',
      'https://evilpush.apple.com/abc',
      'https://storage.googleapis.com/abc',
      '$_endpoint${'a' * 1024}',
    ]) {
      expect(_parse(endpoint: endpoint), isNull, reason: endpoint);
    }
  });

  group('a sender', () {
    final key = SenderKey.parse(_browserPrivateKey);

    test('keeps its key, and shows only the public one', () {
      expect(key.publicKey, _browserKey);
      expect(key.secret, _browserPrivateKey);
      expect('$key', isNot(contains(_browserPrivateKey)));
      final other = SenderKey.generate();
      expect(other.publicKey, isNot(key.publicKey));
      expect(SenderKey.parse(other.secret).publicKey, other.publicKey);
      const order = '_____wAAAAD__________7zm-q2nF56E87nKwvxjJVE';
      for (final bad in ['', 'AAAA', '!', 'A' * 43, order]) {
        expect(
          () => SenderKey.parse(bad),
          throwsA(
            isA<FormatException>().having((e) => e.source, 'source', isNull),
          ),
          reason: bad,
        );
      }
    });

    test('signs who it is, for one push service and a short time', () {
      final header = key.authorize(
        audience: 'https://web.push.apple.com',
        expiresAt: DateTime.utc(2030),
        contact: Uri.parse('https://example.com'),
      );
      final match = RegExp(
        r'^vapid t=([\w-]+)\.([\w-]+)\.([\w-]+), k=([\w-]+)$',
      ).firstMatch(header)!;
      Object? json(int group) =>
          jsonDecode(utf8.decode(_bytes(match.group(group)!)));
      expect(json(1), {'typ': 'JWT', 'alg': 'ES256'});
      expect(json(2), {
        'aud': 'https://web.push.apple.com',
        'exp': 1893456000,
        'sub': 'https://example.com',
      });
      expect(match.group(4), key.publicKey);

      final signature = _bytes(match.group(3)!);
      expect(signature, hasLength(64));
      BigInt number(Uint8List bytes) => BigInt.parse(
        [for (final b in bytes) b.toRadixString(16).padLeft(2, '0')].join(),
        radix: 16,
      );
      bool isBy(String publicKey) =>
          (ECDSASigner(SHA256Digest())..init(
                false,
                PublicKeyParameter<ECPublicKey>(
                  ECPublicKey(decodePoint(_bytes(publicKey)), p256),
                ),
              ))
              .verifySignature(
                ascii.encode('${match.group(1)}.${match.group(2)}'),
                ECSignature(
                  number(signature.sublist(0, 32)),
                  number(signature.sublist(32)),
                ),
              );
      expect(isBy(key.publicKey), isTrue);
      expect(isBy(SenderKey.generate().publicKey), isFalse);
    });
  });
}
