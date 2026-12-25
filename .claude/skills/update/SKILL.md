---
name: update
description: "Checks AI models, the Flutter/Dart SDK, packages, and GitHub Actions for new releases, asks which to apply, then updates, tests, and opens a PR. Use for 'run update agent', 'run updates', 'check for updates', 'anything new to update?', or when the user mentions a new model or SDK release."
---

# Update

The user should only have to say "run update agent" and pick from a list. Never ask what to check: check everything below. Change no pin before they pick.

## 1. Check (read-only)

1. Start from an up-to-date `develop`. Run `flutter pub get`, then `./scripts/check_updates.py`. It covers the Flutter SDK, packages, and GitHub Actions, and prints the recorded model IDs. A `FAILED` group was not checked: check it another way or say so.
2. Look models up online, never from memory, because releases can be hours old. Read `https://platform.claude.com/docs/en/about-claude/models/overview` for current IDs and prices, and `https://code.claude.com/docs/en/model-config` for what the `haiku` / `sonnet` / `opus` aliases resolve to and the minimum Claude Code version.
3. For each `UPDATE` or `MAJOR` package, read the changelog between the two versions (`https://pub.dev/packages/<name>/changelog`; if that copy is stale, read `CHANGELOG.md` in `https://pub.dev/api/archives/<name>-<version>.tar.gz`). Note breaking changes that touch code Realm uses, and security fixes.
4. Trial the updates in a scratch `git worktree`: apply them, run `flutter pub get`, then `./scripts/check.sh --quiet`. For a new Flutter version, download that archive to a temp folder, check its sha256, and put its `bin` first on `PATH` for the trial. If the trial fails, find the item that breaks it and trial the rest without it. GitHub Actions can't be trialled locally: label them "CI will test". Remove the worktree and temp SDK afterwards.

If nothing is new, say so in one line and stop.

## 2. Ask once

Show a short table (`What | Now | New | Risk`) with the trial result, then ask **one** question with the available question tool, recommended option first:

- **Everything**: all items except those that failed the trial
- **Safe updates only**: models, and patch and minor versions with no breaking changes, that did not fail the trial
- **Let me pick**: the user names the items

List `HELD` packages as "waiting on another package", not as choices. Then wait for the answer.

## 3. Apply what they picked

| Item | Files to change together |
| :--- | :--- |
| Models | `docs/MODEL_ROUTING.md` only: IDs and `Last verified` date. Agents use aliases, so their frontmatter stays as is |
| Flutter SDK | `.flutter-version`, plus `FLUTTER_PINNED` and `FLUTTER_SHA256` in `.claude/hooks/session-start.sh` (the script prints the hash). New minor or major: also the `flutter:` / `sdk:` constraints and the versions in `README.md` and `docs/` |
| Packages | `flutter pub upgrade <names>` with only the picked packages (leave the names out only if every package was picked and none failed the trial); add `--major-versions` for `MAJOR`. Fix code the breaking changes touch |
| GitHub Actions | The `uses:` lines in `.github/workflows/` |

Then `grep` `docs/` for the old version numbers and fix statements that are no longer true.

## 4. Verify and deliver

If a package is marked `ADVISORY`, have `security-auditor` check it first. Run `./scripts/check.sh --quiet`, then `critic` on `sonnet` (Tier 3; Tier 4 rules apply if a crypto, auth, or payment package changed), then open one PR as in `docs/GIT_WORKFLOW.md`. The circuit breaker in `docs/AI_EFFICIENCY.md` applies: after 2 failed fixes of a check, or when rule 4 of `docs/REVIEW_POLICY.md` says to stop, stop and report which item failed, and offer a PR without it.
