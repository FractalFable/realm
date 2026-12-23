---
name: new-feature
description: "Builds a user-facing feature in any Realm app, from DTOs to a working screen, as small PRs. Use when asked to add a feature, screen, or flow to Tavern, Grimoire, or a new app, or to port one from the plan."
---

# New feature

## 1. Plan the PRs first

Write down what the user will be able to do, then split it so each PR passes on its own and stays under 500 lines plus tests:

1. **Contract**: DTOs and `Endpoint`s in `packages/<app>_protocol`
2. **Database**, only if data must persist: the `db-change` skill
3. **Server**: the `new-endpoint` skill
4. **Client**: `packages/<app>_<feature>` and its route in the app

If a shared piece is missing (for example `realm_client`), build it as its own PR first. Don't hide a stand-in for it inside the feature. Read only these parts of `docs/ARCHITECTURE.md`: §4 for allowed dependencies, §7 for state and routing, and for Tavern, §12.

## 2. Client package

```bash
./scripts/new_package.py <app>_<feature> "<one-line purpose>" --flutter --deps <app>_protocol
flutter pub get
```

| Path in `lib/src/` | Holds | Rules |
| :--- | :--- | :--- |
| `repositories/` | An interface, its real implementation, and a hand-written `Fake<Name>Repository` for tests and previews | The only place that does IO. Returns `Result`; expected failures never throw |
| `cubit/` | One Cubit per screen | Sealed states (`Initial` if needed, `Loading`, `Ready`, `Failure`), no nullable flags. After each `await`, check `isClosed` and drop stale results |
| `ui/` | Widgets | Colors from `Theme.of(context)`. Each control gets a `ValueKey` and `Semantics(identifier: ...)` with the same name. Design loading, empty, and error states too |

Rows of a list that can change need `key: ValueKey(<id>)` on the row widget itself, or an open menu acts on another row. A dialog with a form gets `barrierDismissible: false`, or a stray tap loses what was typed. A refusal (401 or 403) is reported to the app also after the Cubit has closed.

Export only the screen, Cubit, and repository types. Features never import each other. The app wires the providers and the route, and holds no logic. Start loading with `unawaited(cubit.load())`; a cascade (`..load()`) fails the `discarded_futures` lint.

`packages/grimoire_notes` shows the package shape, but keep files smaller than its screen.

## 3. Prove it

- Cubit tests with `bloc_test` and the fake: every state change, including failure and retry (first time in a package: `dart pub -C packages/<name> add dev:bloc_test`)
- Widget test: light and dark, 2 branding seeds, phone and desktop sizes, and the four accessibility guidelines (`docs/TESTING_AND_DEBUGGING.md` §2)
- The `preview` skill: drive the main flow in the real app and look at the screenshot
- A flow in `apps/<app>/flows.json`, so CI repeats that proof on every PR

Then deliver as in `docs/AI_EFFICIENCY.md` §2 and §5.
