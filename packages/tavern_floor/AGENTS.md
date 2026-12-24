# packages/tavern_floor

- **Purpose**: The live floor plan where Tavern staff see open bills and calls.
- **Allowed deps**: `intl`, `material_ui`, `tavern_core`, `tavern_protocol` (tests also `realm_core`, `realm_ui`).
- **Public API**: `lib/tavern_floor.dart` (`FloorPlanView`, `TableTile`).
- **Commands**: `./scripts/check.sh --quiet packages/tavern_floor`.
- **Invariants**: It fetches nothing: the app passes in what the bills and the order board already know, so there is no third live connection; a state never shows by color alone; every text exists in English and Slovenian. Admins draw the plan in `tavern_tables`.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
