/// Grimoire's vault: opens it with a passphrase or a recovery key, and keeps
/// encrypted notes on the server.
library;

export 'src/crypto/recovery_key.dart' show parseRecoveryKey;
export 'src/crypto/vault_crypto.dart';
