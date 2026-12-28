# apps/tavern_guest

- **Purpose**: Responsive Flutter web shell for Tavern guest ordering and discovery.
- **Allowed deps**: `flutter_bloc`, `realm_client`, `realm_core`, `realm_ui`, `tavern_core`, `tavern_events`, `tavern_guest_order`, `tavern_menu`, `tavern_protocol`, `tavern_push_device`, `tavern_reservations`, `tavern_songs`, `tavern_trivia`, `tavern_venue` (zero `dart:io`, zero `grimoire_*`).
- **Public API**: `lib/src/app.dart` and `lib/main.dart`.
- **Commands**: `(cd apps/tavern_guest && flutter test --reporter=failures-only)` and `./scripts/check.sh --quiet`; start `tavern_server` with the example menu, then `node scripts/preview_app.mjs tavern_guest --api http://localhost:8080`.
- **Ordering and calling the staff**: with a scanned code (`/t/<code>`) and the capability `onlineOrderingEnabled`; preview it with `--page /t/<code>`. With `venueCodeEnabled`, the cart of a guest at a table also asks for the code on display in the venue. Without a code, guests can order to take away if the venue also has `takeawayEnabled`, while the server says that the venue is open and staff have not paused it.
- **Notifications**: a guest who takes away can hear that the order is ready or cancelled, if the server has `REALM_MASTER_KEY` and `PUBLIC_URL`. `web/push_worker.js` has their texts in every `GuestLanguage`, and shows one for every message. `web/flutter_bootstrap.js` keeps out Flutter's own service worker, which would end them. iPhones have none, because a page there would have to be on the Home Screen first.
- **Songs**: with a scanned code and the capability `songRequestsEnabled`, also if guests cannot order.
- **Reservations**: with the capability `reservationsEnabled`, with or without a scanned code. The browser keeps only the secret tokens of the guest's reservations.
- **Events and photos**: only with the capability `eventsEnabled`, which needs a server with a database.
- **Pub quiz**: only with a scanned code and the capability `triviaEnabled`, also if the venue takes no orders; the button appears once staff open a quiz. `/quiz` is the big screen for a television, without a code, and `/quiz?lang=sl` that in Slovenian.
- **Languages**: those of `GuestLanguage`. It starts in the one the guest chose last, else that of the browser, else English. A text that the venue has not translated shows in English, or in another language it has. Texts of the app must not fall back: add each new one in every language.
- **Writing guest texts**: German says `Sie`, Italian `tu` (never `voi`), Slovenian and Croatian `vi`. A word takes the gender and number of what it is about, so check it on every place that shows it.
- **Invariants**: Thin shell only (features live in `tavern_<feature>` packages); calls the server on its own origin; web-compatible; zero hardcoded venue brands or `http(s)://` URLs in `lib/`; `ValueKey` + `Semantics` on controls.
- **Tier**: Tier 2–3 (`apps/tavern_guest/**`).
