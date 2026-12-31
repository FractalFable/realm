# packages/realm_web_worker

- **Purpose**: Runs a Dart program beside an app, so that the app can draw meanwhile: in an isolate, or in a web worker in a browser, which has no isolates. Flutter compiles only the app itself, so this package also compiles the program for the worker while Flutter builds.
- **Allowed deps**: `web`.
- **Public API**:
  - `lib/background.dart` for the app: `openBackground` starts a `BackgroundProgram` and gives a `BackgroundThread`. `ask` returns the answers to one question as a stream, in the order of the questions. Use it for any long work in a client, instead of `Isolate` or `Worker`.
  - `lib/worker.dart` for the `main` of the worker: `runAsWorker` with the same program.
  - `bin/realm_web_worker.dart`, an asset transformer. A package lists a `.js` file as an asset, with `package: realm_web_worker` and `--entry=package:<package>/<file>.dart` under `transformers`. The built app then has the compiled program in place of that file ([example](../corsair_meta/pubspec.yaml)).
- **Commands**: `./scripts/check.sh --quiet packages/realm_web_worker`.
- **Invariants**:
  - A lost thread (did not start, broke, silent for `patience`, not there within `startWithin`, closed) fails every open and later question with `BackgroundLost`, and one question that goes wrong fails alone with a `StateError`. The caller does the work of a lost one itself, or asks another one.
  - Everything between the two sides is text with JSON in it. What the program starts with goes in pieces, with pauses between them.
  - The file with the program can't import `background.dart`, because on the web that needs `dart:ui_web`, the only part of Flutter here (`platform_web.dart`: it knows where the assets are).
  - It runs on the computer that builds, in every `flutter run`, `flutter build`, and `flutter test` of an app with such an asset, also on Windows.
  - It writes `<output>.d`, so that Flutter compiles again when any file of the program changes.
  - The program can't import Flutter or `dart:ui`. The file must be served from the app's own origin and as JavaScript, so its name ends in `.js`.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
