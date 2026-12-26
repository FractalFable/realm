# packages/tavern_floor

- **Purpose**: The live floor plan where Tavern staff see open bills, calls and reservations.
- **Allowed deps**: `intl`, `material_ui`, `tavern_core`, `tavern_protocol` (tests also `realm_core`, `realm_ui`).
- **Public API**: `lib/tavern_floor.dart` (`FloorScreen`).
- **Commands**: `./scripts/check.sh --quiet packages/tavern_floor`.
- **Invariants**: It fetches nothing: the app passes in what the bills, the order board and the reservations already know, so there is no live connection of its own, and what else staff can do at a table (`tableAction`); every call is in sight in every zone, whether or not its table is on the plan; a table without a spot can still be opened; a state never shows by color alone; every text exists in English and Slovenian. Admins draw the plan in `tavern_tables`.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
