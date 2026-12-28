import 'dart:convert';
import 'dart:typed_data';

import 'package:grimoire_core/grimoire_core.dart';
import 'package:grimoire_protocol/grimoire_protocol.dart';
import 'package:realm_crypto/realm_crypto.dart';

import 'recovery_key.dart';

/// A vault that was just made, or got a new recovery key.
///
/// The recovery key cannot be shown again later.
typedef NewVaultKeys = ({VaultKeysDto keys, VaultKey key, String recoveryKey});

/// The key of an open vault. It stays on this device.
///
/// Every seal names what it is for in its associated data, so the server cannot
/// pass one note, revision, or key off as another.
final class VaultKey._(
  /// The vault that this key opens.
  final String vaultId,
  final int _keyVersion,
  final Uint8List _bytes,
) {
  bool _isDestroyed = false;

  static const _cipher = RealmAeadCipher();
  static const _derivation = RealmKeyDerivation();

  /// Every new seal uses this. Its nonces are long enough to pick at random.
  static const _suite = CipherSuite.xchacha20Poly1305;

  /// Makes the key and the ids for a new vault.
  static Future<NewVaultKeys> create(String passphrase) async {
    final key = VaultKey._(newBlobId(), 1, RealmKeyDerivation.randomBytes(32));
    final recovery = RealmKeyDerivation.randomBytes(recoveryKeyLength);
    final parameters = _PassphraseCost.today();
    return (
      keys: key._describe(
        revision: 0,
        cost: parameters,
        passphraseKey: await key._sealWithPassphrase(passphrase, parameters),
        recoveryKey: await key._sealWithRecovery(recovery),
      ),
      key: key,
      recoveryKey: formatRecoveryKey(recovery),
    );
  }

  /// Opens a vault with its [passphrase], or returns `null` if that is wrong.
  static Future<VaultKey?> openWithPassphrase(
    VaultKeysDto keys,
    String passphrase,
  ) async {
    final cost = _PassphraseCost.of(keys);
    final wrapping = await cost.derive(passphrase);
    return await _open(
      keys,
      keys.passphraseKey,
      wrapping,
      _passphraseAad(keys.vaultId, keys.keyVersion, keys.cipherSuite, cost),
    );
  }

  /// Opens a vault with the recovery key that the person typed, or returns
  /// `null` if that is wrong.
  static Future<VaultKey?> openWithRecoveryKey(
    VaultKeysDto keys,
    String input,
  ) async {
    final recovery = parseRecoveryKey(input);
    return recovery == null
        ? null
        : await _open(
            keys,
            keys.recoveryKey,
            await _recoveryWrapping(recovery),
            _recoveryAad(keys.vaultId, keys.keyVersion, keys.cipherSuite),
          );
  }

  /// The next [VaultKeysDto] after [current], for a new [passphrase].
  Future<VaultKeysDto> withPassphrase(
    VaultKeysDto current,
    String passphrase,
  ) async {
    _requireSame(current);
    final cost = _PassphraseCost.today();
    return _describe(
      revision: current.revision + 1,
      cost: cost,
      passphraseKey: await _sealWithPassphrase(passphrase, cost),
      // Sealed again too, because both seals name the same suite.
      recoveryKey: current.cipherSuite == _suite
          ? current.recoveryKey
          : throw StateError('An old suite needs a new recovery key as well.'),
    );
  }

  /// The next [VaultKeysDto] after [current], with a new recovery key. The old
  /// one stops working.
  Future<NewVaultKeys> withNewRecoveryKey(
    VaultKeysDto current,
    String passphrase,
  ) async {
    _requireSame(current);
    final cost = _PassphraseCost.today();
    final recovery = RealmKeyDerivation.randomBytes(recoveryKeyLength);
    return (
      keys: _describe(
        revision: current.revision + 1,
        cost: cost,
        passphraseKey: await _sealWithPassphrase(passphrase, cost),
        recoveryKey: await _sealWithRecovery(recovery),
      ),
      key: this,
      recoveryKey: formatRecoveryKey(recovery),
    );
  }

  /// Seals [note] as [revision] of itself.
  Future<EncryptedBlobEnvelope> sealNote(
    NoteDocument note, {
    required int revision,
  }) async {
    final key = await _noteKey(note.id);
    try {
      final payload = await _cipher.encrypt(
        suite: _realmSuite(_suite),
        keyBytes: key,
        plaintext: utf8.encode(
          jsonEncode(note.copyWith(revision: revision).toJson()),
        ),
        aad: _noteAad(note.id, revision, _suite),
      );
      return EncryptedBlobEnvelope(
        blobId: note.id,
        vaultId: vaultId,
        revision: revision,
        cipherSuite: _suite,
        keyVersion: _keyVersion,
        nonceBase64: payload.nonceBase64,
        ciphertextBase64: payload.ciphertextAndMacBase64,
        updatedAt: note.updatedAt,
      );
    } finally {
      _wipe(key);
    }
  }

  /// Opens a note, or returns `null` if it was not sealed with this key, was
  /// changed, or comes from a newer version of this app.
  Future<NoteDocument?> openNote(EncryptedBlobEnvelope blob) async {
    if (blob.vaultId != vaultId || blob.keyVersion != _keyVersion) {
      return null;
    }
    final key = await _noteKey(blob.blobId);
    try {
      final clear = await _cipher.decrypt(
        payload: _payload(
          blob.cipherSuite,
          blob.nonceBase64,
          blob.ciphertextBase64,
        ),
        keyBytes: key,
        aad: _noteAad(blob.blobId, blob.revision, blob.cipherSuite),
      );
      final json = jsonDecode(utf8.decode(clear)) as Map<String, Object?>;
      final note = NoteDocument.fromJson(json);
      return note.id == blob.blobId && note.revision == blob.revision
          ? note
          : null;
    } on RealmCryptoException {
      return null;
    } on FormatException {
      return null;
      // NoteDocument.fromJson reports a block that it does not know this way.
      // ignore: avoid_catching_errors
    } on ArgumentError {
      return null;
    } finally {
      _wipe(key);
    }
  }

  /// Seals the [text] of the setting [name], which stays on this device.
  Future<String> sealSetting(String name, String text) async {
    final key = await _settingKey(name);
    try {
      final payload = await _cipher.encrypt(
        suite: _realmSuite(_suite),
        keyBytes: key,
        plaintext: utf8.encode(text),
        aad: _settingAad(name),
      );
      return '${payload.nonceBase64}.${payload.ciphertextAndMacBase64}';
    } finally {
      _wipe(key);
    }
  }

  /// Opens what [sealSetting] made, or returns `null` if it was sealed under
  /// another [name] or with another key, or was changed.
  Future<String?> openSetting(String name, String sealed) async {
    final key = await _settingKey(name);
    try {
      final [nonce, ciphertext] = sealed.split('.');
      final clear = await _cipher.decrypt(
        payload: _payload(_suite, nonce, ciphertext),
        keyBytes: key,
        aad: _settingAad(name),
      );
      return utf8.decode(clear);
      // It may be anything: nobody but this device looks after it.
      // ignore: avoid_catches_without_on_clauses
    } catch (_) {
      return null;
    } finally {
      _wipe(key);
    }
  }

  Future<Uint8List> _settingKey(String name) =>
      _subkey('grimoire setting v1 $name');

  List<int> _settingAad(String name) => encodeCanonicalAad([
    'grimoire setting v1',
    vaultId,
    name,
    '$_keyVersion',
    _suite.name,
  ]);

  /// Whether [destroy] was called.
  bool get isDestroyed => _isDestroyed;

  /// Forgets the key. Whatever needs it afterwards throws a [StateError], also
  /// if it began before.
  void destroy() {
    _isDestroyed = true;
    _wipe(_bytes);
  }

  /// A copy for one use, because [destroy] can come while that waits. Sealing
  /// the wiped key, or with it, would lose the vault.
  Uint8List _copy() => _isDestroyed
      ? throw StateError('The key of this vault is gone.')
      : Uint8List.fromList(_bytes);

  VaultKeysDto _describe({
    required int revision,
    required _PassphraseCost cost,
    required SealedKeyDto passphraseKey,
    required SealedKeyDto recoveryKey,
  }) => VaultKeysDto(
    vaultId: vaultId,
    revision: revision,
    keyVersion: _keyVersion,
    cipherSuite: _suite,
    memoryKiB: cost.parameters.memoryKiB,
    iterations: cost.parameters.iterations,
    parallelism: cost.parameters.parallelism,
    saltBase64: base64Encode(cost.salt),
    passphraseKey: passphraseKey,
    recoveryKey: recoveryKey,
  );

  void _requireSame(VaultKeysDto keys) {
    if (keys.vaultId != vaultId || keys.keyVersion != _keyVersion) {
      throw ArgumentError.value(keys.vaultId, 'keys', 'Another vault.');
    }
  }

  Future<SealedKeyDto> _sealWithPassphrase(
    String passphrase,
    _PassphraseCost cost,
  ) async => await _seal(
    await cost.derive(passphrase),
    _passphraseAad(vaultId, _keyVersion, _suite, cost),
  );

  Future<SealedKeyDto> _sealWithRecovery(Uint8List recovery) async =>
      await _seal(
        await _recoveryWrapping(recovery),
        _recoveryAad(vaultId, _keyVersion, _suite),
      );

  Future<SealedKeyDto> _seal(Uint8List wrapping, List<int> aad) async {
    final bytes = _copy();
    try {
      final payload = await _cipher.encrypt(
        suite: _realmSuite(_suite),
        keyBytes: wrapping,
        plaintext: bytes,
        aad: aad,
      );
      return SealedKeyDto(
        nonceBase64: payload.nonceBase64,
        ciphertextBase64: payload.ciphertextAndMacBase64,
      );
    } finally {
      _wipe(bytes);
      _wipe(wrapping);
    }
  }

  static Future<VaultKey?> _open(
    VaultKeysDto keys,
    SealedKeyDto sealed,
    Uint8List wrapping,
    List<int> aad,
  ) async {
    try {
      final bytes = await _cipher.decrypt(
        payload: _payload(
          keys.cipherSuite,
          sealed.nonceBase64,
          sealed.ciphertextBase64,
        ),
        keyBytes: wrapping,
        aad: aad,
      );
      return VaultKey._(keys.vaultId, keys.keyVersion, bytes);
    } on RealmCryptoException {
      return null;
    } finally {
      _wipe(wrapping);
    }
  }

  Future<Uint8List> _noteKey(String noteId) =>
      _subkey('grimoire note v1 $noteId');

  Future<Uint8List> _subkey(String info) async {
    final bytes = _copy();
    try {
      return await _derivation.deriveSubkeyHkdfSha256(
        inputKeyBytes: bytes,
        info: info,
      );
    } finally {
      _wipe(bytes);
    }
  }

  static Future<Uint8List> _recoveryWrapping(Uint8List recovery) =>
      _derivation.deriveSubkeyHkdfSha256(
        inputKeyBytes: recovery,
        info: 'grimoire recovery key v1',
      );

  List<int> _noteAad(String noteId, int revision, CipherSuite suite) =>
      encodeCanonicalAad([
        'grimoire note v1',
        vaultId,
        noteId,
        '$revision',
        '$_keyVersion',
        suite.name,
      ]);

  static List<int> _passphraseAad(
    String vaultId,
    int keyVersion,
    CipherSuite suite,
    _PassphraseCost cost,
  ) => encodeCanonicalAad([
    'grimoire passphrase v1',
    vaultId,
    '$keyVersion',
    suite.name,
    '${cost.parameters.memoryKiB}',
    '${cost.parameters.iterations}',
    '${cost.parameters.parallelism}',
    base64Encode(cost.salt),
  ]);

  static List<int> _recoveryAad(
    String vaultId,
    int keyVersion,
    CipherSuite suite,
  ) => encodeCanonicalAad([
    'grimoire recovery v1',
    vaultId,
    '$keyVersion',
    suite.name,
  ]);
}

