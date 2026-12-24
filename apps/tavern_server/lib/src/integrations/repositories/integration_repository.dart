import 'dart:typed_data';

import 'package:postgres/postgres.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_vault/realm_vault.dart';

/// An encrypted API key, and what admins may know about it.
typedef SavedKey = ({
  IntegrationProvider provider,
  SealedSecret sealed,
  String? hint,
  DateTime updatedAt,
});

/// Keeps encrypted API keys in Postgres.
class IntegrationRepository(final Pool<void> _database) {
  /// The id that this venue's keys are bound to.
  Future<String> venueId() async {
    final rows = await _database.execute(
      'SELECT venue_id::text FROM integration_vault',
    );
    return rows.single[0]! as String;
  }

  /// Every saved key.
  Future<List<SavedKey>> list() async {
    final rows = await _database.execute('''
SELECT provider, master_key_version, wrapped_key, ciphertext, key_hint, updated_at
FROM integration_credentials''');
    return [
      for (final row in rows)
        (
          provider: .fromName(row[0]! as String),
          sealed: SealedSecret(
            masterKeyVersion: row[1]! as int,
            wrappedKey: row[2]! as Uint8List,
            ciphertext: row[3]! as Uint8List,
          ),
          hint: row[4] as String?,
          updatedAt: row[5]! as DateTime,
        ),
    ];
  }

  /// Saves a key instead of the one before, and notes that [accountId] did it.
  Future<void> save(
    IntegrationProvider provider,
    SealedSecret sealed, {
    required String? hint,
    required String accountId,
  }) => _database.runTx((tx) async {
    await tx.execute(
      Sql.named('''
INSERT INTO integration_credentials
  (provider, master_key_version, wrapped_key, ciphertext, key_hint)
VALUES (@provider, @version:int4, @wrappedKey:bytea, @ciphertext:bytea, @hint)
ON CONFLICT (provider) DO UPDATE SET
  master_key_version = excluded.master_key_version,
  wrapped_key = excluded.wrapped_key,
  ciphertext = excluded.ciphertext,
  key_hint = excluded.key_hint,
  updated_at = excluded.updated_at'''),
      parameters: {
        'provider': provider.name,
        'version': sealed.masterKeyVersion,
        'wrappedKey': sealed.wrappedKey,
        'ciphertext': sealed.ciphertext,
        'hint': hint,
      },
    );
    await _note(tx, provider, 'saved', accountId);
  });

  /// Deletes a key and notes who did it. Returns whether there was one.
  Future<bool> delete(
    IntegrationProvider provider, {
    required String accountId,
  }) => _database.runTx((tx) async {
    final result = await tx.execute(
      Sql.named(
        'DELETE FROM integration_credentials WHERE provider = @provider',
      ),
      parameters: {'provider': provider.name},
    );
    if (result.affectedRows == 0) {
      return false;
    }
    await _note(tx, provider, 'deleted', accountId);
    return true;
  });

  /// Replaces [old] with the same key under another master key, unless an admin
  /// has saved or deleted it meanwhile.
  Future<void> replaceSealed(
    IntegrationProvider provider, {
    required SealedSecret old,
    required SealedSecret sealed,
  }) => _database.execute(
    Sql.named('''
UPDATE integration_credentials
SET master_key_version = @version:int4, wrapped_key = @wrappedKey:bytea
WHERE provider = @provider AND wrapped_key = @oldKey:bytea'''),
    parameters: {
      'provider': provider.name,
      'version': sealed.masterKeyVersion,
      'wrappedKey': sealed.wrappedKey,
      'oldKey': old.wrappedKey,
    },
  );

  static Future<void> _note(
    TxSession tx,
    IntegrationProvider provider,
    String change,
    String accountId,
  ) => tx.execute(
    Sql.named('''
INSERT INTO integration_credential_changes (provider, change, account_id)
VALUES (@provider, @change, @accountId:uuid)'''),
    parameters: {
      'provider': provider.name,
      'change': change,
      'accountId': accountId,
    },
  );
}
