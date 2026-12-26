# packages/grimoire_vault

- **Purpose**: Grimoire's vault: opens it with a passphrase or a recovery key, and keeps encrypted notes on the server.
- **Allowed deps**: `grimoire_core`, `grimoire_protocol`, `meta`, `realm_client`, `realm_crypto`, `realm_protocol`, `web`.
- **Public API**: `lib/grimoire_vault.dart` (`VaultKey`, `VaultRepository`, `EncryptedVaultStore`, `Outbox`, `DeviceStorage`, `openDeviceStorage`, `parseRecoveryKey`).
- **Commands**: `./scripts/check.sh --quiet packages/grimoire_vault`.
- **Invariants**: The passphrase, the recovery key, and the vault's key never leave the device, and never go into a log, an exception, or the browser's storage. Every seal names what it is for in its associated data. A change is in the outbox, encrypted, before it is sent, and leaves it only once the server has it or a copy of it was made. The same envelope is sent again after a lost answer, never a new one with the same revision. Where another device was faster, both texts stay. A note that cannot be read is counted and left alone.
- **Tier**: Tier 4 (`lib/src/crypto/`), otherwise at least Tier 3; run `./scripts/changes.py`.
