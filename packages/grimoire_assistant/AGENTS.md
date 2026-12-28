# packages/grimoire_assistant

- **Purpose**: Answers to questions from somebody's own Grimoire notes, with their own key or a model on their own device.
- **Allowed deps**: `flutter_bloc`, `grimoire_core`, `http`, `meta`, `realm_llm`, `realm_protocol`, `realm_ui`.
- **Public API**: `lib/grimoire_assistant.dart`.
- **Commands**: `./scripts/check.sh --quiet packages/grimoire_assistant`.
- **Invariants**: A question, a note, and the key go straight to the service that the person chose, never to Grimoire's server. A note with `excludeFromCloudAi` goes nowhere unless `AiChoice.trustTier` is `strictLocal`; look at the notes again after each wait, because one may be closed meanwhile; an earlier answer from such a note stays here too. If no note fits, none is sent. The conversation is never stored, and ends with a new choice of model. A key is never shown again, and never used for another address.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
