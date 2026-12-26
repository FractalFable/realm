# packages/realm_server_kit

- **Purpose**: App-neutral Relic 2 server helpers (`/health`, `/api/v1/bootstrap`, JSON responses, secrets, Postgres pool, migrations).
- **Allowed deps**: `meta`, `postgres`, `realm_core`, `realm_protocol`, `relic` only (never Flutter, never `tavern_*` or `grimoire_*`).
- **Public API**: `lib/realm_server_kit.dart` (`RealmServerSpec`, `createRealmApp`, `RelicApp.handle`, `handleSignIn`, `handleAs`, `Authenticator`, `Reply`, `isSameOrigin`, `RateLimiter`, `LiveHub`, `RelicApp.serveLive`, `WebAppManifest`, `RelicApp.serveManifest`, `jsonOk`, `jsonError`, `readSecret`, `openDatabase`, `MigrationSource`, `migrate`); `lib/testing.dart` (`TestPostgres`, a throwaway real Postgres) only from `test/`.
- **Commands**: `(cd packages/realm_server_kit && dart test --reporter=failures-only)` and `./scripts/check.sh --quiet`.
- **Invariants**: App-neutral; `handle` refuses an endpoint with `requiresAuth` at startup, and `handleAs` one without; requests that sign in or change something with a session must come from the same origin; live events are hints without details, published after the commit; errors never reveal the cause; errors about a database URL never repeat it (it holds the password); turn on `trustProxy` only behind a proxy; zero secrets in `/api/v1/bootstrap`; zero hardcoded `http(s)://` URLs in `lib/`.
- **Tier**: Tier 3 (`packages/realm_server_kit/**`); Tier 4 for the migrator (`lib/src/db/`).
