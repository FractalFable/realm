import 'dart:convert';
import 'dart:typed_data';

import 'package:realm_vault/realm_vault.dart';
import 'package:test/test.dart';

String _key(int first) => base64.encode([first, ...List.filled(31, 7)]);

const _venue = '0b7e6a52-3c1d-4f7e-9a59-2f1f0c6d8e11';
const _label = SecretLabel(owner: _venue, provider: 'payments');
const _secret = 'example-key-0123456789';

void main() {
  final vault = KeyVault(MasterKeys.parse(_key(1)));
  final unreadable = throwsA(isA<UnreadableSecretException>());

  Uint8List flip(Uint8List bytes, int index) =>
      Uint8List.fromList(bytes)..[index] ^= 1;

  test('opens what it sealed', () async {
    for (final secret in ['', 'x', _secret, 'č' * 5000]) {
      final sealed = await vault.seal(_label, secret);
      expect(sealed.masterKeyVersion, 1);
      expect(sealed.wrappedKey, hasLength(24 + 32 + 16));
      expect(sealed.ciphertext, hasLength(utf8.encode(secret).length + 40));
      expect(await vault.open(_label, sealed), secret);
    }
  });

  test('refuses text that would come back changed', () async {
    for (final secret in ['\ufeffabc', 'a\ud800b']) {
      await expectLater(vault.seal(_label, secret), throwsArgumentError);
    }
  });

  test('the same secret never looks the same', () async {
    final a = await vault.seal(_label, _secret);
    final b = await vault.seal(_label, _secret);
    expect(a.wrappedKey, isNot(b.wrappedKey));
    expect(a.wrappedKey.take(24), isNot(b.wrappedKey.take(24)));
    expect(a.ciphertext.take(24), isNot(b.ciphertext.take(24)));
  });

  test('still opens what an earlier release sealed', () async {
    final sealed = SealedSecret(
      masterKeyVersion: 1,
      wrappedKey: base64.decode(
        '7bc6wJfpBfyrzjqi4bCGnB6tGFae1dtNOTTo4i3CYXwKdhebTVuYcbuzn6yq'
        'e+dpD1UHIQRNtd21D7iCHj5Kcaxz1cxmabSL',
      ),
      ciphertext: base64.decode(
        'lckslD0Thf02chKFXyFqYXIP+mesGv3+4JN1IkWrTiKnGrSIKxihdcIJmhda'
        'I5AU0uYogBVIsGMqbfvnJuU=',
      ),
    );
    expect(await vault.open(_label, sealed), _secret);
  });

  test('refuses a secret that was moved to another label', () async {
    final sealed = await vault.seal(_label, _secret);
    for (final other in const [
      SecretLabel(owner: _venue, provider: 'email'),
      SecretLabel(owner: 'other', provider: 'payments'),
      SecretLabel(owner: '${_venue}p', provider: 'ayments'),
    ]) {
      await expectLater(vault.open(other, sealed), unreadable);
      await expectLater(vault.rewrap(other, sealed), unreadable);
    }
  });

  test('refuses parts of two secrets', () async {
    final a = await vault.seal(_label, _secret);
    final b = await vault.seal(_label, _secret);
    final mixed = SealedSecret(
      masterKeyVersion: 1,
      wrappedKey: a.wrappedKey,
      ciphertext: b.ciphertext,
    );
    await expectLater(vault.open(_label, mixed), unreadable);
    await expectLater(vault.rewrap(_label, mixed), unreadable);
  });

  test('refuses changed or cut off data', () async {
    final sealed = await vault.seal(_label, _secret);
    final SealedSecret(:wrappedKey, :ciphertext) = sealed;
    SealedSecret copy({Uint8List? key, Uint8List? text}) => SealedSecret(
      masterKeyVersion: 1,
      wrappedKey: key ?? wrappedKey,
      ciphertext: text ?? ciphertext,
    );
    for (final changed in [
      for (var i = 0; i < wrappedKey.length; i++)
        copy(key: flip(wrappedKey, i)),
      for (var i = 0; i < ciphertext.length; i++)
        copy(text: flip(ciphertext, i)),
      for (final length in [0, 39, 40, ciphertext.length - 1])
        copy(text: Uint8List.sublistView(ciphertext, 0, length)),
      for (final length in [0, 39, 40, 71])
        copy(key: Uint8List.sublistView(wrappedKey, 0, length)),
    ]) {
      await expectLater(vault.open(_label, changed), unreadable);
    }
  });

  test('refuses another master key with the same version', () async {
    final sealed = await vault.seal(_label, _secret);
    final other = KeyVault(MasterKeys.parse(_key(2)));
    await expectLater(other.open(_label, sealed), unreadable);
  });

  test('moves to a new master key, and then needs only that one', () async {
    final old = await vault.seal(_label, _secret);
    expect(vault.needsRewrap(old), isFalse);
    final both = KeyVault(MasterKeys.parse('2:${_key(2)},1:${_key(1)}'));
    expect(both.needsRewrap(old), isTrue);
    expect(await both.open(_label, old), _secret);

    final moved = await both.rewrap(_label, old);
    expect(both.needsRewrap(moved), isFalse);
    expect(moved.wrappedKey, isNot(old.wrappedKey));
    final onlyNew = KeyVault(MasterKeys.parse('2:${_key(2)}'));
    expect(await onlyNew.open(_label, moved), _secret);
    await expectLater(
      onlyNew.open(_label, old),
      throwsA(
        isA<MissingMasterKeyException>().having((e) => e.version, 'version', 1),
      ),
    );
  });

  test('the version of the master key is authenticated', () async {
    // The same key as version 1 and 2, in two servers.
    final sealed = await vault.seal(_label, _secret);
    final renamed = SealedSecret(
      masterKeyVersion: 2,
      wrappedKey: sealed.wrappedKey,
      ciphertext: sealed.ciphertext,
    );
    final asTwo = KeyVault(MasterKeys.parse('2:${_key(1)}'));
    await expectLater(asTwo.open(_label, renamed), unreadable);
  });

  test('shows only the end of a long secret', () {
    expect(maskedKeyHint('0123456789abcdef'), '...cdef');
    expect(maskedKeyHint('0123456789abcde'), isNull);
    expect(maskedKeyHint(''), isNull);
    expect(maskedKeyHint('0123456789abcde '), isNull);
    expect(maskedKeyHint('0123456789abcdeč'), isNull);
  });
}
