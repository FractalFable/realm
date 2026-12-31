# packages/corsair_meta

- **Purpose**: Meta simulator screen for Corsair: decks play each other for matchup statistics, and improve themselves for the meta. The deck helper finds better cards for one deck and keeps its idea.
- **Allowed deps**: `corsair_art`, `corsair_core`, `flutter_bloc`, `meta`, `realm_ui`, `realm_web_worker`.
- **Public API**: `lib/corsair_meta.dart`.
- **Commands**: `./scripts/check.sh --quiet packages/corsair_meta`.
- **Invariants**:
  - The simulation itself is in `corsair_core`; this package only chooses, paces, and shows it.
  - Matches run on threads of `realm_web_worker`, one for each core but one. If none of them works, they run on the UI thread in small pieces. Every run opens its own `PairPlayer`. A start or stop closes it, which ends the workers at once, and the older run then ends without emitting.
  - `src/players/match_worker.dart` runs `playPairs` in a browser, so that can't import Flutter. `assets/match_worker.js` only holds its place until the build.
  - `MetaPlayers.strong` plays better, but its win rates are not closer to those of people. The details of a matchup show `CardPackManifest.results` for that reason, but the table doesn't: the owner found it hard to read.
  - `MetaScreen` is short on purpose: where there is room, runs are on the left, and decks and results on the right. Lists go into a `MetaGrid`.
  - While something runs, the decks and settings can't change. A report keeps the decks that it was made with.
  - The app calls `reset()` when the account changes, so nobody sees or saves the decks of somebody else. An improvement goes away when its saved deck changes.
  - Improving never changes a saved deck. The result is saved as a new one, through the `saveDeck` callback of the app.
  - `PacedRun` drives the runs of both cubits: it opens and closes the players, and passes on news a few times per second.
  - The app tells the helper what the player owns with `setOwned`, because this package can't import `corsair_lists`. `reset()` forgets it.
  - The deck helper always uses the best bot. Don't show its win rates as a forecast: `trustText` says how far they were off where real results are known.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
