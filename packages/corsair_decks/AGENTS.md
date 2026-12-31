# packages/corsair_decks

- **Purpose**: Deck builder, `<count>x<cardId>` text decklist import/export, and live legality validation for Corsair.
- **Allowed deps**: `corsair_art`, `corsair_core`, `corsair_protocol`, `flutter`, `flutter_bloc`, `realm_client`, `realm_core`, `realm_protocol`, `realm_ui`.
- **Public API**: `lib/corsair_decks.dart`. `art` of `DeckBuilderScreen` draws the pictures of the cards; without it they are drawn as text. `onShowMissing` of `DeckBuilderScreen` opens what the app has for missing cards, and `onReadPicture` what reads a deck from a picture.
- **Commands**: `./scripts/check.sh --quiet packages/corsair_decks`.
- **Invariants**: Never import other `corsair_<feature>` packages (card tiles render directly from `CardDefinition`); `LocalDeckRepository` always pre-seeds `CardCatalog.starterDecks` for immediate offline/solo play; `DeckBuilderCubit` enforces Leader color match and max-copy-per-`baseCardId` limits and validates live via `validateDeck`; text import/export delegates solely to `parseDeckListText` and `formatDeckListText`; anything new that replaces the open deck asks `confirmLeavingDeck` first; the answer to a save or delete counts only while `_player` is the same, and `load` waits for it, so test a new request with an answer that comes after a sign-out and during a load; zero hardcoded URLs or third-party franchise names.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
