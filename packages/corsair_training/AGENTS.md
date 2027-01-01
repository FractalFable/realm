# packages/corsair_training

- **Purpose**: Training for your weak spots in Corsair: which matchups and moves cost a player the most, and the moments to play again.
- **Allowed deps**: `corsair_art`, `corsair_core`, `flutter_bloc`, `meta`, `realm_client`, `realm_ui`.
- **Public API**: `lib/corsair_training.dart`.
- **Commands**: `./scripts/check.sh --quiet packages/corsair_training`.
- **Invariants**: 
  - `MatchReviewer` in `corsair_core` judges the moves; this package only says what they have in common. The app gives the matches (`PlayedMatches`) and the threads (`OpenMoveReviewer`), because features don't import each other.
  - The list and the bar never show what the bot would have done before the player asks for it or has solved the moment.
  - Few matches say little: a habit in fewer than `HabitCost.enough` matches and a matchup that is not `isClear` say so in words.
  - The bot can be wrong, so the texts call its moves ideas, never mistakes of the player.
  - A verdict that comes after the player began again is dropped.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
