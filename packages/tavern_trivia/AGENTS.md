# packages/tavern_trivia

- **Purpose**: The pub quiz of a Tavern venue, for guests who play as a table.
- **Allowed deps**: `flutter_bloc`, `material_ui`, `meta`, `realm_client`, `realm_protocol`, `tavern_core`, `tavern_protocol` (tests also `realm_core`, `realm_ui`).
- **Public API**: `lib/tavern_trivia.dart` (`TriviaCubit`, `TriviaState`, `TriviaProblem`, `TriviaRepository`, `ApiTriviaRepository`, `FakeTriviaRepository`).
- **Commands**: `./scripts/check.sh --quiet packages/tavern_trivia`.
- **Invariants**: the app asks every second only while the guest plays; a slow answer of the server never undoes a newer one; the server decides what counts and what guests may know, and how much time is left, because clocks of phones can be wrong.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
