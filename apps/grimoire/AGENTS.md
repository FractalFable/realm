# apps/grimoire

- **Purpose**: Multi-platform (Web-first, expanding to macOS/Windows/mobile) E2EE interactive notes client shell.
- **Allowed deps**: `flutter_bloc`, `go_router`, `realm_core`, `realm_client`, `realm_protocol`, `realm_ui`, `realm_auth_ui`, `realm_a2ui`, `grimoire_assistant`, `grimoire_core`, `grimoire_notes`, `grimoire_protocol`, `grimoire_vault` (zero `tavern_*`).
- **Public API**: `lib/main.dart` asks the server for its bootstrap; `lib/src/app.dart` (`GrimoireApp`) then puts `AuthGate` and `VaultGate` in front of `Workspace`, or shows a demo that keeps nothing if the server has no database. `lib/src/offline_auth.dart` lets whoever signed in last get to their locked notes without a connection, and `web/offline_worker.js` keeps the app itself (`scripts/test_offline_worker.mjs`).
- **Commands**: `(cd apps/grimoire && flutter test --reporter=failures-only)` and `./scripts/check.sh --quiet`; run the demo with `node scripts/run_flows.mjs grimoire`; `scripts/write_grimoire_notes.mjs` drives a real installation. `apps/grimoire/tool/fetch_fonts.sh` loads the fonts for emoji and other scripts into `web/fonts` (not in git); without them, a local build shows boxes.
- **Invariants**: Thin shell only (business logic lives in `grimoire_notes` / `grimoire_core`); `kDebugMode`-only `ext.realm.getState` exposes zero secrets/PII; zero hardcoded `http(s)://` URLs or fixed brands in `lib/`; `ValueKey` + `Semantics` on controls.
- **Tier**: Tier 2–3 (`apps/grimoire/**`).
