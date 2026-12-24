# packages/realm_vault

- **Purpose**: Encrypts operators' API keys on the server (envelope encryption, key ring, masked hints).
- **Allowed deps**: `meta`, `realm_crypto` (never Flutter, never `dart:io`).
- **Public API**: `lib/realm_vault.dart` (`MasterKeys`, `KeyVault`, `SecretLabel`, `SealedSecret`, `VaultException`, `maskedKeyHint`).
- **Commands**: `./scripts/check.sh --quiet packages/realm_vault`.
- **Invariants**: All crypto goes through `RealmAeadCipher` with XChaCha20-Poly1305; the sealed format has a fixed test value, so a change needs a new format name in the associated data and a way to read the old one; no exception or `toString` holds a key or secret; a new version of `cryptography` needs a `security-auditor` check.
- **Tier**: at least Tier 4; run `./scripts/changes.py`.
