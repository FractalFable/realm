# packages/tavern_trivia

- **Purpose**: The pub quiz of a Tavern venue, for guests who play as a table.
- **Allowed deps**: `flutter_bloc`, `material_ui`, `meta`, `realm_client`, `realm_protocol`, `realm_ui`, `tavern_core`, `tavern_protocol` (tests also `realm_core`).
- **Public API**: `lib/tavern_trivia.dart` (`TriviaButton`, `TriviaPage`, `TriviaBoard`, `TriviaCubit`, `TriviaState`, `TriviaProblem`, `TriviaRepository`, `ApiTriviaRepository`, `FakeTriviaRepository`).
- **Commands**: `./scripts/check.sh --quiet packages/tavern_trivia`.
- **Invariants**: The button takes no space while there is no quiz; the app asks every second only while the quiz is open on the screen; a slow answer of the server never undoes a newer one; the server decides what counts and what guests may know, and how much time is left, because clocks of phones can be wrong; every text exists in English and Slovenian.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
