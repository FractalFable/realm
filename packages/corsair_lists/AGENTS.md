# packages/corsair_lists

- **Purpose**: Lists of the cards a Corsair player owns, wants, and plans to buy.
- **Allowed deps**: `corsair_core`, `corsair_protocol`, `flutter_bloc`, `meta`, `realm_client`, `realm_core`, `realm_protocol`, `realm_ui`.
- **Public API**: `lib/corsair_lists.dart` (`CardListRepository`, `SyncedCardListRepository`, `RemoteCardLists`, `ApiCardLists`, `FakeCardLists`, `FakeCardListRepository`, `CardListsCubit`, `CardListsState`, `CardListsScreen`, `CardCountsEditor`, `showMissingCardsDialog`).
- **Commands**: `./scripts/check.sh --quiet packages/corsair_lists`.
- **Invariants**: The rules for missing cards are in `corsair_core`. `SyncedCardListRepository` keeps a change on the device before it sends it, sends an unanswered request again with the same ID and steps (or they count twice), and never shows or sends one account's lists as another's. Never import other `corsair_<feature>` packages: the app puts `CardCountsEditor` into the catalog and opens `showMissingCardsDialog` from the deck builder.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
