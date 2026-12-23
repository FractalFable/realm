# packages/tavern_tables

- **Purpose**: Tables for Tavern admins: add, rename, and print their QR cards.
- **Allowed deps**: `flutter_bloc`, `material_ui`, `meta`, `qr`, `realm_client`, `realm_core`, `realm_protocol`, `realm_ui`, `tavern_core`, `tavern_protocol`, `web`.
- **Public API**: `lib/tavern_tables.dart` (`TablesCubit`, `TableRepository`, `ApiTableRepository`, `FakeTableRepository`, `tableCardsPage`, `printPage`).
- **Commands**: `./scripts/check.sh --quiet packages/tavern_tables`.
- **Invariants**: The server decides who may do what; after a change whose result is unknown, the list goes away, so that nobody prints a dead code; a form stays open until the server has saved it; every text on the printed page is escaped, because the page runs on the app's own origin; cards are black on white with a QR border of 4 modules; every text exists in English and Slovenian.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
