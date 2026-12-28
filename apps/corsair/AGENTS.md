# apps/corsair

- **Purpose**: Responsive Flutter shell, for browsers and as a Windows app ([Windows App](../../docs/apps/CORSAIR.md#5-windows-app)), for the Corsair online card battle simulator (lobby, deck builder, card catalog, auth/profile, and playmat).
- **Allowed deps**: `corsair_auth_ui`, `corsair_catalog`, `corsair_core`, `corsair_decks`, `corsair_learning`, `corsair_lobby`, `corsair_meta`, `corsair_protocol`, `corsair_table`, `corsair_voyage`, `flutter_bloc`, `go_router`, `realm_build_version`, `realm_client`, `realm_core`, `realm_protocol`, `realm_ui`, `web` (zero `dart:io` in `lib/`, zero plugins with a Windows part, zero `tavern_*`, zero `grimoire_*`).
- **Public API**: `lib/src/corsair_app.dart`, `lib/src/routes.dart`, `lib/src/offline_repositories.dart`, `lib/src/mode_match.dart` (`ModeMatchScreen`, the table for every solo mode), and `lib/main.dart`.
- **Commands**: `(cd apps/corsair && flutter test --no-pub --reporter=failures-only)`, `(cd apps/corsair && flutter build web --no-pub)`, and `./scripts/check.sh --quiet`; preview against `corsair_server` with `node scripts/run_flows.mjs corsair`.
- **Invariants**: Thin shell only (all game engine, deck rules, lobby, auth, and playmat logic live in `packages/corsair_*`); automatic offline fallback to built-in zero-IP starter decks and solo play when signed out or when the backend is unreachable; zero copyrighted/trademarked names, card codes, or artwork; zero hardcoded `http(s)://` URLs in `lib/`; `ValueKey` + `Semantics` identifiers on primary controls.
- **Tier**: Tier 2–3 (`apps/corsair/**`).
