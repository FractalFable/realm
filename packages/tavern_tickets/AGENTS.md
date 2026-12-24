# packages/tavern_tickets

- **Purpose**: The displays where the bar and the kitchen see what to make.
- **Allowed deps**: `flutter_bloc`, `material_ui`, `realm_client`, `realm_protocol`, `realm_ui`, `tavern_core`, `tavern_protocol`.
- **Public API**: `lib/tavern_tickets.dart` (`TicketsScreen`, `TicketsCubit`, `TicketBoard`, `TicketRepository`, `ApiTicketRepository`, `FakeTicketRepository`).
- **Commands**: `./scripts/check.sh --quiet packages/tavern_tickets`.
- **Invariants**: One cubit shows one station, the longest wait first; live events are only hints, so it fetches at the start, after every connect, after every event, after every finished ticket, and every 20 seconds without a connection; each ticket rings once, and none on the first load; a line with a recipe is a button, and the app opens the recipe; every text exists in English and Slovenian.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
