# packages/tavern_checklists

- **Purpose**: What the staff of a Tavern venue have to do again and again, and what is done.
- **Allowed deps**: `flutter_bloc`, `intl`, `material_ui`, `realm_client`, `realm_protocol`, `tavern_core`, `tavern_protocol`.
- **Public API**: `lib/tavern_checklists.dart` (`ChecklistsScreen`, `ChecklistsCubit`, `ChecklistsState`, `CurrentRound`, `ChecklistDayCubit`, `PastRound`, `ChecklistRepository`, `ApiChecklistRepository`, `FakeChecklistRepository`).
- **Commands**: `./scripts/check.sh --quiet packages/tavern_checklists`.
- **Invariants**: This device's clock says what is due, because the server does not know the venue's time zone; a round that had ended when its checklist was last changed is never late, and of a round that began before that, the history only shows what was done; if the server cannot be reached, the last answer stays and says that it may be out of date; every text exists in English and Slovenian.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
