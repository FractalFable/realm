import 'dart:convert';
import 'dart:typed_data';

import 'package:meta/meta.dart';
import 'package:realm_crypto/realm_crypto.dart';

import 'master_keys.dart';

/// Which secret it is. A sealed secret opens only with the label it was sealed
/// with, so in the database it cannot take the place of one with another label.
/// An older secret with the same label still opens.
@immutable
class const SecretLabel({
  /// The id of whoever it belongs to, such as the venue. The name of the app is
  /// not enough, because two servers could share a master key.
  required final String owner,

  /// What it is for, such as `payments`. Two secrets that are valid at the same
  /// time, such as a test key and a real one, need different names.
  required final String provider,
});

/// An encrypted secret, as the database keeps it.
@immutable
class const SealedSecret({
  /// The version of the master key that encrypted [wrappedKey].
  required final int masterKeyVersion,

  /// The secret's own key, encrypted with the master key.
  required final Uint8List wrappedKey,

  /// The secret, encrypted with its own key.
  required final Uint8List ciphertext,
});

/// A sealed secret that cannot be opened.
sealed class VaultException implements Exception {
  const VaultException(this._message);

  final String _message;

  @override
  String toString() => 'VaultException: $_message';
}

/// The master key that a secret needs is not set.
final class MissingMasterKeyException extends VaultException {
  /// Creates an exception for the master key [version].
  const MissingMasterKeyException(this.version)
    : super('Master key $version is not set.');

  /// The version of the missing key.
  final int version;
}

/// The master key is another one, the data was changed, or the label is wrong.
final class UnreadableSecretException extends VaultException {
  /// Creates an exception that says nothing about the secret.
  const UnreadableSecretException()
    : super('Wrong master key or label, or changed data.');
}

/// Encrypts secrets, each with a random key of its own, which it encrypts with
/// the master key.
///
/// Both use XChaCha20-Poly1305 with a random nonce, which comes first in the
/// result. The label is authenticated in both.
final class KeyVault(final MasterKeys _masterKeys) {
  static const _suite = RealmCipherSuite.xchacha20Poly1305;
  static const _cipher = RealmAeadCipher();

  /// Encrypts [secret] with the current master key.
  ///
  /// Throws an [ArgumentError] if [open] could not return exactly the same text,
  /// because it starts with a byte order mark or is not valid Unicode.
  Future<SealedSecret> seal(SecretLabel label, String secret) async {
    final plaintext = utf8.encode(secret);
    if (utf8.decode(plaintext) != secret) {
      throw ArgumentError('This text cannot be stored.', 'secret');
    }
    final key = RealmKeyDerivation.randomBytes(RealmAeadCipher.keyLengthBytes);
    return SealedSecret(
      masterKeyVersion: _masterKeys.current,
      wrappedKey: await _wrap(label, key),
      ciphertext: await _encrypt(key, plaintext, _secretAad(label)),
    );
  }

  /// Decrypts [sealed].
  ///
  /// Throws a [VaultException] if that is not possible.
  Future<String> open(SecretLabel label, SealedSecret sealed) async {
    final key = await _unwrap(label, sealed);
    final bytes = await _decrypt(key, sealed.ciphertext, _secretAad(label));
    return utf8.decode(bytes);
  }

  /// Whether [sealed] still uses an older master key. See [rewrap].
  bool needsRewrap(SealedSecret sealed) =>
      sealed.masterKeyVersion != _masterKeys.current;

  /// Encrypts the key of [sealed] with the current master key, so that the
  /// operator can remove the older one. Also checks that the secret opens.
  ///
  /// Throws a [VaultException] if it does not.
  Future<SealedSecret> rewrap(SecretLabel label, SealedSecret sealed) async {
    final key = await _unwrap(label, sealed);
    await _decrypt(key, sealed.ciphertext, _secretAad(label));
    return SealedSecret(
      masterKeyVersion: _masterKeys.current,
      wrappedKey: await _wrap(label, key),
      ciphertext: sealed.ciphertext,
    );
  }

  Future<Uint8List> _wrap(SecretLabel label, Uint8List key) => _encrypt(
    _masterKeys[_masterKeys.current]!,
    key,
    _keyAad(label, _masterKeys.current),
  );

  Future<Uint8List> _unwrap(SecretLabel label, SealedSecret sealed) async {
    final version = sealed.masterKeyVersion;
    final masterKey = _masterKeys[version];
    if (masterKey == null) {
      throw MissingMasterKeyException(version);
    }
    return await _decrypt(
      masterKey,
      sealed.wrappedKey,
      _keyAad(label, version),
    );
  }

  // The first field keeps the two uses apart, and names this format.
  static Uint8List _keyAad(SecretLabel label, int version) =>
      encodeCanonicalAad([
        'realm_vault/1/key',
        label.owner,
        label.provider,
        '$version',
      ]);

  static Uint8List _secretAad(SecretLabel label) =>
      encodeCanonicalAad(['realm_vault/1/secret', label.owner, label.provider]);

  static Future<Uint8List> _encrypt(
    Uint8List key,
    List<int> plaintext,
    Uint8List aad,
  ) async {
    final payload = await _cipher.encrypt(
      suite: _suite,
      keyBytes: key,
      plaintext: plaintext,
      aad: aad,
    );
    return Uint8List.fromList([
      ...payload.nonce,
      ...payload.ciphertext,
      ...payload.mac,
    ]);
  }

  static Future<Uint8List> _decrypt(
    Uint8List key,
    Uint8List sealed,
    Uint8List aad,
  ) async {
    if (sealed.length < _suite.nonceLength + _suite.macLength) {
      throw const UnreadableSecretException();
    }
    try {
      return await _cipher.decrypt(
        payload: .fromCiphertextAndMac(
          cipherSuite: _suite,
          nonce: Uint8List.sublistView(sealed, 0, _suite.nonceLength),
          combinedCiphertextAndMac: Uint8List.sublistView(
            sealed,
            _suite.nonceLength,
          ),
        ),
        keyBytes: key,
        aad: aad,
      );
    } on RealmCryptoException {
      throw const UnreadableSecretException();
    }
  }
}
