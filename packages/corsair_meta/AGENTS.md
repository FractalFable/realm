# packages/corsair_meta

- **Purpose**: Meta simulator screen for Corsair: decks play each other for matchup statistics, and improve themselves for the meta.
- **Allowed deps**: `corsair_core`, `flutter_bloc`, `meta`, `realm_ui`, `realm_web_worker`, `web`.
- **Public API**: `lib/corsair_meta.dart` (`MetaScreen`, `MetaCubit`, `MetaState`, `MetaCandidate`, `MetaEffort`, `MetaPlayers`, `DeckImprovement`).
- **Commands**: `./scripts/check.sh --quiet packages/corsair_meta`.
- **Invariants**:
  - The simulation itself is in `corsair_core`; this package only chooses, paces, and shows it.
  - Matches run in web workers, or in isolates outside a browser, one for each core but one. If none of them works, they run on the UI thread in small pieces. Every run opens its own `PairPlayer`. A start or stop closes it, which ends the workers at once, and the older run then ends without emitting.
  - `src/players/match_worker.dart` is a program of its own, so it can't import Flutter. `assets/match_worker.js` only holds its place until the build.
  - `MetaPlayers.strong` plays better, but its win rates are not closer to those of people. The screen shows `CardPackManifest.results` beside them for that reason.
  - While something runs, the decks and settings can't change. A report keeps the decks that it was made with.
  - The app calls `reset()` when the account changes, so nobody sees or saves the decks of somebody else. An improvement goes away when its saved deck changes.
  - Improving never changes a saved deck. The result is saved as a new one, through the `saveDeck` callback of the app.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
