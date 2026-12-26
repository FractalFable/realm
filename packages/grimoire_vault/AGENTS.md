# packages/grimoire_vault

- **Purpose**: Grimoire's vault: opens it with a passphrase or a recovery key, and keeps encrypted notes on the server.
- **Allowed deps**: `grimoire_core`, `grimoire_protocol`, `realm_crypto`.
- **Public API**: `lib/grimoire_vault.dart` (`VaultKey`, `parseRecoveryKey`).
- **Commands**: `./scripts/check.sh --quiet packages/grimoire_vault`.
- **Invariants**: The passphrase, the recovery key, and the vault's key never leave the device, and never go into a log or an exception. Every seal names what it is for in its associated data. After `destroy()`, nothing is opened or sealed.
- **Tier**: Tier 4 (`lib/src/crypto/`), otherwise at least Tier 3; run `./scripts/changes.py`.
