# packages/realm_server_kit

- **Purpose**: App-neutral Relic 2 server helpers (`/health`, `/api/v1/bootstrap`, JSON responses).
- **Allowed deps**: `meta`, `realm_core`, `realm_protocol`, `relic` only (never Flutter, never `tavern_*` or `grimoire_*`).
- **Public API**: `lib/realm_server_kit.dart` (`RealmServerSpec`, `createRealmApp`, `RelicApp.handle`, `RateLimiter`, `jsonOk`, `jsonError`).
- **Commands**: `(cd packages/realm_server_kit && dart test --reporter=failures-only)` and `./scripts/check.sh --quiet`.
- **Invariants**: App-neutral; endpoints with `requiresAuth` fail at startup until `realm_auth` exists; errors never reveal the cause; turn on `trustProxy` only behind a proxy; zero secrets in `/api/v1/bootstrap`; zero hardcoded `http(s)://` URLs in `lib/`.
- **Tier**: Tier 3 (`packages/realm_server_kit/**`).
