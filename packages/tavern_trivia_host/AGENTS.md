# packages/tavern_trivia_host

- **Purpose**: Hosting a pub quiz and writing its questions, for Tavern staff.
- **Allowed deps**: `flutter_bloc`, `material_ui`, `meta`, `realm_client`, `realm_protocol`, `realm_ui`, `tavern_core`, `tavern_protocol`, `tavern_texts` (tests also `realm_core`).
- **Public API**: `lib/tavern_trivia_host.dart` (`TriviaHostScreen`, `TriviaQuestionsCubit`, `TriviaHostCubit`, `TriviaQuestionRepository`, `ApiTriviaQuestionRepository`, `FakeTriviaQuestionRepository`, `TriviaHostRepository`, `ApiTriviaHostRepository`, `FakeTriviaHostRepository`).
- **Commands**: `./scripts/check.sh --quiet packages/tavern_trivia_host`.
- **Invariants**: The server decides who may do what; several people can host one quiz, so every step says from what the host sees it goes on, and the state always comes from the server; a question and its answers exist in the same languages; a form stays open until the server has saved it, or no longer accepts the person; the forms show the languages that `tavern_texts` says, and offer the rest; every text of the app exists in English and Slovenian.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
