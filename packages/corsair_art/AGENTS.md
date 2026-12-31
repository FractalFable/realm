# packages/corsair_art

- **Purpose**: Draws what card packs and Corsair describe in simple shapes: places, treasures, and the text of cards.
- **Allowed deps**: `corsair_core`, `realm_ui`.
- **Public API**: `lib/corsair_art.dart`.
- **Commands**: `./scripts/check.sh --quiet packages/corsair_art`.
- **Invariants**:
  - Any feature package may use this one, so it knows nothing about screens, cubits, or storage.
  - Text of a card is always an `EffectText`, and its trigger a `TriggerText` where all of it is shown, so that it looks as printed everywhere.
  - `DeckHighlighter` dims the cards of a deck that a number of it (`HighlightSource`) does not count. What it holds must match how that number counts, also for cards without a cost.
  - A treasure can be on any color and as small as text: keep both edges of `TreasurePicture`, the dark one and the light one.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
