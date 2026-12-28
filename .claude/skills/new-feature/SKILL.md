---
name: new-feature
description: "Builds a user-facing feature in any Realm app, from DTOs to a working screen, as two or three PRs. Use when asked to add a feature, screen, or flow to Tavern, Grimoire, or a new app, or to port one from the plan."
---

# New feature

## 1. Plan the PRs first

Write down what the user will be able to do, then plan two or three PRs, each under 1,200 lines plus tests and complete in itself:

1. **Server side**, in one PR: DTOs and `Endpoint`s in `packages/<app>_protocol`, the database if data must persist (the `db-change` skill), and the server (the `new-endpoint` skill)
2. **Client**, one PR per app: `packages/<app>_<feature>`, its route in the app, and its flow

Build in that order, with a commit per step. Split further only if a PR would be too big.

If a shared piece is missing (for example `realm_client`), build it as its own PR first. Don't hide a stand-in for it inside the feature. Read only these parts of `docs/ARCHITECTURE.md`: §4 for allowed dependencies, §7 for state and routing, and for Tavern, §12.

If it moves, records, or reports money, load the `money-change` skill now, not after the review.

List the existing features that this one meets: those that change the same data, share its screen, or use the same switch. For each, note what has to stay true. Section 3 tests that.

## 2. Client package

```bash
./scripts/new_package.py <app>_<feature> "<one-line purpose>" --flutter --deps <app>_protocol
flutter pub get
```

| Path in `lib/src/` | Holds | Rules |
| :--- | :--- | :--- |
| `repositories/` | An interface, its real implementation, and a hand-written `Fake<Name>Repository` for tests and previews | The only place that does IO. Returns `Result`; expected failures never throw |
| `cubit/` | One Cubit per screen | Sealed states (`Initial` if needed, `Loading`, `Ready`, `Failure`), no nullable flags. After each `await`, check `isClosed` and drop stale results |
| `ui/` | Widgets | Built from `realm_ui`, never Material: colors from `context.colors`, text from `context.texts`. Each control gets a `ValueKey` and `Semantics(identifier: ...)` with the same name. Design loading, empty, and error states too |

Rows of a list that can change need `key: ValueKey(<id>)` on the row widget itself, or an open menu acts on another row. A dialog with a form gets `barrierDismissible: false`, or a stray tap loses what was typed. A refusal (401 or 403) is reported to the app also after the Cubit has closed.

Most first reviews that failed here failed on one of these. Settle them while you write the Cubit, not after:

- **Answers come late, twice, out of order, or never.** One fetch runs at a time. An answer is dropped if it belongs to an earlier table, account, or request, and a final state cancels timers and requests in flight. A request without an answer may still have arrived, so ask the server before you say that it failed.
- **Test each late answer.** Hold it back with a `Completer`, change something meanwhile (a second item, a cancel, a sign-out), and check what the screen says while it waits. Then let it in, once as a success and once as a failure: it undoes nothing. A retry first checks that its news is still true.
- **What waits on the device can get lost.** Work done offline or before the sign-in leaves the device only once the server has accepted it, and comes back if it is refused. Send steps ("+1") with a request ID, not new totals. Test a refusal, a lost answer, two devices, and an app that started offline.
- **Two people edit the same thing.** A save sends what it saw before, and the loser is told.
- **Off means nothing new.** A venue can turn an optional feature off at any time, also while a screen is open. What has begun stays visible in every app and can be finished or cancelled, and personal data is still deleted on time.
- **"Failed", "empty", and "not set" are three states**, each with its own text. A refusal while busy says so.
- **The input rule is the server's own function**, so the form never accepts what the server refuses.
- **Errors appear where the person is looking**, also at the end of a long form and for a screen reader.

Export only the screen, Cubit, and repository types. Features never import each other. The app wires the providers and the route, and holds no logic. Start loading with `unawaited(cubit.load())`; a cascade (`..load()`) fails the `discarded_futures` lint.

`packages/grimoire_notes` shows the package shape, but keep files smaller than its screen.

## 3. Prove it

- Cubit tests with `bloc_test` and the fake: every state change, including failure and retry (first time in a package: `dart pub -C packages/<name> add dev:bloc_test`)
- Widget test: light and dark, 2 branding seeds, phone and desktop sizes, a small phone (320 wide) and one held sideways with double text size in the longest language, the four accessibility guidelines, and `controlsOutOfReach` at each phone size (`docs/TESTING_AND_DEBUGGING.md` §2)
- The `preview` skill: drive the main flow in the real app and look at the screenshot. Then open the new screen with `--all` and look at `small`, `sideways`, and `large` too: can you reach everything, and does it pass "Judge a screen like its user"? `--all` repeats every step at each size, so stop before the step that saves something
- **Together with the others**: turn every feature on, and use this one next to those you listed in section 1. For Tavern, extend `scripts/run_order_e2e.mjs` where they meet. Load the page again halfway, and don't let the script repeat a step that a user would not
- A flow in `apps/<app>/flows.json`, so CI repeats that proof on every PR

Then deliver as in `docs/AI_EFFICIENCY.md` §2 and §5, and finish the piece with §4, "What went wrong".
