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
    final saved = blob.revision == 0
        ? await _database.execute(
            Sql.named('''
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
RETURNING $_columns'''),
            parameters: parameters,
          )
        : await _database.runTx((tx) async {
            final before = await _lock(
              tx,
              accountId,
              blob.blobId,
              blob.revision - 1,
            );
            if (before != blob.vaultId) {
              return null;
            }
            await _archive(
              tx,
              blob.vaultId,
              blob.blobId,
              nextBytes: base64Decode(blob.ciphertextBase64).length,
            );
            return await tx.execute(
              Sql.named('''
UPDATE vault_blobs b SET revision = @revision:int4, cipher_suite = @suite,
  nonce = @nonce:bytea, ciphertext = @ciphertext:bytea,
  updated_at = @now:timestamptz
FROM vaults v
WHERE v.account_id = @account:uuid AND v.vault_id = @vault:uuid
  AND v.key_version = @keyVersion:int4 AND b.vault_id = v.vault_id
  AND b.blob_id = @blob:uuid AND b.revision = @revision:int4 - 1
  AND b.ciphertext IS NOT NULL
RETURNING $_columns'''),
              parameters: parameters,
            );
          });
    return switch (saved?.firstOrNull) {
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
    final deleted = await _database.runTx((tx) async {
      final deleted = await tx.execute(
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
      // Also if it was gone already: an older server left these behind.
      await tx.execute(
        Sql.named('''
DELETE FROM vault_blob_versions n USING vault_blobs b, vaults v
WHERE v.account_id = @account:uuid AND b.vault_id = v.vault_id
  AND b.blob_id = @blob:uuid AND b.ciphertext IS NULL
  AND n.vault_id = b.vault_id AND n.blob_id = b.blob_id'''),
        parameters: {'account': accountId, 'blob': request.blobId},
      );
      return deleted;
    });
    return deleted.affectedRows == 0 &&
            await _find(accountId, request.blobId) is _Kept
        ? Err(_blobChanged)
        : const Ok(EmptyPayload());
  }

  /// Locks a note of [accountId] that still has [revision], and returns the id
  /// of its vault, or `null` if there is no such note.
  ///
  /// Until the end of [tx] nobody can change or delete it. Without that, a
  /// version could be stored right after a delete, and stay for ever.
  Future<String?> _lock(
    Session tx,
    String accountId,
    String blobId,
    int revision,
  ) async {
    final rows = await tx.execute(
      Sql.named('''
SELECT b.vault_id::text FROM vault_blobs b JOIN vaults v USING (vault_id)
WHERE v.account_id = @account:uuid AND b.blob_id = @blob:uuid
  AND b.revision = @revision:int4 AND b.ciphertext IS NOT NULL
FOR UPDATE OF b'''),
      parameters: {'account': accountId, 'blob': blobId, 'revision': revision},
    );
    return rows.firstOrNull?[0] as String?;
  }

  /// Keeps what a locked note has now as an earlier version, and forgets those
  /// that are too many.
  ///
  /// People save every few seconds. So with [nextBytes], the length of what
  /// comes next, this skips a version that is less than [versionGap] newer than
  /// the last one kept. It does not if a good part of the text would be gone,
  /// or if this is what the note was before a break.
  Future<void> _archive(
    Session tx,
    String vaultId,
    String blobId, {
    int? nextBytes,
  }) async {
    final note = {'vault': vaultId, 'blob': blobId};
    final kept = await tx.execute(
      Sql.named('''
INSERT INTO vault_blob_versions (vault_id, blob_id, revision, key_version,
  cipher_suite, nonce, ciphertext, updated_at)
SELECT b.vault_id, b.blob_id, b.revision, b.key_version, b.cipher_suite,
  b.nonce, b.ciphertext, b.updated_at
FROM vault_blobs b
WHERE b.vault_id = @vault:uuid AND b.blob_id = @blob:uuid
  AND (@next:int4 IS NULL
    OR octet_length(b.ciphertext) - @next:int4 >= @loss:int4
    OR b.updated_at <= @now:timestamptz - @gap:int4 * interval '1 second'
    OR NOT EXISTS (SELECT 1 FROM vault_blob_versions n
      WHERE n.vault_id = b.vault_id AND n.blob_id = b.blob_id
        AND n.updated_at > b.updated_at - @gap:int4 * interval '1 second'))
ON CONFLICT DO NOTHING'''),
      parameters: {
        ...note,
        'next': nextBytes,
        'loss': lostBytes,
        'gap': versionGap.inSeconds,
        'now': _clock(),
      },
    );
    if (kept.affectedRows == 0) {
      return;
    }
    await tx.execute(
      Sql.named('''
DELETE FROM vault_blob_versions n USING (
  SELECT revision, updated_at,
    row_number() OVER (ORDER BY revision DESC) AS place,
    sum(octet_length(ciphertext)) OVER (ORDER BY revision DESC) AS bytes,
    row_number() OVER (PARTITION BY (updated_at AT TIME ZONE 'UTC')::date
      ORDER BY revision DESC) AS place_in_day
  FROM vault_blob_versions
  WHERE vault_id = @vault:uuid AND blob_id = @blob:uuid
) all_versions
WHERE n.vault_id = @vault:uuid AND n.blob_id = @blob:uuid
  AND n.revision = all_versions.revision
  AND (place > @most:int4 OR bytes > @mostBytes:int8
    OR (place_in_day > 1
      AND all_versions.updated_at < @now:timestamptz - interval '1 day'))'''),
      parameters: {
        ...note,
        'most': maxVersionsPerBlob,
        'mostBytes': maxVersionBytesPerBlob,
        'now': _clock(),
      },
    );
  }

  /// How long people can write before the next version is kept.
  static const versionGap = Duration(minutes: 10);

  /// A save that makes a note shorter by this much keeps the version before it.
  static const lostBytes = 200;

  /// The earlier versions of a note of [accountId], the newest first.
  Future<BlobVersionsDto> listVersions(String accountId, String blobId) async {
    final rows = await _database.execute(
      Sql.named('''
SELECT n.revision, n.updated_at
FROM vault_blob_versions n
  JOIN vault_blobs b USING (vault_id, blob_id) JOIN vaults v USING (vault_id)
WHERE v.account_id = @account:uuid AND n.blob_id = @blob:uuid
  AND n.revision < b.revision AND b.ciphertext IS NOT NULL
ORDER BY n.revision DESC'''),
      parameters: {'account': accountId, 'blob': blobId},
    );
    return BlobVersionsDto([
      for (final row in rows)
        BlobVersionDto(
          revision: row[0]! as int,
          updatedAt: (row[1]! as DateTime).toUtc(),
        ),
    ]);
  }

  /// One of [listVersions], as [getVersion] says.
  Future<ApiResult<EncryptedBlobEnvelope>> findVersion(
    String accountId,
    VersionRequest request,
  ) async {
    final rows = await _database.execute(
      Sql.named('''
SELECT ${_columns.replaceAll('b.', 'n.')}
FROM vault_blob_versions n
  JOIN vault_blobs b USING (vault_id, blob_id) JOIN vaults v USING (vault_id)
WHERE v.account_id = @account:uuid AND n.blob_id = @blob:uuid
  AND n.revision = @revision:int4 AND b.ciphertext IS NOT NULL'''),
      parameters: {
        'account': accountId,
        'blob': request.blobId,
        'revision': request.revision,
      },
    );
    return switch (rows.firstOrNull) {
      final row? => Ok(_blob(row)),
      null => Err(_versionGone),
    };
  }

  /// Keeps what a note of [accountId] has now, as [keepVersion] says.
  Future<ApiResult<EmptyPayload>> keepVersion(
    String accountId,
    VersionRequest request,
  ) async {
    final isThere = await _database.runTx((tx) async {
      final vault = await _lock(
        tx,
        accountId,
        request.blobId,
        request.revision,
      );
      if (vault != null) {
        await _archive(tx, vault, request.blobId);
      }
      return vault != null;
    });
    if (isThere) {
      return const Ok(EmptyPayload());
    }
    return Err(
      await _find(accountId, request.blobId) is _Kept ? _blobChanged : _deleted,
    );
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
final _versionGone = ApiError(
  code: .notFound,
  message: 'This version is not there any more.',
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
