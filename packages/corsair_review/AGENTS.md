# packages/corsair_review

- **Purpose**: Review of a finished Corsair match: where the chances to win dropped, and what the bot would have played instead. Also runs the threads on which the coach and the bot of a match think.
- **Allowed deps**: `corsair_art`, `corsair_core`, `flutter_bloc`, `meta`, `realm_ui`, `realm_web_worker`.
- **Public API**: `lib/corsair_review.dart`.
- **Commands**: `./scripts/check.sh --quiet packages/corsair_review`.
- **Invariants**:
  - `MatchReviewer` in `corsair_core` judges the moves; this package only shares the work and shows it.
  - It runs on up to 4 threads of `realm_web_worker` (`openReviewThread`). What a lost one leaves is done on the UI thread, one decision at a time, so a decision can come twice. Nobody listening ends all of them.
  - `MatchReviews` keeps its threads for one match after the other. `openReview` ends them with the match.
  - `openCoach` and `openBotThinker` each keep one thread with the cards and the last match, so each `ThreadQuestion` only plays the new actions (`MatchCoach` and `MatchBot` in `corsair_core` think). A lost or silent thread is replaced by `LocalCoach` or `LocalBotThinker`. The answers come in the order of the questions.
  - A page sends the cards to its worker in pieces (`CardCatalog.jsonPieces`) with a timer between them, because all at once stops a phone for about a second.
  - The review, the coach, and the bot share one program, `think`. `review_worker.dart` runs it in a browser, so it can't import Flutter. `assets/review_worker.js` only holds its place until the build.
  - The bot can be wrong, so the texts call its moves ideas, never mistakes of the player.
  - The app gives the panel to `GameTableScreen` (`reviewBuilder`), because features don't import each other.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
