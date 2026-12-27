# packages/corsair_learning

- **Purpose**: Learning path for new players of Corsair: one idea, a few new cards, and one match per step
- **Allowed deps**: `corsair_core`, `flutter_bloc`, `meta`, `realm_client`, `realm_ui`.
- **Public API**: `lib/corsair_learning.dart` (`LearningScreen`, `LearningCubit`, `LearningState`, `LearningStore`).
- **Commands**: `./scripts/check.sh --quiet packages/corsair_learning`.
- **Invariants**: The steps, decks, and opponents come from `corsair_core` (`LearningPlan`, `LearningCourse`); this package only explains and shows them. Every `LearningIdea` has a text in `learning_texts.dart` for somebody who has never played, true to what the engine does. A result counts once, and progress is read again from the device before each change, because another tab can have changed it. The app draws the cards (`cardBuilder`) and plays the matches (`onPlay`, then `LearningCubit.matchEnded`).
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
