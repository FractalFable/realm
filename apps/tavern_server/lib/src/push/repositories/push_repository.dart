import 'dart:typed_data';

import 'package:postgres/postgres.dart';
import 'package:realm_vault/realm_vault.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// Keeps in Postgres which browsers get notifications, and the encrypted key
/// that signs them.
class PushRepository(final Pool<void> _database) {
  /// The key that signs notifications, or `null` if there is none yet.
  Future<SealedSecret?> senderKey() async {
    final rows = await _database.execute('''
SELECT master_key_version, wrapped_key, ciphertext FROM push_sender_key''');
    return switch (rows.firstOrNull) {
      null => null,
      final row => SealedSecret(
        masterKeyVersion: row[0]! as int,
        wrappedKey: row[1]! as Uint8List,
        ciphertext: row[2]! as Uint8List,
      ),
    };
  }

  /// Stores the first key, unless another server was faster.
  Future<void> addSenderKey(SealedSecret key) => _database.execute(
    Sql.named('''
INSERT INTO push_sender_key (master_key_version, wrapped_key, ciphertext)
VALUES (@version:int4, @wrappedKey:bytea, @ciphertext:bytea)
ON CONFLICT DO NOTHING'''),
    parameters: _parameters(key),
  );

  /// Stores [key] instead of [old], unless another server was faster. If it
  /// [isOther], and not the same one under another master key, then no browser
  /// accepts it, so this also forgets them all.
  Future<void> replaceSenderKey(
    SealedSecret key, {
    required SealedSecret old,
    required bool isOther,
  }) => _database.runTx((tx) async {
    final result = await tx.execute(
      Sql.named('''
UPDATE push_sender_key SET master_key_version = @version:int4,
  wrapped_key = @wrappedKey:bytea, ciphertext = @ciphertext:bytea
WHERE wrapped_key = @old:bytea'''),
      parameters: {..._parameters(key), 'old': old.wrappedKey},
    );
    if (isOther && result.affectedRows > 0) {
      await tx.execute('DELETE FROM push_subscriptions');
      await tx.execute('DELETE FROM order_notices');
    }
  });

  static Map<String, Object?> _parameters(SealedSecret key) => {
    'version': key.masterKeyVersion,
    'wrappedKey': key.wrappedKey,
    'ciphertext': key.ciphertext,
  };

  /// Remembers the browser of a session instead of the one before. Returns
  /// `false` if the session has just ended.
  Future<bool> save(Uint8List sessionIdHash, PushSubscriptionDto browser) =>
      _database.runTx((tx) async {
        // Signing out now waits, and then takes the new row along.
        final sessions = await tx.execute(
          Sql.named('''
SELECT 1 FROM sessions WHERE id_hash = @session:bytea FOR KEY SHARE'''),
          parameters: {'session': sessionIdHash},
        );
        if (sessions.isEmpty) {
          return false;
        }
        // One at a time for each browser.
        await tx.execute(
          Sql.named(
            'SELECT pg_advisory_xact_lock(hashtextextended(@endpoint, 0))',
          ),
          parameters: {'endpoint': browser.endpoint},
        );
        // Left over from a session that this browser has lost.
        await tx.execute(
          Sql.named('''
DELETE FROM push_subscriptions
WHERE endpoint = @endpoint AND session_id_hash <> @session:bytea'''),
          parameters: {'endpoint': browser.endpoint, 'session': sessionIdHash},
        );
        await tx.execute(
          Sql.named('''
INSERT INTO push_subscriptions (session_id_hash, endpoint, p256dh, auth)
VALUES (@session:bytea, @endpoint, @p256dh, @auth)
ON CONFLICT (session_id_hash) DO UPDATE SET endpoint = excluded.endpoint,
  p256dh = excluded.p256dh, auth = excluded.auth'''),
          parameters: {'session': sessionIdHash, ...browser.toJson()},
        );
        return true;
      });

  /// Forgets the browser of a session.
  Future<void> delete(Uint8List sessionIdHash) => _database.execute(
    Sql.named('''
DELETE FROM push_subscriptions WHERE session_id_hash = @session:bytea'''),
    parameters: {'session': sessionIdHash},
  );

  /// Forgets a browser that no longer accepts anything at [endpoint].
  Future<void> forget(String endpoint) => _database.execute(
    Sql.named('DELETE FROM push_subscriptions WHERE endpoint = @endpoint'),
    parameters: {'endpoint': endpoint},
  );

  /// Every browser to notify at the time [now], at most 200, but not the one of
  /// the session [except].
  ///
  /// A session that nobody has used for a while still counts, because a tablet
  /// on the bar has to hear about new orders. One that is over, 12 hours after
  /// the sign-in, does not.
  Future<List<PushSubscriptionDto>> all(
    DateTime now, {
    Uint8List? except,
  }) async {
    final rows = await _database.execute(
      Sql.named('''
SELECT p.endpoint, p.p256dh, p.auth FROM push_subscriptions p
JOIN sessions s ON s.id_hash = p.session_id_hash
JOIN accounts a ON a.id = s.account_id
WHERE s.expires_at > @now:timestamptz AND a.disabled_at IS NULL
  AND s.id_hash IS DISTINCT FROM @except:bytea
ORDER BY s.last_used_at DESC LIMIT 200'''),
      parameters: {'now': now, 'except': except},
    );
    return [
      for (final row in rows)
        PushSubscriptionDto(
          endpoint: row[0]! as String,
          p256dh: row[1]! as String,
          auth: row[2]! as String,
        ),
    ];
  }
}
