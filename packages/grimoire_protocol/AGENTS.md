# packages/grimoire_protocol

- **Purpose**: Grimoire DTOs and endpoints: a vault's wrapped keys and its encrypted notes.
- **Allowed deps**: `grimoire_core`, `meta`, `realm_core`, `realm_protocol` (never Flutter, never `dart:io`).
- **Public API**: `lib/grimoire_protocol.dart` (`VaultKeysDto`, `VaultStatusDto`, `SealedKeyDto`, `getVault`, `saveVaultKeys`, `ListBlobsRequest`, `BlobPageDto`, `DeleteBlobRequest`, `listBlobs`, `saveBlob`, `deleteBlob`, `maxBlobBytes`).
- **Commands**: `./scripts/check.sh --quiet packages/grimoire_protocol`.
- **Invariants**: No field may hold, or hint at, a title, a text, or a key that opens something, because the server and its backups see all of it. Ids are random UUIDs (`newBlobId`). A save carries the next revision, and the same save sent twice is fine. Decoding refuses costs of Argon2id that would freeze a device.
- **Tier**: at least Tier 3; run `./scripts/changes.py`.
