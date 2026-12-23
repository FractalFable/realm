import 'package:realm_auth/src/crypto/secret_token.dart';
import 'package:test/test.dart';

void main() {
  test('tokens are long, different, and safe in links and cookies', () {
    final tokens = {for (var i = 0; i < 100; i++) newSecretToken()};
    expect(tokens, hasLength(100));
    expect(tokens, everyElement(matches(r'^[A-Za-z0-9_-]{43}$')));
  });

  test('the stored form is the SHA-256 hash', () {
    final hex = [
      for (final byte in hashSecretToken('abc'))
        byte.toRadixString(16).padLeft(2, '0'),
    ].join();
    expect(
      hex,
      'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
    );
  });
}
