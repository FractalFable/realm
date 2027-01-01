# packages/corsair_art

- **Purpose**: What several features of Corsair share: how card packs and cards are drawn in simple shapes and text, and the components of their screens.
- **Allowed deps**: `corsair_core`, `realm_ui`.
- **Public API**: `lib/corsair_art.dart`.
- **Commands**: `./scripts/check.sh --quiet packages/corsair_art`.
- **Invariants**:
  - Any feature package may use this one, so it knows nothing about screens, cubits, or storage.
  - A component that a second feature needs moves here, instead of being copied. One that has nothing to do with cards or matches, and that other apps could use, goes to `realm_ui`; a text without Flutter, such as `counted`, goes to `corsair_core`.
  - Text of a card is always an `EffectText`, and its trigger a `TriggerText` where all of it is shown, so that it looks as printed everywhere.
  - `DeckHighlighter` dims the cards of a deck that a number of it (`HighlightSource`) does not count. What it holds must match how that number counts, also for cards without a cost.
  - A treasure can be on any color and as small as text: keep both edges of `TreasurePicture`, the dark one and the light one.
  - A card that is only named in a text is a `CardMention` or in a `TextWithCardNames`, and its screen or dialog is in a `CardMentionPage`, so that the mouse pointer shows the card large.
  - Wherever a player chooses a deck, it is `showDeckChoice`, or `showDeckSwitches` to turn some on and off, so that the search and the filters are the same everywhere. Tests pick a deck inside `<name>_picker` without `.last`, and check its mark.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
