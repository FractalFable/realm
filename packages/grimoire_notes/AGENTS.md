# packages/grimoire_notes

- **Purpose**: Interactive Grimoire note workspace (`GrimoireWorkspaceCubit` + `GrimoireWorkspaceScreen`).
- **Allowed deps**: `flutter`, `flutter_bloc`, `realm_core`, `realm_ui`, `realm_a2ui`, `grimoire_core` (zero `tavern_*`, zero codegen).
- **Public API**: `lib/grimoire_notes.dart`.
- **Commands**: `(cd packages/grimoire_notes && flutter test --reporter=failures-only)` and `./scripts/check.sh --quiet`.
- **Invariants**: Plain Dart 3.14 sealed states; the search shows every note, also those with `excludeFromCloudAi`, because it stays on the device; a note that is closed to cloud AI here stays closed after a clash with another device; `ValueKey` + `Semantics` on controls; zero hardcoded `http(s)://` URLs in `lib/`.
- **No text is lost**: people go on typing while a save, a delete, or a clash is on its way, so look at the text again after every `await`, and keep it until the store has it. Whatever closes the notes (lock, sign out, a new button) asks `mayLeaveNotes` first. Test each change with an answer that comes late, that never comes, and that comes after the screen has closed. After an `await`, take the saved note from `_stored`, never from a variable of before it: in #722 an older copy came back on the screen.
- **Tier**: Tier 3 (`packages/grimoire_notes/lib/src/cubit/**`).
- A menu or dialog changes the note that it was opened for: take `note.id` before you open it and pass it to the Cubit (`_editOpened`), because a conflict or a delete can open another note meanwhile.
