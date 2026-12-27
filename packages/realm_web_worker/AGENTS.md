# packages/realm_web_worker

- **Purpose**: Compiles Dart programs for web workers while Flutter builds an app, because isolates don't exist on the web and Flutter compiles only the app itself.
- **Allowed deps**: none.
- **Public API**: `bin/realm_web_worker.dart`, an asset transformer. A package lists a `.js` file as an asset, with `package: realm_web_worker` and `--entry=package:<package>/<file>.dart` under `transformers`. The built app then has the compiled program in place of that file ([example](../corsair_meta/pubspec.yaml)).
- **Commands**: `./scripts/check.sh --quiet packages/realm_web_worker`.
- **Invariants**:
  - It runs on the computer that builds, in every `flutter run`, `flutter build`, and `flutter test` of an app with such an asset, also on Windows.
  - It writes `<output>.d`, so that Flutter compiles again when any file of the program changes.
  - The program can't import Flutter or `dart:ui`. The file must be served from the app's own origin and as JavaScript, so its name ends in `.js`.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
