# Working Without Claude Code

For Google Antigravity and every other AI tool that is not Claude Code. The rules are the same for all tools, but only Claude Code loads and runs parts of them by itself. This page says what to do by hand instead.

## 1. What You Have to Load Yourself

[Antigravity reads](https://antigravity.google/docs/rules.md) the root `AGENTS.md` by itself, but none in folders below the one that is open.

| Claude Code does this by itself | You do this |
| :--- | :--- |
| Loads `packages/<name>/AGENTS.md` and `apps/<name>/AGENTS.md` | Read the one of each package before you change it. It has the rules that are easiest to break |
| Offers the skills in [`.claude/skills/`](../.claude/skills/) | When a job in `AGENTS.md` names a skill, read `.claude/skills/<name>/SKILL.md` and follow it |
| Starts the reviewer, [`critic`](../.claude/agents/critic.md) | §4 |
| Formats each Dart file after an edit | `dart format <file>` |
| Checks for real names before a push (cloud sessions) | Once per clone: `git config core.hooksPath .githooks` |
| Starts the Dart MCP server from [`.mcp.json`](../.mcp.json) | Optional: add the same command to your tool's MCP settings |

**Read before any code task**: [AI Efficiency](AI_EFFICIENCY.md) §1–3, and for Corsair [its index](apps/CORSAIR.md), then only the note for your topic.

## 2. What the Owner Expects

- **Show the card number beside each card name** wherever Corsair names a card in text, because many cards share a name ([Naming a Card](apps/CORSAIR.md#naming-a-card)).
- **This repository is public.** Real card names, numbers, and pictures stay out of files, commits, branch names, PR texts, and screenshots. So do addresses, keys, and anything from the private card folder beside this one. Use the built-in cards in tests and examples. Never push with `--no-verify`.
- **Wrong behavior**: find out what the app really does before you say what you will change. Call a number an estimate until you have measured it.
- **For now, Corsair only has to look right and work on Windows and in Chrome.**
- **While a bot trains on this computer, run nothing heavy on it**: no builds, no full tests. Ask the owner if you can't tell. CI can run the tests instead.
- **Small changes to the same part of Corsair go into one PR**, so that they wait for the checks only once.
- **Finished work that can be undone goes in at once.** Wait only if it would disturb something that is running, and say what and until when.
- **Commands for the owner** are for Windows PowerShell: one per line, without `&&`.
- **Report once, when the change can be used**, and say in one line what the owner has to do to get it: nothing, start again, or which command.

**Others work here at the same time.** Before you start, run `git fetch origin`, branch from `origin/develop`, and look at the [open pull requests](https://github.com/FractalFable/realm/pulls). If one changes the same screen or files, tell the owner instead of starting. Training bots, deploying, and releasing are not part of a bug fix or feature: leave them alone.

## 3. Windows

The scripts are made for Linux and macOS, where everything in the other documents works as written. On Windows without WSL, this was tried on 2027-01-02 (the setup, `gh`, and a whole PR below were not yet; correct what turns out different):

| Command, in PowerShell | On Windows |
| :--- | :--- |
| `python scripts/changes.py`, also with `--fingerprint` | Works |
| `python scripts/reserved_names.py --unpushed` | Works |
| The hook from §1, which `git push` runs | Works with Git for Windows if `python3` is a real Python. Otherwise it refuses every push |
| `python scripts/changes.py --packages` | **Wrong: prints nothing and reports no error.** So `check.sh --changed` would pass without testing any package |
| `python scripts/check_hygiene.py` | Reports long files that are allowed. Ignore only those, and only for files that you did not make longer |
| `scripts/ship.py` | Can't start the other scripts or Flutter |

**Setup, once**: Flutter in the version of [`.flutter-version`](../.flutter-version), Git for Windows, and these two. Windows itself has only placeholders for `python` and `python3`, which open the Microsoft Store. Open a new terminal afterwards.

```powershell
winget install 9NQ7512CXL7T -e
py install default
winget install --id GitHub.cli -e
gh auth login
git config core.hooksPath .githooks
```

**Check by hand**, instead of `check.sh`:

```powershell
dart format .
dart analyze --fatal-infos
python scripts/check_hygiene.py
```

Then, in the folder of each package that you changed, and of those that depend on it (they name it in their `pubspec.yaml`), `flutter test --reporter=failures-only`, or `dart test --reporter=failures-only` if its `pubspec.yaml` has no Flutter. If that is too much for this computer now, test only what you changed and say so: CI tests all packages and the scripts, and blocks the merge if one fails. Don't write `check.sh: PASSED` or `CHECK_OK` in the PR or the brief if you did not run it: list the commands that you ran.

**Ship by hand**, instead of `ship.py`, after the review in §4. Write the PR text to a file outside the repository, with what [Git Workflow](GIT_WORKFLOW.md) and [`pr_gate.py`](../scripts/pr_gate.py) ask for.

```powershell
git fetch origin develop
git rebase origin/develop
python scripts/pr_gate.py <file>
python scripts/reserved_names.py --unpushed
git push -u origin HEAD
gh pr create --base develop --title "fix(corsair): <what>" --body-file <file>
gh pr merge --auto --squash
```

Stop at the first command that fails, except in way 3 of §4. The last one merges only after all checks have passed.

**To change a PR that is open already**, commit, and only run `pr_gate.py`, `reserved_names.py`, and `git push`. If the text has changed, `gh pr edit --body-file <file>` comes before the push. Rebase again only if GitHub reports a conflict, and then push this branch of your own with `git push --force-with-lease`, never one of somebody else.

For a new database migration, also look whether an open PR already takes its number, because `ship.py` normally does that.

## 4. The Review

`python scripts/changes.py` says whether the change needs a review, and by which model. Most changes of Corsair do. The PR then needs the line `Critic: PASS (<model>, round <n>) <id>`, and CI refuses it otherwise.

**That line says that a Claude model of this name has read the whole diff in a fresh conversation and passed it.** Write it only if that happened. Gemini or another model does not count, and neither does the conversation that wrote the code. A stronger model than the required one is fine: `haiku`, then `sonnet`, then `opus`.

Commit first, because the reviewer reads commits. Then use the first way that you have:

1. **Antigravity with a Claude model.** Ask the owner to open a new conversation in this folder, choose the required Claude model there (Sonnet where `haiku` is enough), and paste the brief below. Your own subagents don't do: [they can't be set to Claude](https://antigravity.google/docs/subagents.md).
2. **Claude Code on this computer**, if `claude --version` works. `<model>` is the one that `changes.py` names, and `opus` if the PR says `Sensitive lines: Tier 4` or has `Money cases:` other than `none`:

   ```powershell
   claude -p "<brief>" --agent critic --model <model> --allowedTools "Read,Grep,Glob,Bash(git diff:*),Bash(git log:*),Bash(git show:*),Bash(git status:*)"
   ```
3. **Neither**, such as when a usage limit is reached: open the PR without the line. `pr_gate.py` then reports that the review is missing; if it reports nothing else, go on, but leave out `gh pr merge`. Tell the owner that it waits for a review. Claude can do it later from the PR.

The brief:

```text
Read .claude/agents/critic.md and do what it says, as the reviewer. Change nothing.
Base: origin/develop
Goal: <what the change is for, and each thing it promises>
Tier: <from changes.py>
Checks: <commands that you ran, and their results>
Files: <output of git diff --stat origin/develop...HEAD>
```

After a `PASS`, take the id from `python scripts/changes.py --fingerprint`, and write under **Verification Evidence** where the review ran, such as "Review: Claude Opus in a new Antigravity conversation". After a `FAIL`, fix every finding, commit, and get the next round ([Code Review Policy](REVIEW_POLICY.md), rule 4).
