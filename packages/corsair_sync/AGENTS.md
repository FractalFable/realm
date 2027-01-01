# packages/corsair_sync

- **Purpose**: Keeps what a Corsair player has on this device the same on all of their devices, through the account.
- **Allowed deps**: `corsair_protocol`, `crypto`, `meta`, `realm_client`, `realm_protocol` (never Flutter, never `dart:io`).
- **Public API**: `lib/corsair_sync.dart`.
- **Commands**: `./scripts/check.sh --quiet packages/corsair_sync`.
- **Invariants**:
  - Nothing that only one side has may get lost: not when a device meets the account for the first time, not when both have changed, and not when the server has lost something (a lower revision than this device has seen counts as such). Only a deletion that both sides know of deletes.
  - The device always has all of it. Without a connection, everything works and goes to the account later.
  - A change goes to the account with the revision that this device has seen. After a conflict, it looks again and joins.
  - What this version cannot read stays as it is, on both sides. A part gets a higher `format` with each field that an older app would lose.
  - Nothing changes under an open match (`isPlaying`).
  - When somebody else signs in, they get nothing of the player before, apart from what `belongsToDevice`. What the account of that player does not have waits under `sync.left.<account>`.
  - The names of parts never change. The app makes them (`apps/corsair/lib/src/sync_parts.dart`), because features don't know each other.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
