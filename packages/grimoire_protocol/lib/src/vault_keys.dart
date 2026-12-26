import 'package:grimoire_core/grimoire_core.dart';
import 'package:meta/meta.dart';
import 'package:realm_protocol/realm_protocol.dart';

import 'json_fields.dart';

/// The key of a vault, sealed so that only one secret opens it.
@immutable
class SealedKeyDto({
  required final String nonceBase64,
  required final String ciphertextBase64,
}) {
  /// Decodes a [SealedKeyDto] from JSON.
  factory SealedKeyDto.fromJson(Map<String, Object?> json) => SealedKeyDto(
    nonceBase64: readField(json, 'nonceBase64'),
    ciphertextBase64: readField(json, 'ciphertextBase64'),
  );

  /// Serializes this key to JSON.
  Map<String, Object?> toJson() => {
    'nonceBase64': nonceBase64,
    'ciphertextBase64': ciphertextBase64,
  };

  @override
  bool operator ==(Object other) =>
      other is SealedKeyDto &&
      other.nonceBase64 == nonceBase64 &&
      other.ciphertextBase64 == ciphertextBase64;

  @override
  int get hashCode => Object.hash(nonceBase64, ciphertextBase64);
}

/// What a device needs, together with the passphrase or the recovery key, to
/// open a vault. It opens nothing alone, so the server may keep it.
@immutable
class VaultKeysDto._({
  required final String vaultId,

  /// Counts the changes, from 0. A save has to be one more than what is stored.
  required final int revision,
  required final int keyVersion,
  required final CipherSuite cipherSuite,

  /// The cost and the salt of Argon2id for the passphrase.
  required final int memoryKiB,
  required final int iterations,
  required final int parallelism,
  required final String saltBase64,

  /// The vault's key, sealed with the passphrase.
  required final SealedKeyDto passphraseKey,

  /// The same key, sealed with the recovery key.
  required final SealedKeyDto recoveryKey,
}) {
  /// Creates [VaultKeysDto], and throws an [ArgumentError] for a value that no
  /// device would send.
  factory VaultKeysDto({
    required String vaultId,
    required int revision,
    required CipherSuite cipherSuite,
    required int memoryKiB,
    required int iterations,
    required int parallelism,
    required String saltBase64,
    required SealedKeyDto passphraseKey,
    required SealedKeyDto recoveryKey,
    int keyVersion = 1,
  }) {
    checkId(vaultId, 'vaultId');
    checkRange(revision, 0, _maxCount, 'revision');
    checkRange(keyVersion, 1, _maxCount, 'keyVersion');
    checkRange(memoryKiB, 8 * 1024, 256 * 1024, 'memoryKiB');
    checkRange(iterations, 1, 16, 'iterations');
    checkRange(parallelism, 1, 4, 'parallelism');
    // Both together decide how long opening takes. More would freeze the device.
    checkRange(memoryKiB * iterations, 0, _maxWork, 'memoryKiB * iterations');
    if (memoryKiB % (4 * parallelism) != 0) {
      throw ArgumentError.value(memoryKiB, 'memoryKiB', 'Not for Argon2id.');
    }
    decodeBytes(saltBase64, 'saltBase64', min: 16, max: 64);
    for (final key in [passphraseKey, recoveryKey]) {
      decodeBytes(key.nonceBase64, 'nonceBase64', min: cipherSuite.nonceLength);
      // 32 bytes of key, and the tag that shows that nobody changed them.
      decodeBytes(key.ciphertextBase64, 'ciphertextBase64', min: 48);
    }
    return VaultKeysDto._(
      vaultId: vaultId,
      revision: revision,
      keyVersion: keyVersion,
      cipherSuite: cipherSuite,
      memoryKiB: memoryKiB,
      iterations: iterations,
      parallelism: parallelism,
      saltBase64: saltBase64,
      passphraseKey: passphraseKey,
      recoveryKey: recoveryKey,
    );
  }

  /// Decodes and checks [VaultKeysDto] from JSON.
  factory VaultKeysDto.fromJson(Map<String, Object?> json) => VaultKeysDto(
    vaultId: readId(json, 'vaultId'),
    revision: readField(json, 'revision'),
    keyVersion: readField(json, 'keyVersion'),
    cipherSuite: CipherSuite.fromName(readField(json, 'cipherSuite')),
    memoryKiB: readField(json, 'memoryKiB'),
    iterations: readField(json, 'iterations'),
    parallelism: readField(json, 'parallelism'),
    saltBase64: readField(json, 'saltBase64'),
    passphraseKey: SealedKeyDto.fromJson(readField(json, 'passphraseKey')),
    recoveryKey: SealedKeyDto.fromJson(readField(json, 'recoveryKey')),
  );

  /// Serializes these keys to JSON.
  Map<String, Object?> toJson() => {
    'vaultId': vaultId,
    'revision': revision,
    'keyVersion': keyVersion,
    'cipherSuite': cipherSuite.name,
    'memoryKiB': memoryKiB,
    'iterations': iterations,
    'parallelism': parallelism,
    'saltBase64': saltBase64,
    'passphraseKey': passphraseKey.toJson(),
    'recoveryKey': recoveryKey.toJson(),
  };

  @override
  bool operator ==(Object other) =>
      other is VaultKeysDto &&
      other.vaultId == vaultId &&
      other.revision == revision &&
      other.keyVersion == keyVersion &&
      other.cipherSuite == cipherSuite &&
      other.memoryKiB == memoryKiB &&
      other.iterations == iterations &&
      other.parallelism == parallelism &&
      other.saltBase64 == saltBase64 &&
      other.passphraseKey == passphraseKey &&
      other.recoveryKey == recoveryKey;

  @override
  int get hashCode => Object.hash(
    vaultId,
    revision,
    keyVersion,
    cipherSuite,
    memoryKiB,
    iterations,
    parallelism,
    saltBase64,
    passphraseKey,
    recoveryKey,
  );
}

