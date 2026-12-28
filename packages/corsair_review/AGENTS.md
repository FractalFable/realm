# packages/corsair_review

- **Purpose**: Review of a finished Corsair match: where the chances to win dropped, and what the bot would have played instead.
- **Allowed deps**: `corsair_core`, `flutter_bloc`, `meta`, `realm_ui`, `realm_web_worker`, `web`.
- **Public API**: `lib/corsair_review.dart` (`MatchReviewPanel`, `MatchReviewCubit`, `MatchReviewState`, `ReviewProgress`, `OpenReview`, `ReviewNews`).
- **Commands**: `./scripts/check.sh --quiet packages/corsair_review`.
- **Invariants**:
  - `MatchReviewer` in `corsair_core` judges the moves; this package only shares the work and shows it.
  - It runs in up to 4 web workers, or isolates outside a browser. What a lost one leaves is done on the UI thread, one decision at a time, so a decision can come twice. Nobody listening ends all of them.
  - `src/reviewers/review_worker.dart` is a program of its own, so it can't import Flutter. `assets/review_worker.js` only holds its place until the build.
  - The bot can be wrong, so the texts call its moves ideas, never mistakes of the player.
  - The app gives the panel to `GameTableScreen` (`reviewBuilder`), because features don't import each other.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
