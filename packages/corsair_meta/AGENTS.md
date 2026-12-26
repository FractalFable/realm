# packages/corsair_meta

- **Purpose**: Meta simulator screen for Corsair: decks play each other for matchup statistics, and improve themselves for the meta.
- **Allowed deps**: `corsair_core`, `flutter_bloc`, `meta`, `realm_ui`.
- **Public API**: `lib/corsair_meta.dart` (`MetaScreen`, `MetaCubit`, `MetaState`, `MetaCandidate`, `MetaEffort`, `DeckImprovement`).
- **Commands**: `./scripts/check.sh --quiet packages/corsair_meta`.
- **Invariants**:
  - The simulation itself is in `corsair_core`; this package only chooses, paces, and shows it.
  - `MetaCubit` works on the UI thread and pauses after every step or two (a step is two matches, about 50 ms in Chrome). A start or stop raises `_run`, and an older run then ends without emitting.
  - While something runs, the decks and settings can't change. A report keeps the decks that it was made with.
  - The app calls `reset()` when the account changes, so nobody sees or saves the decks of somebody else. An improvement goes away when its saved deck changes.
  - Improving never changes a saved deck. The result is saved as a new one, through the `saveDeck` callback of the app.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