/// How much work Argon2id makes of a passphrase, and its salt.
class const _PassphraseCost(
  final Argon2idParameters parameters,
  final Uint8List salt,
) {
  factory _PassphraseCost.today() => _PassphraseCost(
    Argon2idParameters.owaspBaseline,
    RealmKeyDerivation.randomBytes(),
  );

  factory _PassphraseCost.of(VaultKeysDto keys) => _PassphraseCost(
    Argon2idParameters(
      memoryKiB: keys.memoryKiB,
      iterations: keys.iterations,
      parallelism: keys.parallelism,
    ),
    base64Decode(keys.saltBase64),
  );

  Future<Uint8List> derive(String passphrase) =>
      const RealmKeyDerivation().deriveMasterKeyArgon2id(
        passphrase: passphrase,
        salt: salt,
        parameters: parameters,
      );
}

RealmCipherSuite _realmSuite(CipherSuite suite) => switch (suite) {
  .xchacha20Poly1305 => .xchacha20Poly1305,
  .aes256Gcm => .aes256Gcm,
};

SealedPayload _payload(CipherSuite suite, String nonce, String ciphertext) =>
    SealedPayload.fromCiphertextAndMac(
      cipherSuite: _realmSuite(suite),
      nonce: base64Decode(nonce),
      combinedCiphertextAndMac: base64Decode(ciphertext),
    );

void _wipe(Uint8List bytes) => bytes.fillRange(0, bytes.length, 0);
