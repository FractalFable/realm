---
name: preview
description: "Runs a Realm app or server for real, drives it, and takes screenshots. Use to prove a UI or endpoint change works (the runtime proof for Tier 2-4), or when the user asks to run, open, see, or screenshot an app."
---

# Preview

## Flutter apps

```bash
node scripts/preview_app.mjs <app> --list                       # build, screenshot, print identifiers
node scripts/preview_app.mjs <app> --no-build --tap <id> --type <id>=<text> --expect '<text>'
node scripts/preview_app.mjs <app> --no-build --all             # phone + desktop in light + dark, small and sideways phone, full HD in both
node scripts/preview_app.mjs <app> --no-build --large           # only full HD, 1920x1080, light + dark
```

- `<app>` is a folder in `apps/` with `web/index.html`. A build takes about 30 seconds. Drop `--no-build` after any Dart change, or you will test the old code.
- `--tap` and `--type` find controls by their `Semantics(identifier: ...)`. If a control is missing from `--list`, add the identifier to the widget instead of clicking coordinates.
- `PREVIEW_OK` means every step worked with no console errors, exceptions, or layout overflows. It does not judge looks: Read the one or two PNGs in `build/preview/<app>/` that show the change, and check icons, clipping, and contrast. Don't read all of them by default, because images cost tokens.

- `--all` repeats `--tap` and `--type` at each size against the same server, so leave out steps that save something.
- **Corsair with real cards**: `--cards <folder>` serves the cards and pictures of the private card folder, if it is cloned beside this one (`ls ../*/bin/serve.dart`). Use it with `--large` for each change of a Corsair screen, because the built-in cards have no pictures and little text. Never put these screenshots into a PR of this repository.
- If the app needs its server, start it as below and add `--api http://localhost:8099`.

## Judge a screen like its user

The owner plays and works on a full HD screen, so look at `large` too, and answer each question from the picture:

1. Does it use the space, or is there a small island in an empty screen?
2. Can every text be read without leaning in, also the longest one, and in both themes?
3. Is everything that the user needs for the next step visible at a glance, without hovering or opening something?
4. Does anything cover something else?

If an answer is no, fix it before the review. For a new screen or a large redesign, send the owner one picture of the rough layout before you build the details, and go on while you wait.

## Flows that CI repeats

`apps/<app>/flows.json` lists the main flows with the same options. CI runs them for affected apps and blocks the merge if one fails. Add one flow per user-facing feature: the path a user takes, with `--expect` or `--absent` on the result. Run them with `node scripts/run_flows.mjs <app>`, which starts the server too. These flows have no database. `node scripts/run_order_e2e.mjs` has one, and goes from a new venue to a guest's order on the staff's board: extend it when you change that path.

## Servers

```bash
PORT=8099 timeout 60 dart run apps/<app>_server/bin/<app>_server.dart &
curl -sf --retry 20 --retry-connrefused --retry-delay 1 localhost:8099/health
```

Then `curl` the changed endpoint, and check the status code and body for one success and one failure case. Stop the server when done.

## Report

In the PR's **Verification Evidence**, give the exact command, its last line, and what the screenshot shows.
