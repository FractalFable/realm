/// Grimoire's vault: opens it with a passphrase or a recovery key, and keeps
/// encrypted notes on the server.
library;

export 'src/crypto/recovery_key.dart' show parseRecoveryKey;
export 'src/crypto/vault_crypto.dart';
export 'src/cubit/vault_cubit.dart';
export 'src/repositories/browser_storage.dart'
    if (dart.library.js_interop) 'src/repositories/browser_storage_web.dart';
export 'src/repositories/encrypted_vault_store.dart';
export 'src/repositories/offline_copy.dart';
export 'src/repositories/offline_storage.dart'
    if (dart.library.js_interop) 'src/repositories/offline_storage_web.dart';
export 'src/repositories/outbox.dart';
export 'src/repositories/sealed_settings.dart';
export 'src/repositories/vault_repository.dart';
export 'src/ui/vault_gate.dart';
export 'src/ui/vault_keys_dialog.dart';
