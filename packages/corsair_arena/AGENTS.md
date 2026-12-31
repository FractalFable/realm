# packages/corsair_arena

- **Purpose**: Arena: a player drafts a deck and improves it from match to match, against bots or against people.
- **Allowed deps**: `corsair_art`, `corsair_core`, `corsair_protocol`, `flutter_bloc`, `meta`, `realm_client`, `realm_protocol`, `realm_ui`.
- **Public API**: `lib/corsair_arena.dart`.
- **Commands**: `./scripts/check.sh --quiet packages/corsair_arena`.
- **Invariants**:
  - The rules are in `corsair_core` (`ArenaEngine`). Screens only ask it what is possible and pass its steps to `ArenaGame.take`, which is the `ArenaCubit` against bots and the `OnlineArenaCubit` against people.
  - An answer to an offer counts only for the offer that the player saw (`steps`), and new offers take no tap while they appear, so a double tap takes one card.
  - If another tab has changed the kept run, a step only shows that. A match counts once, and even after the player has left.
  - The app draws the cards (`cardBuilder`), plays the matches (`onPlay`), and saves decks (`onSaveDeck`).
  - Against people, the server has the run and does the steps, and the app never learns the seed. An answer of the server is the whole state, so requests go one after another, and answers from before another account signed in are dropped.
  - `OnlineArenaCubit` belongs to the app, not to a page: it asks again for an opponent while the player looks at something else, and opens a found match once.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
