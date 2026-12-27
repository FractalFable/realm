# packages/realm_build_version

- **Purpose**: Tells an app which commit it was built from, however it was started, so that nobody has to pass it along.
- **Allowed deps**: none.
- **Public API**: `bin/realm_build_version.dart`, an asset transformer. An app lists a file as an asset, with `package: realm_build_version` and a `--path=<file or folder>` for each part of the repository that it is made of ([example](../../apps/corsair/pubspec.yaml)). The built app then has the commit in place of that file.
- **Commands**: `./scripts/check.sh --quiet packages/realm_build_version`.
- **Invariants**:
  - It runs on the computer that builds, in every `flutter run`, `flutter build`, and `flutter test` of such an app, also on Windows. It must never stop a build: without Git, the file is empty.
  - It writes `<output>.d` with the Git history and the files of the app, so that Flutter asks again after a pull or a change. Without it, a later build would keep an old commit.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
