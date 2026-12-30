# packages/corsair_art

- **Purpose**: Draws what card packs and Corsair describe in simple shapes: places and treasures.
- **Allowed deps**: `corsair_core`, `realm_ui`.
- **Public API**: `lib/corsair_art.dart`.
- **Commands**: `./scripts/check.sh --quiet packages/corsair_art`.
- **Invariants**:
  - Any feature package may use this one, so it knows nothing about screens, cubits, or storage.
  - A treasure can be on any color and as small as text: keep both edges of `TreasurePicture`, the dark one and the light one.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
