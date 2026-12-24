# packages/tavern_assistant

- **Purpose**: The assistant that Tavern staff can ask, and that suggests changes to confirm.
- **Allowed deps**: `flutter_bloc`, `material_ui`, `meta`, `realm_client`, `realm_protocol`, `tavern_core`, `tavern_protocol` (tests also `realm_core`, `realm_ui`).
- **Public API**: `lib/tavern_assistant.dart` (`AssistantScreen`, `AssistantCubit`, `AssistantRepository`, `ApiAssistantRepository`, `FakeAssistantRepository`).
- **Commands**: `./scripts/check.sh --quiet packages/tavern_assistant`.
- **Invariants**: Nothing changes before the person confirms it, and what the assistant suggests goes through the usual routes with the person's own rights; a delivery that may have arrived at the server is never offered again, because it would count twice; the server remembers no conversation, so each question brings all of it along, with what became of the suggestions; people are told that it all goes to an outside service; every text exists in English and Slovenian.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