/// The most KiB that Argon2id may go over: about seven times what OWASP asks for
/// at least (19 MiB, twice).
const _maxWork = 256 * 1024;

/// Postgres keeps these counts in 32 bits.
const _maxCount = 0x7fffffff;

/// The keys of the vault of whoever is signed in, or none if they have not set
/// one up yet.
@immutable
class const VaultStatusDto(final VaultKeysDto? keys) {
  /// Decodes a [VaultStatusDto] from JSON.
  ///
  /// An answer without `keys` is refused: read as "no vault yet", it would lead
  /// someone with a vault to set up another.
  factory VaultStatusDto.fromJson(Map<String, Object?> json) =>
      VaultStatusDto(switch (readField<Map<String, Object?>?>(json, 'keys')) {
        null when !json.containsKey('keys') => throw ArgumentError.value(
          '(missing)',
          'keys',
        ),
        null => null,
        final keys => VaultKeysDto.fromJson(keys),
      });

  /// Serializes this answer to JSON.
  Map<String, Object?> toJson() => {'keys': keys?.toJson()};

  @override
  bool operator ==(Object other) =>
      other is VaultStatusDto && other.keys == keys;

  @override
  int get hashCode => keys.hashCode;
}

/// `GET /api/v1/grimoire/vault`: the wrapped keys of one's own vault.
const getVault = Endpoint<EmptyPayload, VaultStatusDto>.get(
  '/api/v1/grimoire/vault',
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _encodeEmpty,
  decodeResponse: VaultStatusDto.fromJson,
  encodeResponse: _encodeStatus,
);

/// `POST /api/v1/grimoire/vault`: sets the vault up with revision 0, or
/// replaces its keys with the next revision, for a new passphrase.
///
/// Sending the same keys again is fine. Anything else that does not follow the
/// stored revision is a conflict.
const saveVaultKeys = Endpoint<VaultKeysDto, VaultKeysDto>.post(
  '/api/v1/grimoire/vault',
  decodeRequest: VaultKeysDto.fromJson,
  encodeRequest: _encodeKeys,
  decodeResponse: VaultKeysDto.fromJson,
  encodeResponse: _encodeKeys,
);

Map<String, Object?> _encodeEmpty(EmptyPayload value) => value.toJson();

Map<String, Object?> _encodeStatus(VaultStatusDto value) => value.toJson();

Map<String, Object?> _encodeKeys(VaultKeysDto value) => value.toJson();
