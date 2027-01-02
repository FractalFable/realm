# packages/corsair_scan

- **Purpose**: Builds a deck from a picture of one, and takes orders on Cardmarket off wants lists, both from screenshots: reads them on the device, and lets the player check what was unclear.
- **Allowed deps**: `corsair_art`, `corsair_core`, `corsair_vision`, `flutter_bloc`, `meta`, `realm_protocol`, `realm_ui`, `realm_web_worker`, `web`.
- **Public API**: `lib/corsair_scan.dart`.
- **Commands**: `./scripts/check.sh --quiet packages/corsair_scan`.
- **Invariants**: The picture never leaves the device. In `market/`, a row that is unclear or a sum that does not fit is always shown, never guessed or left out. A picture is read on a thread of `realm_web_worker` (`startScan`), which ends when the dialog closes or another picture comes; test an answer that comes too late. The prints of the cards come from `card-prints.bin` beside the pictures of a pack (`ServerCardPrints`); without it, only lists can be read. Cards that were unclear come first and stay in their place while the player changes them. `corsair/pictures` has its other side in `apps/corsair/windows/runner/picture_picker.cpp`. Never import other `corsair_<feature>` packages.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
