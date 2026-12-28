# Testing, Previews & Runtime Debugging

Runbook for **Flutter 3.50+ / Dart 3.14+** verification, Widget Previews, live UI driving, and VM Service debugging.
*(Token tip: Read Sections 1–2 for standard unit/widget work; read Sections 3–5 only when attaching to a live app, preview server, or scaffolding `apps/<app>/`.)*

## 1. Verification Pyramid & Deterministic Gate

Run from the narrowest check upward, then run [`../scripts/check.sh`](../scripts/check.sh) before `critic`:

| Layer | Scope | Command / Tool | Required Checks |
| :--- | :--- | :--- | :--- |
| **1. Unit** | Pure Dart (`packages/realm_core`) | `./scripts/check.sh --quiet packages/realm_core` | Logic, serialization, endpoint/config resolution |
| **2. Widget** | Flutter UI (`packages/realm_ui`, `apps/*`) | `./scripts/check.sh --quiet packages/realm_ui` | Both **light + dark** `Brightness` and `>= 2` `VenueBranding` seeds |
| **3. Preview** | Isolated UI states (no emulator/backend) | `(cd packages/realm_ui && flutter widget-preview start)` + screenshot review | `@Preview` / `@MultiPreview` with `Example Venue` & explicit `Size` (no `dart:io`/`dart:ffi`) |
| **4. Golden** | Visual regression *(when configured)* | `alchemist` + `flutter_test_config.dart` | Inspect every diff in `failures/*.png` with the Read tool before `--update-goldens` |
| **5. Runtime** | Web apps (`apps/*`) | `node scripts/preview_app.mjs <app>` ([`preview`](../.claude/skills/preview/SKILL.md) skill) | Real browser: drives controls by `Semantics` identifier, fails on any console error, saves screenshots |
| **6. Repo Gate** | Changed packages + dependents | `./scripts/check.sh --quiet --changed` (CI runs everything) | Format, `dart analyze`, hygiene, and tests |

## 2. Testability & Accessibility Contract (Every Widget/Screen)

1. **Test keys**: Add stable `ValueKey('...')` on interactive controls and landmarks (`WidgetTester`, `flutter_driver`, Patrol).
2. **Semantics**: Wrap icon-only buttons and custom controls in `Semantics(identifier: '...', label: '...')` (screen readers, Maestro, a11y guideline tests).
3. **A11y audit**: In widget tests, assert `meetsGuideline(textContrastGuideline)`, `androidTapTargetGuideline`, `iOSTapTargetGuideline`, and `labeledTapTargetGuideline` for new widgets/screens.
4. **Nothing out of reach**: At each real phone size, assert `expect(await controlsOutOfReach(tester.pumpAndSettle), isEmpty)` from `package:realm_ui/testing.dart`. It names each button, text field, and slider of `realm_ui` that is cut off or covered; check a bare `GestureDetector` yourself. A page thousands of pixels high hides this mistake, so don't use one here. `loadRealmFonts` loads our letters, because those of tests are about twice as wide. Put a list between a header and a button into a `RealmBarsAndBody`, not into an `Expanded`: it scrolls as a whole where large text leaves no room.
5. **Text keeps its size**: A `FittedBox` hides text that does not fit: no overflow and no ellipsis, only tiny letters. Where text can get longer, test the longest one at phone size with `loadRealmFonts`: `didExceedMaxLines` is false, and the height on the screen (`tester.getRect`) is that of its `RenderParagraph`. Example: `choice_title_test.dart` in `corsair_table`.
6. **White-label & endpoint neutrality**: Never hardcode venue brands, fixed colors, or `http(s)://` URLs in `lib/`; use `context.colors` of `realm_ui` / `VenueBranding` and `ClientEndpointConfig` ([Config, Branding & BYOK Secrets](CONFIG_AND_SECRETS.md)).

## 3. Live App Inspection & UI Driving (`dart mcp-server`)

1. **Connect**: Prefer DTD (`dtd` → `listDtdUris` → `connect` → `listConnectedApps`); fallback to `vm_service` → `connect`.
2. **Launch/Attach**: Use `flutter_app_lifecycle` MCP tools (`list_devices`, `launch_app`, `list_running_apps`, `get_app_logs`, `stop_app`) when enabled, or start `flutter run` as a background daemon.
3. **Inspect before acting**: Call `widget_inspector` → `get_widget_tree(summaryOnly: true)`—never guess widget keys or tree layout.
4. **Drive UI** *(requires `enableFlutterDriverExtension()`)*: Use `flutter_driver_command` (`tap`, `enter_text`, `scroll`, `scrollIntoView`, `waitFor`, `waitForAbsent`, `get_diagnostics_tree`, `screenshot`). *Opt-in alternative*: `marionette_mcp` (`get_interactive_elements`, `take_screenshots`, `get_logs`).
5. **Fix loop**: `get_runtime_errors` → edit → `hot_reload` (or `hot_restart` for `initState`/static/provider changes) → re-verify.

## 4. VM Service Debugger & `ext.realm.*` Extensions

- **VM Service RPC (`vm_service`)**: Works on live `flutter run` or paused tests (`dart test --pause-isolates-on-start` / `flutter test --start-paused`). Connect → `callMethod("getVM")` → use `getIsolate`, `addBreakpointWithScriptUri`, `resume`, `getStack`, and `evaluate` / `evaluateInFrame`. (IDE workflows can also use `dart debug_adapter` / `flutter debug-adapter`.)
- **Realm Debug Extensions (`dart:developer`)**: In `apps/*`, register `ext.realm.getState` guarded by `kDebugMode` to return JSON with active route, `VenueBranding` summary (`Example Venue`, `HostingMode`), and non-secret UI state. **Never** include BYOK keys, tokens, or PII in service extension payloads. Discover via `listRegisteredServices` and call with `callMethod("ext.realm.getState", ...)`.

## 5. New Flutter App Checklist (`apps/<app>/`)

- [ ] `web/index.html` (copy a sibling app's, change the title) and `flows.json`. An app that has `realm_a2ui` also needs `flutter: uses-material-design: true` in `pubspec.yaml`, or the icons of generated UI are empty boxes. Hygiene checks all of it.
- [ ] `flows.json` with at least one flow, so CI runs the app (format in [`run_flows.mjs`](../scripts/run_flows.mjs))
- [ ] `lib/main_test.dart` (or `kDebugMode`-guarded `enableFlutterDriverExtension()`) + `integration_test` in `dev_dependencies`.
- [ ] `kDebugMode`-only `ext.realm.getState` service extension (zero secrets/PII).
- [ ] `ValueKey('...')` and `Semantics(identifier: '...', label: '...')` on interactive elements.
- [ ] `apps/<app>/AGENTS.md` with launch commands, target devices, and `--dart-define-from-file=venue.json` (`example.com`).
