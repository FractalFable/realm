import 'dart:convert';
import 'dart:typed_data';

import 'package:grimoire_core/grimoire_core.dart';
import 'package:grimoire_protocol/grimoire_protocol.dart';
import 'package:postgres/postgres.dart';
import 'package:realm_protocol/realm_protocol.dart';

/// Keeps vaults and their encrypted notes in Postgres.
///
/// Every query names the account that asks, so nobody reaches another person's
/// vault, whatever ids they send. The server cannot open anything in here.
class VaultRepository(
  final Pool<void> _database, {
  final DateTime Function() _clock = DateTime.now,
}) {
  /// A page ends after this many bytes, but always has at least one note.
  static const pageBytes = maxBlobBytes;

  /// The keys of the vault of [accountId], or `null` if there is none yet.
  Future<VaultKeysDto?> findKeys(String accountId) async {
    final rows = await _database.execute(
      Sql.named('''
SELECT vault_id::text, revision, key_version, cipher_suite, memory_kib,
  iterations, parallelism, salt, passphrase_nonce, passphrase_box,
  recovery_nonce, recovery_box
FROM vaults WHERE account_id = @account:uuid'''),
      parameters: {'account': accountId},
    );
    return switch (rows.firstOrNull) {
      null => null,
      final row => VaultKeysDto(
        vaultId: row[0]! as String,
        revision: row[1]! as int,
        keyVersion: row[2]! as int,
        cipherSuite: CipherSuite.fromName(row[3]! as String),
        memoryKiB: row[4]! as int,
        iterations: row[5]! as int,
        parallelism: row[6]! as int,
        saltBase64: _encode(row[7]),
        passphraseKey: SealedKeyDto(
          nonceBase64: _encode(row[8]),
          ciphertextBase64: _encode(row[9]),
        ),
        recoveryKey: SealedKeyDto(
          nonceBase64: _encode(row[10]),
          ciphertextBase64: _encode(row[11]),
        ),
      ),
    };
  }

  /// Sets up the vault of [accountId], or replaces its keys, as
  /// [saveVaultKeys] says.
  Future<ApiResult<VaultKeysDto>> saveKeys(
    String accountId,
    VaultKeysDto keys,
  ) async {
    final parameters = {
      'account': accountId,
      'vault': keys.vaultId,
      'revision': keys.revision,
      'keyVersion': keys.keyVersion,
      'suite': keys.cipherSuite.name,
      'memory': keys.memoryKiB,
      'iterations': keys.iterations,
      'parallelism': keys.parallelism,
      'salt': base64Decode(keys.saltBase64),
      'passNonce': base64Decode(keys.passphraseKey.nonceBase64),
      'passBox': base64Decode(keys.passphraseKey.ciphertextBase64),
      'recoveryNonce': base64Decode(keys.recoveryKey.nonceBase64),
      'recoveryBox': base64Decode(keys.recoveryKey.ciphertextBase64),
      'now': _clock(),
    };
    final saved = await _database.execute(
      Sql.named(
        keys.revision == 0
            ? '''
INSERT INTO vaults (account_id, vault_id, revision, key_version, cipher_suite,
  memory_kib, iterations, parallelism, salt, passphrase_nonce, passphrase_box,
  recovery_nonce, recovery_box, updated_at)
VALUES (@account:uuid, @vault:uuid, @revision:int4, @keyVersion:int4, @suite,
  @memory:int4, @iterations:int4, @parallelism:int4, @salt:bytea,
  @passNonce:bytea, @passBox:bytea, @recoveryNonce:bytea, @recoveryBox:bytea,
  @now:timestamptz)
ON CONFLICT DO NOTHING'''
            // A new key would leave every note sealed with the old one behind.
            : '''
UPDATE vaults SET revision = @revision:int4, cipher_suite = @suite,
  memory_kib = @memory:int4, iterations = @iterations:int4,
  parallelism = @parallelism:int4, salt = @salt:bytea,
  passphrase_nonce = @passNonce:bytea, passphrase_box = @passBox:bytea,
  recovery_nonce = @recoveryNonce:bytea, recovery_box = @recoveryBox:bytea,
  updated_at = @now:timestamptz
WHERE account_id = @account:uuid AND vault_id = @vault:uuid
  AND key_version = @keyVersion:int4 AND revision = @revision:int4 - 1''',
      ),
      parameters: parameters,
    );
    // The answer to an earlier try may have got lost.
    return saved.affectedRows > 0 || await findKeys(accountId) == keys
        ? Ok(keys)
        : Err(_keysChanged);
  }

  /// The notes of [accountId] after the id [after], up to [pageBytes].
  Future<BlobPageDto> listBlobs(String accountId, {String? after}) async {
    final rows = await _database.execute(
      Sql.named('''
SELECT vault_id::text, blob_id::text, revision, key_version, cipher_suite,
  nonce, ciphertext, updated_at
FROM (
  SELECT b.*,
    row_number() OVER (ORDER BY b.blob_id) AS place,
    sum(octet_length(b.ciphertext)) OVER (ORDER BY b.blob_id) AS bytes
  FROM vault_blobs b JOIN vaults v USING (vault_id)
  WHERE v.account_id = @account:uuid
    AND b.ciphertext IS NOT NULL
    AND (@after:uuid IS NULL OR b.blob_id > @after:uuid)
) page
WHERE place = 1 OR (place <= 1000 AND bytes <= @limit:int8)
ORDER BY blob_id'''),
      parameters: {'account': accountId, 'after': after, 'limit': pageBytes},
    );
    return BlobPageDto([for (final row in rows) _blob(row)]);
  }

  /// Stores [blob] in the vault of [accountId], as [saveBlob] says.
  Future<ApiResult<EncryptedBlobEnvelope>> save(
    String accountId,
    EncryptedBlobEnvelope blob,
  ) async {
    final parameters = {
      'account': accountId,
      'vault': blob.vaultId,
      'blob': blob.blobId,
      'revision': blob.revision,
      'keyVersion': blob.keyVersion,
      'suite': blob.cipherSuite.name,
      'nonce': base64Decode(blob.nonceBase64),
      'ciphertext': base64Decode(blob.ciphertextBase64),
      'now': _clock(),
      if (blob.revision == 0) 'most': maxBlobsPerVault,
    };
    final saved = await _database.execute(
      Sql.named(
        blob.revision == 0
            ? '''
INSERT INTO vault_blobs AS b (vault_id, blob_id, revision, key_version,
  cipher_suite, nonce, ciphertext, updated_at)
SELECT v.vault_id, @blob:uuid, @revision:int4, @keyVersion:int4, @suite,
  @nonce:bytea, @ciphertext:bytea, @now:timestamptz
FROM vaults v
WHERE v.account_id = @account:uuid AND v.vault_id = @vault:uuid
  AND v.key_version = @keyVersion:int4
  AND (SELECT count(*) FROM vault_blobs n
    WHERE n.vault_id = v.vault_id AND n.ciphertext IS NOT NULL) < @most:int4
ON CONFLICT DO NOTHING
RETURNING $_columns'''
            : '''
UPDATE vault_blobs b SET revision = @revision:int4, cipher_suite = @suite,
  nonce = @nonce:bytea, ciphertext = @ciphertext:bytea,
  updated_at = @now:timestamptz
FROM vaults v
WHERE v.account_id = @account:uuid AND v.vault_id = @vault:uuid
  AND v.key_version = @keyVersion:int4 AND b.vault_id = v.vault_id
  AND b.blob_id = @blob:uuid AND b.revision = @revision:int4 - 1
  AND b.ciphertext IS NOT NULL
RETURNING $_columns''',
      ),
      parameters: parameters,
    );
    return switch (saved.firstOrNull) {
      final row? => Ok(_blob(row)),
      null => await _explain(accountId, blob),
    };
  }

  /// Why [blob] was not stored, or the stored one if it is the same: then only
  /// the answer to an earlier try got lost.
  Future<ApiResult<EncryptedBlobEnvelope>> _explain(
    String accountId,
    EncryptedBlobEnvelope blob,
  ) async {
    final keys = await findKeys(accountId);
    if (keys == null ||
        keys.vaultId != blob.vaultId ||
        keys.keyVersion != blob.keyVersion) {
      return Err(_otherVault);
    }
    return switch (await _find(accountId, blob.blobId)) {
      null => Err(blob.revision == 0 ? _full : _deleted),
      _Deleted() => Err(_deleted),
      _Kept(blob: final stored)
          when stored.revision == blob.revision &&
              stored.nonceBase64 == blob.nonceBase64 &&
              stored.ciphertextBase64 == blob.ciphertextBase64 =>
        Ok(stored),
      _Kept() => Err(_blobChanged),
    };
  }

  /// What is stored of a note, or `null` if [accountId] never had it.
  Future<_Stored?> _find(String accountId, String blobId) async {
    final rows = await _database.execute(
      Sql.named('''
SELECT $_columns FROM vault_blobs b JOIN vaults v USING (vault_id)
WHERE v.account_id = @account:uuid AND b.blob_id = @blob:uuid'''),
      parameters: {'account': accountId, 'blob': blobId},
    );
    return switch (rows.firstOrNull) {
      null => null,
      final row when row[6] == null => const _Deleted(),
      final row => _Kept(_blob(row)),
    };
  }

  /// Deletes a note of [accountId], as [deleteBlob] says. The id stays behind,
  /// see `0001_vaults.sql`.
  Future<ApiResult<EmptyPayload>> delete(
    String accountId,
    DeleteBlobRequest request,
  ) async {
    final deleted = await _database.execute(
      Sql.named('''
UPDATE vault_blobs b SET nonce = NULL, ciphertext = NULL,
  updated_at = @now:timestamptz
FROM vaults v
WHERE v.account_id = @account:uuid AND b.vault_id = v.vault_id
  AND b.blob_id = @blob:uuid AND b.revision = @revision:int4'''),
      parameters: {
        'account': accountId,
        'blob': request.blobId,
        'revision': request.revision,
        'now': _clock(),
      },
    );
    return deleted.affectedRows == 0 &&
            await _find(accountId, request.blobId) is _Kept
        ? Err(_blobChanged)
        : const Ok(EmptyPayload());
  }

  /// Deletes the vault of [email] with everything in it, so that they can start
  /// again. Returns how many notes that were, or `null` if there is no vault.
  ///
  /// For somebody who lost both the passphrase and the recovery key. Only for
  /// someone with access to the server itself.
  Future<int?> deleteVault(String email) => _database.runTx((tx) async {
    final vaults = await tx.execute(
      Sql.named('''
SELECT v.vault_id::text FROM vaults v JOIN accounts a ON a.id = v.account_id
WHERE a.email = @email FOR UPDATE OF v'''),
      parameters: {'email': email},
    );
    if (vaults.isEmpty) {
      return null;
    }
    final vault = {'vault': vaults.single[0]};
    final notes = await tx.execute(
      Sql.named('''
DELETE FROM vault_blobs WHERE vault_id = @vault:uuid
RETURNING ciphertext IS NOT NULL'''),
      parameters: vault,
    );
    await tx.execute(
      Sql.named('DELETE FROM vaults WHERE vault_id = @vault:uuid'),
      parameters: vault,
    );
    return notes.where((row) => row[0]! as bool).length;
  });
}

