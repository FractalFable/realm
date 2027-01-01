# packages/realm_patch_notes

- **Purpose**: What is new in each version of an app, for its players, and a name for that version. App-neutral.
- **Allowed deps**: none. `lib/` also runs in the app, so no `dart:io` there.
- **Public API**: `PatchNotes` (`days`, `version`), and `bin/realm_patch_notes.dart`, an asset transformer: an app lists a file as an asset, with `package: realm_patch_notes` and `--folder=<folder of the notes>` ([example](../../apps/corsair/pubspec.yaml)). The built app then has all notes as JSON in place of that file.
- **Commands**: `./scripts/check.sh --quiet packages/realm_patch_notes`.
- **A note** is a file `<day>_<topic>.txt`, such as `2027-01-31_dice.txt`, one for each PR, so that PRs do not collide. Each line is `New: ...`, `Better: ...`, or `Fixed: ...`, in the words of a player.
- **Versions**: the newest day, and from its second file on their number: `2027.1.31`, `2027.1.31.2`. So a version follows from the files alone, without Git or a step to release it. Two builds share one if no note was added between them, or only one for a day before the newest; the commit tells them apart.
- **Invariant**: a note that cannot be read stops the build, and so the tests of the PR that adds it.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
