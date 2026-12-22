# apps/tavern_server

- **Purpose**: Tavern backend server built on `realm_server_kit` and `tavern_core`.
- **Allowed deps**: `meta`, `postgres`, `realm_core`, `realm_protocol`, `realm_server_kit`, `tavern_core`, `tavern_protocol`, `relic` (never Flutter, never `grimoire_*`).
- **Public API**: `lib/tavern_server.dart` (`createTavernServerApp`, `TavernDatabase`, `MenuRepository`, `readMenuFile`, `VenueRepository`, `readVenueFile`) and `bin/tavern_server.dart`.
- **Commands**: `(cd apps/tavern_server && dart test --reporter=failures-only)` and `./scripts/check.sh --quiet`; run it without a database with `TAVERN_VENUE_FILE=apps/tavern_server/example/example_venue.json TAVERN_MENU_FILE=apps/tavern_server/example/menu.json dart run apps/tavern_server/bin/tavern_server.dart`. With `DATABASE_URL` set, `... tavern_server.dart import-menu <file>` replaces the whole menu in the database, sold-out flags included, and `import-venue <file>` replaces the venue's name, branding and opening hours.
- **Environment**: `HOST`, `PORT`, `DATABASE_URL_FILE` or `DATABASE_URL` (`postgres://user:password@host/name`, TLS unless `?sslmode=disable`), `MIGRATIONS_DIR` (default: `../migrations` from the program), `TAVERN_MENU_FILE` (demo menu JSON, only without a database), `TAVERN_VENUE_FILE` (name, branding and opening hours, see `example/example_venue.json`, only without a database; `Example Venue` until there are details), `TRUST_PROXY=true` only behind a reverse proxy.
- **Invariants**: A migration PR also updates `schema.sql`; Server-authoritative prices/totals; zero BYOK secrets in bootstrap; zero hardcoded `http(s)://` URLs in `lib/`.
- **Tier**: Tier 3 minimum (`apps/*_server/**`); Tier 4 for `auth/`, `payments/`, `integrations/`, `migrations/`.