sealed class const _Stored();

final class const _Kept(final EncryptedBlobEnvelope blob) extends _Stored;

final class const _Deleted() extends _Stored;

const _columns =
    'b.vault_id::text, b.blob_id::text, b.revision, b.key_version, '
    'b.cipher_suite, b.nonce, b.ciphertext, b.updated_at';

EncryptedBlobEnvelope _blob(ResultRow row) => EncryptedBlobEnvelope(
  vaultId: row[0]! as String,
  blobId: row[1]! as String,
  revision: row[2]! as int,
  keyVersion: row[3]! as int,
  cipherSuite: CipherSuite.fromName(row[4]! as String),
  nonceBase64: _encode(row[5]),
  ciphertextBase64: _encode(row[6]),
  updatedAt: row[7]! as DateTime,
);

String _encode(Object? bytes) => base64Encode(bytes! as Uint8List);

final _keysChanged = ApiError(
  code: .conflict,
  message: 'The keys of this vault have changed on another device.',
);
final _blobChanged = ApiError(
  code: .conflict,
  message: 'This note has changed on another device.',
);
final _deleted = ApiError(
  code: .notFound,
  message: 'This note was deleted on another device.',
);
final _otherVault = ApiError(
  code: .forbidden,
  message: 'This is not the vault of whoever is signed in.',
);
final _full = ApiError(
  code: .validationFailed,
  message: 'A vault can have at most $maxBlobsPerVault notes.',
  fieldErrors: const {'blobId': 'tooMany'},
);
