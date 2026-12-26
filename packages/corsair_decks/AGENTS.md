# packages/corsair_decks

- **Purpose**: Deck builder, `<count>x<cardId>` text decklist import/export, and live legality validation for Corsair.
- **Allowed deps**: `corsair_core`, `corsair_protocol`, `flutter`, `flutter_bloc`, `meta`, `realm_client`, `realm_core`, `realm_protocol`, `realm_ui`.
- **Public API**: `lib/corsair_decks.dart` (`DeckRepository`, `ApiDeckRepository`, `LocalDeckRepository`, `FakeDeckRepository`, `DeckBuilderCubit`, `DeckBuilderState`, `DeckBuilderLoading`, `DeckBuilderReady`, `DeckBuilderFailure`, `DeckBuilderScreen` (`onShowMissing` opens what the app has for missing cards), `confirmLeavingDeck`, `DeckCardTile`, `DeckCostCurveChart`, `deckBuilderExpandedBreakpoint`).
- **Commands**: `./scripts/check.sh --quiet packages/corsair_decks`.
- **Invariants**: Never import other `corsair_<feature>` packages (card tiles render directly from `CardDefinition`); `LocalDeckRepository` always pre-seeds all 6 legal built-in starter decks from `buildStarterDeck` for immediate offline/solo play; `DeckBuilderCubit` enforces Leader color match and max-copy-per-`baseCardId` limits and validates live via `validateDeck`; text import/export delegates solely to `parseDeckListText` and `formatDeckListText`; anything new that replaces the open deck asks `confirmLeavingDeck` first; the answer to a save or delete counts only while `_player` is the same, and `load` waits for it, so test a new request with an answer that comes after a sign-out and during a load; zero hardcoded URLs or third-party franchise names.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
