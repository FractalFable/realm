# apps/grimoire_server

- **Purpose**: Zero-knowledge Grimoire server: accounts, and vaults of encrypted notes in Postgres.
- **Allowed deps**: `grimoire_core`, `grimoire_protocol`, `meta`, `postgres`, `realm_auth`, `realm_core`, `realm_protocol`, `realm_server_kit`, `relic` (never Flutter, never `tavern_*`).
- **Public API**: `lib/grimoire_server.dart` and `bin/grimoire_server.dart`.
- **Commands**: `./scripts/check.sh --quiet apps/grimoire_server`. The program also has `invite <email>`, `reset-password <email>`, `reset-admin`, and `delete-vault <email>`; run it with a wrong argument to see what they do.
- **Environment**: `HOST` (default `127.0.0.1`), `PORT` (default `8081`), `DATABASE_URL_FILE` or `DATABASE_URL` (without one, the server keeps no notes and has no accounts), `MIGRATIONS_DIR`, `AUTH_MIGRATIONS_DIR` (both found by themselves only in this repository), `PUBLIC_URL` (root address, so that printed links are complete), `TRUST_PROXY` (`true` | `false`), `GRIMOIRE_NAME`, `GRIMOIRE_COLOR` (such as `283593`).
- **Invariants**: It stores only ciphertext, wrapped keys, random ids, revisions, sizes, and times, and never logs a request body. Every query on a vault names the account of the session, so an id alone reaches nothing. A save applies only on top of the revision before it; the same save again gets the same answer, because an answer can get lost. A deleted note leaves its row without a ciphertext, so that a late save cannot bring it back. A new passphrase never changes `key_version`, since the notes stay sealed with the same key. A new migration also updates `schema.sql`.
- **Tier**: Tier 3 minimum (`apps/*_server/**`); Tier 4 for `auth/`, `migrations/`, and what decides who reaches a vault.
