# apps/tavern_server

- **Purpose**: Tavern backend server built on `realm_server_kit` and `tavern_core`.
- **Allowed deps**: `realm_core`, `realm_protocol`, `realm_server_kit`, `tavern_core`, `tavern_protocol`, `relic` (never Flutter, never `grimoire_*`).
- **Public API**: `lib/tavern_server.dart` (`createTavernServerApp`, `MenuRepository`) and `bin/tavern_server.dart`.
- **Commands**: `(cd apps/tavern_server && dart test --reporter=failures-only)` and `./scripts/check.sh --quiet`; run it with `TAVERN_MENU_FILE=apps/tavern_server/example/menu.json dart run apps/tavern_server/bin/tavern_server.dart`.
- **Environment**: `HOST`, `PORT`, `TAVERN_NAME`, `TAVERN_MENU_FILE` (menu JSON, read at startup, until the menu moves to Postgres), `TRUST_PROXY=true` only behind a reverse proxy.
- **Invariants**: Server-authoritative prices/totals; zero BYOK secrets in bootstrap; zero hardcoded `http(s)://` URLs in `lib/`.
- **Tier**: Tier 3 minimum (`apps/*_server/**`); Tier 4 for `auth/`, `payments/`, `integrations/`, `migrations/`.
