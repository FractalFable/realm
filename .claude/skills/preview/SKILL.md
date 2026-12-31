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
node scripts/preview_app.mjs <app> --no-build --edges          # phone with round corners and a bar at the bottom; fails if a control is under them (needs viewport-fit=cover)
node scripts/preview_app.mjs <app> --no-build --large           # only full HD, 1920x1080, light + dark
```

- `<app>` is a folder in `apps/` with `web/index.html`. A build takes about 30 seconds. Drop `--no-build` after any Dart change, or you will test the old code.
- `--tap` and `--type` find controls by their `Semantics(identifier: ...)`. If a control is missing from `--list`, add the identifier to the widget instead of clicking coordinates. `--scroll <id>=-2` turns the mouse wheel over one, two notches up. `--pick <id>=<path>` taps one that asks for a file or a folder, and gives it that.
- A tap waits until the button can be used, and is never repeated. `--expect` only what stays: a line that scrolls out of a list, or a message that goes away, makes CI fail at random on a busy machine.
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

**A question of taste** (the shape, color, motion, or place of something that is seen all the time): draw two or three clearly different versions on the real screen, and let the owner choose before you finish one. On 28 December, an arrow and a button that were built without this took four rounds each, and those with pictures first took one or two.

**On Corsair's table**, look at the change in a busy match, not only in its first turns: a full row of Characters, 10 cards in hand, cards with upgrades and with custom frames. A match between two bots gets there by itself (`--tap corsair_mode_watch_button --tap corsair_watch_setup_start_button`). Then look at each other place that shows the same thing: the hand, the field, the trash, Life, the large card, a replay, and a watched match.

## Flows that CI repeats

`apps/<app>/flows.json` lists the main flows with the same options. CI runs them for affected apps and blocks the merge if one fails. Add one flow per user-facing feature: the path a user takes, with `--expect` or `--absent` on the result. Both are checked only once, after the last step, so end the flow while the result is still on the screen, and run a new flow before you ship it. Run them with `node scripts/run_flows.mjs <app>`, which starts the server too. These flows have no database. `node scripts/run_order_e2e.mjs` has one, and goes from a new venue to a guest's order on the staff's board: extend it when you change that path.

## Servers

```bash
PORT=8099 timeout 60 dart run apps/<app>_server/bin/<app>_server.dart &
curl -sf --retry 20 --retry-connrefused --retry-delay 1 localhost:8099/health
```

Then `curl` the changed endpoint, and check the status code and body for one success and one failure case. Stop the server when done.

## Report

In the PR's **Verification Evidence**, give the exact command, its last line, and what the screenshot shows.
