# packages/realm_auth

- **Purpose**: Accounts, sessions, and one-time links for Realm servers, with their own tables.
- **Allowed deps**: `meta`, `postgres`, `realm_core`, `realm_protocol`, `realm_server_kit`, `relic`, `cryptography` (never Flutter, never `tavern_*` or `grimoire_*`).
- **Public API**: `lib/realm_auth.dart` (`authMigrations`).
- **Commands**: `./scripts/check.sh --quiet packages/realm_auth`.
- **Invariants**: App-neutral: a display name or other profile detail belongs in the app's own table. Session ids and one-time tokens are stored only as SHA-256 hashes and never logged. The rules are in `docs/ARCHITECTURE.md` §12. A new migration also updates `schema.sql` of every app server that uses this package, and its upgrade test starts from a database where only the older files ran.
- **Tier**: Tier 4; `NEEDS HUMAN SIGN-OFF`.
