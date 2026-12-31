# packages/corsair_scan

- **Purpose**: Builds a deck from a picture of one: reads it on the device, and lets the player check what was unclear.
- **Allowed deps**: `corsair_core`, `corsair_vision`, `flutter_bloc`, `meta`, `realm_protocol`, `realm_ui`, `realm_web_worker`, `web`.
- **Public API**: `lib/corsair_scan.dart`.
- **Commands**: `./scripts/check.sh --quiet packages/corsair_scan`.
- **Invariants**: The picture never leaves the device. A picture is read in an isolate, or in a web worker (`assets/scan_worker.js`, whose entry is `lib/src/reading/scan_worker.dart`), and both end when the dialog closes or another picture comes; test an answer that comes too late. The prints of the cards come from `card-prints.bin` beside the pictures of a pack (`ServerCardPrints`); without it, only lists can be read. Cards that were unclear come first and stay in their place while the player changes them. `corsair/pictures` has its other side in `apps/corsair/windows/runner/picture_picker.cpp`. Never import other `corsair_<feature>` packages.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
