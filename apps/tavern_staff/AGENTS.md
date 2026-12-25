# apps/tavern_staff

- **Purpose**: Responsive Flutter web shell for Tavern staff and managers.
- **Allowed deps**: `flutter_bloc`, `go_router`, `material_ui`, `realm_client`, `realm_core`, `realm_ui`, `tavern_assistant`, `tavern_auth_ui`, `tavern_bills`, `tavern_cash_reports`, `tavern_core`, `tavern_events_admin`, `tavern_fiscal`, `tavern_floor`, `tavern_integrations`, `tavern_menu_admin`, `tavern_notifications`, `tavern_order_board`, `tavern_recipes`, `tavern_shifts`, `tavern_staff_admin`, `tavern_statistics`, `tavern_stock`, `tavern_tables`, `tavern_tickets`, `tavern_venue`, `tavern_venue_code`, `tavern_weather` (zero `dart:io`, zero `grimoire_*`).
- **Public API**: `lib/src/app.dart` (`TavernStaffApp`) and `lib/main.dart`.
- **Commands**: `(cd apps/tavern_staff && flutter test --reporter=failures-only)` and `./scripts/check.sh --quiet`; start `tavern_server`, then `node scripts/preview_app.mjs tavern_staff --api http://localhost:8080`.
- **Invariants**: Everything but the setup and invite links is behind `AuthGate`, and every staff screen shows `SignedInBar`; the displays of the bar and the kitchen have addresses of their own (`/bar`, `/kitchen`); `web/push_worker.js` shows a notification for every message, or Safari takes the permission away, iPhones need `web/manifest.json` for them, and `web/flutter_bootstrap.js` keeps out Flutter's own service worker, which would end them; Web-compatible; zero hardcoded venue brands or `http(s)://` URLs in `lib/`; `ValueKey` + `Semantics` on controls.
- **Tier**: Tier 2–3 (`apps/tavern_staff/**`), and Tier 4 for sign-in.
