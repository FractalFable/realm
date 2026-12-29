import 'dart:convert';
import 'dart:typed_data';

import 'package:grimoire_core/grimoire_core.dart';
import 'package:grimoire_protocol/grimoire_protocol.dart';
import 'package:test/test.dart';

String _bytes(int length) => base64Encode(Uint8List(length));

final _key = SealedKeyDto(
  nonceBase64: _bytes(24),
  ciphertextBase64: _bytes(48),
);

final _keys = VaultKeysDto(
  vaultId: newBlobId(),
  revision: 3,
  cipherSuite: .xchacha20Poly1305,
  memoryKiB: 19456,
  iterations: 2,
  parallelism: 1,
  saltBase64: _bytes(16),
  passphraseKey: _key,
  recoveryKey: _key,
);

void main() {
  test('keys survive JSON', () {
    final json = jsonDecode(jsonEncode(VaultStatusDto(_keys).toJson()));
    expect(
      VaultStatusDto.fromJson(json as Map<String, Object?>),
      VaultStatusDto(_keys),
    );
    expect(
      VaultStatusDto.fromJson(const {'keys': null}),
      const VaultStatusDto(null),
    );
    expect(() => VaultStatusDto.fromJson(const {}), throwsArgumentError);
  });

  test('refuses costs that are only too much together, or that Argon2id does '
      'not take', () {
    VaultKeysDto cost(int memoryKiB, int iterations, int parallelism) =>
        VaultKeysDto.fromJson({
          ..._keys.toJson(),
          'memoryKiB': memoryKiB,
          'iterations': iterations,
          'parallelism': parallelism,
        });
    expect(cost(256 * 1024, 1, 4).memoryKiB, 256 * 1024);
    expect(cost(16 * 1024, 16, 1).iterations, 16);
    expect(() => cost(256 * 1024, 16, 1), throwsArgumentError);
    expect(() => cost(256 * 1024, 2, 1), throwsArgumentError);
    expect(() => cost(8193, 1, 1), throwsArgumentError);
    expect(() => cost(8196, 1, 4), throwsArgumentError);
  });

  test('refuses keys that would freeze a device or cannot be opened', () {
    for (final bad in <String, Object?>{
      'vaultId': 'notes-of-ana',
      'revision': -1,
      'keyVersion': 0,
      'cipherSuite': 'none',
      'memoryKiB': 4 * 1024 * 1024,
      'iterations': 1000,
      'parallelism': 0,
      'saltBase64': _bytes(15),
      'passphraseKey': {
        'nonceBase64': _bytes(12),
        'ciphertextBase64': _bytes(48),
      },
      'recoveryKey': {
        'nonceBase64': _bytes(24),
        'ciphertextBase64': _bytes(47),
      },
    }.entries) {
      expect(
        () => VaultKeysDto.fromJson({..._keys.toJson(), bad.key: bad.value}),
        throwsArgumentError,
        reason: bad.key,
      );
      expect(
        () => VaultKeysDto.fromJson({..._keys.toJson()}..remove(bad.key)),
        throwsArgumentError,
        reason: 'without ${bad.key}',
      );
    }
  });

  test('pages and deletions survive JSON, and need real ids', () {
    final blob = EncryptedBlobEnvelope(
      blobId: newBlobId(),
      vaultId: _keys.vaultId,
      revision: 2,
      cipherSuite: .aes256Gcm,
      keyVersion: 1,
      nonceBase64: _bytes(12),
      ciphertextBase64: _bytes(16),
      updatedAt: DateTime.utc(2026),
    );
    final page = BlobPageDto.fromJson(BlobPageDto([blob]).toJson());
    expect(page.blobs, [blob]);
    expect(
      () => BlobPageDto.fromJson(const {
        'blobs': ['text'],
      }),
      throwsArgumentError,
    );
    for (final bad in <String, Object?>{
      'blobId': 'my-secret-title',
      'vaultId': 'ana',
      'revision': -1,
      'keyVersion': 0,
      'cipherSuite': 'none',
      'nonceBase64': _bytes(24),
      'ciphertextBase64': _bytes(15),
    }.entries) {
      expect(
        () => decodeBlob({...blob.toJson(), bad.key: bad.value}),
        throwsArgumentError,
        reason: bad.key,
      );
      expect(
        () => decodeBlob({...blob.toJson()}..remove(bad.key)),
        throwsArgumentError,
        reason: 'without ${bad.key}',
      );
    }
    Map<String, Object?> withText(String text) => {
      ...blob.toJson(),
      'ciphertextBase64': text,
    };
    expect(decodeBlob(withText(_bytes(maxBlobBytes))).revision, 2);
    // An import leaves room for the seal, and for what later saves add.
    expect(maxNoteBytes, lessThan(maxBlobBytes - 500));
    expect(maxNotes, maxBlobsPerVault);
    expect(
      () => decodeBlob(withText(_bytes(maxBlobBytes + 1))),
      throwsArgumentError,
    );
    // The same bytes in the alphabet for addresses would look like another text.
    final other = base64UrlEncode(List.filled(18, 0xff));
    expect(() => decodeBlob(withText(other)), throwsArgumentError);
    final deletion = DeleteBlobRequest.fromJson(
      DeleteBlobRequest(blobId: blob.blobId, revision: 2).toJson(),
    );
    expect((deletion.blobId, deletion.revision), (blob.blobId, 2));
    for (final bad in <String, Object?>{
      'blobId': 'title',
      'revision': -1,
    }.entries) {
      expect(
        () => DeleteBlobRequest.fromJson({
          ...deletion.toJson(),
          bad.key: bad.value,
        }),
        throwsArgumentError,
        reason: bad.key,
      );
    }
    expect(
      ListBlobsRequest.fromJson(ListBlobsRequest(after: blob.blobId).toJson())
          .after,
      blob.blobId,
    );
    expect(ListBlobsRequest.fromJson(const {}).after, isNull);
    expect(
      () => ListBlobsRequest.fromJson(const {'after': 'title'}),
      throwsArgumentError,
    );
  });
}
