# packages/grimoire_vault

- **Purpose**: Grimoire's vault: opens it with a passphrase or a recovery key, and keeps encrypted notes on the server.
- **Allowed deps**: `flutter_bloc`, `grimoire_core`, `grimoire_protocol`, `meta`, `realm_client`, `realm_core`, `realm_crypto`, `realm_protocol`, `realm_ui`, `web`.
- **Public API**: `lib/grimoire_vault.dart`.
- **Commands**: `./scripts/check.sh --quiet packages/grimoire_vault`.
- **Invariants**: The passphrase, the recovery key, and the vault's key never leave the device, and never go into a log, an exception, or the browser's storage. What only this device should know, such as a key for a language model, goes through `SealedSettings`: sealed with the vault's key, never sent, and gone after a sign-out. Every seal names what it is for in its associated data. A change is in the outbox, encrypted, before it is sent, and leaves it only once the server has it or a copy of it was made. The same envelope is sent again after a lost answer, never a new one with the same revision. Where another device was faster, both texts stay. The `OfflineCopy` holds only what the server confirmed, as encrypted as there; it opens the vault only if the server cannot be reached, never after a refusal, and never decides whether a change of the keys arrived. A note that cannot be read is counted and left alone. The recovery key is shown once, and only the person's own tick leads on from it; if nobody knows whether the server took new keys, the screen says so.
- **Tier**: Tier 4 (`lib/src/crypto/`), otherwise at least Tier 3; run `./scripts/changes.py`.
