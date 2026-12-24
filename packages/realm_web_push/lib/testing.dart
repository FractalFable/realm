/// A browser and a push service for tests of what a server sends.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

import 'src/crypto/p256.dart';

/// The browser's side of a subscription, which can read messages.
class TestPushBrowser({
  /// Where it gets its messages.
  final String endpoint =
      'https://web.push.apple.com/test', // realm-allow-url: only for tests
}) {
  final ECPrivateKey _key = newPrivateKey();
  final Uint8List _secret = Uint8List.fromList(List.generate(16, (i) => i));

  /// Its public key, as its Push API says it.
  late final String p256dh = _encode(encodePoint(publicPointOf(_key)));

  /// The secret it shares with the server.
  late final String auth = _encode(_secret);

  /// Decrypts the [body] of a request, or throws if it is for another browser.
  String decrypt(Uint8List body) {
    final salt = body.sublist(0, 16);
    final senderKey = body.sublist(21, 21 + pointLength);
    final shared = (ECDHBasicAgreement()..init(_key)).calculateAgreement(
      ECPublicKey(decodePoint(senderKey), p256),
    );
    final ikm = _hkdf(_secret, to32Bytes(shared), [
      ...ascii.encode('WebPush: info\x00'),
      ...encodePoint(publicPointOf(_key)),
      ...senderKey,
    ], 32);
    Uint8List part(String name, int length) =>
        _hkdf(salt, ikm, ascii.encode('Content-Encoding: $name\x00'), length);
    final cipher = GCMBlockCipher(AESEngine())
      ..init(
        false,
        AEADParameters(
          KeyParameter(part('aes128gcm', 16)),
          128,
          part('nonce', 12),
          Uint8List(0),
        ),
      );
    final padded = cipher.process(body.sublist(21 + pointLength));
    return utf8.decode(padded.sublist(0, padded.lastIndexOf(2)));
  }

  static Uint8List _hkdf(
    Uint8List salt,
    Uint8List key,
    List<int> info,
    int length,
  ) =>
      (HKDFKeyDerivator(SHA256Digest())
            ..init(HkdfParameters(key, length, salt, Uint8List.fromList(info))))
          .process(Uint8List(0));

  static String _encode(List<int> bytes) =>
      base64Url.encode(bytes).replaceAll('=', '');
}

/// Stands in for every push service, on a free local port and without TLS.
class TestPushService._(final HttpServer _server) {
  /// Starts one that takes every message.
  static Future<TestPushService> start() async {
    final service = TestPushService._(
      await HttpServer.bind(InternetAddress.loopbackIPv4, 0),
    );
    service._server.listen((request) async {
      final body = BytesBuilder();
      await request.forEach(body.add);
      service.messages.add((
        endpoint: Uri.https(request.headers.value('host')!)
            .resolveUri(request.uri)
            .toString(),
        body: body.takeBytes(),
      ));
      request.response.statusCode = service.statuses.isEmpty
          ? HttpStatus.created
          : service.statuses.removeAt(0);
      await request.response.close();
    });
    return service;
  }

  /// What came in, oldest first.
  final List<({String endpoint, Uint8List body})> messages = [];

  /// The answers to the next messages, instead of 201.
  final List<int> statuses = [];

  /// A client that comes here, whatever address it calls.
  HttpClient client() => HttpClient()
    ..findProxy = null
    ..connectionFactory = (_, _, _) =>
        Socket.startConnect(_server.address, _server.port);

  /// Stops it.
  Future<void> stop() => _server.close(force: true);
}
