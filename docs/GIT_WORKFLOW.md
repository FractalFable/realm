# Git Workflow & Branching

## Branches
- **`develop`**: Main/default development branch. All day-to-day feature work and PRs target `develop`.
- **`staging`** *(planned)*: Pre-production environment branch promoted from `develop`.
- **`production`** *(planned)*: Live release branch promoted from `staging`.

## Releases

Merging never releases anything, except the [Windows app](#windows-app). The owner starts [`release.yml`](../.github/workflows/release.yml) on GitHub (**Actions → release → Run workflow**) with an app and a version. It builds the images for Intel/AMD and ARM servers, installs and tests them with `scripts/test_deploy*.sh --release` and `scripts/test_install.sh`, and only then uploads them, with a draft release that holds the files for a server and [`install.sh`](../deploy/install.sh) ([`release_bundle.py`](../scripts/release_bundle.py)). Owners run that script to install, to update, and to switch over from a clone. The owner publishes the draft, which adds the tag, such as `tavern-v0.1.0`.

A PR that could break a release (`./scripts/changes.py --releases`) builds and tests it the same way, without the upload, as part of the required `check` ([`release_build.yml`](../.github/workflows/release_build.yml)).

- **Agents never start this workflow, publish a draft, or make an image public** unless the owner asks for that release.
- GitHub makes the first images of an app private. Before the first draft is published, the owner makes both public: their profile or organization → **Packages** → the image → **Package settings → Change visibility**.

### Windows app

The owner asked for one exception: [`windows_app.yml`](../.github/workflows/windows_app.yml) publishes Corsair's Windows app after every merge that can change it, so that players never have to build anything. It adds the version to the prerelease `corsair-windows`, which keeps the last 30, and servers choose from there. Nothing in it is private: no cards, no pictures, no bots.

- **The key**: apps install only what is signed with the repository's secret `CORSAIR_UPDATE_KEY`, 64 random hexadecimal digits. Without it, the workflow does nothing. A fork needs its own. **Never replace or lose it**: apps that people have would refuse every later version, and everybody would have to install by hand once. Never print it.
- **A broken version**: fix it on `develop`. Apps never go back to a lower number, so deleting a version only helps those who do not have it yet.

## Rules for Agents
- Default to `develop` as the base/target branch (do not assume `main` or `master`).
- Never push directly to `develop`, `staging`, or `production`; all changes land via pull requests.
- Never force-push, rewrite shared history, or merge into `staging`/`production` unless explicitly instructed.

## Feature Completion: CI-Gated Auto-Merge

Agents own the delivery loop ([AI Efficiency & Autonomy](AI_EFFICIENCY.md) §5). Do not ask the operator for permission to merge.

1. **Branch**: `<type>/<short-slug>` from an up-to-date `develop` (`feat/`, `fix/`, `docs/`, `chore/`, `refactor/`, `test/`).
2. **Verify**: `./scripts/changes.py` for the tier and size, `./scripts/check.sh --quiet --changed` passes, then `critic` returns `PASS` where its tier requires it ([Code Review Policy](REVIEW_POLICY.md)).
3. **Ship**: commit, write the PR body (summary, **Verification Evidence**, and the lines that [`pr_gate.py`](../scripts/pr_gate.py) reads) to a file, then:
   ```bash
   ./scripts/ship.py --title "<type>: <summary>" --body /tmp/pr.md
   ```
   [`ship.py`](../scripts/ship.py) rebases on `develop`, runs `check.sh` (without the tests, if `check.sh --changed` has passed with the same files) and the PR gate, pushes, opens or updates the PR, and enables CI-gated auto-merge. For a stack of PRs, or a session that may push to only one branch (`--branch`), see its header.
4. **Report** the PR URL; fix and push again if CI fails (max 2 attempts, [AI Efficiency](AI_EFFICIENCY.md) §3).

### Merged is not playable yet

Players get a merged change only after the next update of their server ([Deploying Corsair](../deploy/corsair/README.md#update)): the browser when its page loads again, and the Windows app up to 10 minutes later, because a server hands out no app that is newer than itself. So say "merged" after a merge, and "you can play it" only once the server runs that commit or a later one. Agents update a server only if its owner asked for that, and turn on [updates by itself](../deploy/corsair/README.md#update-by-itself) only then, too.

### One-time repository setup (operator)
CI-gated auto-merge needs, under GitHub **Settings**: *General → Allow auto-merge*, and a branch protection rule (or ruleset) on `develop` requiring the `check` status check from [`.github/workflows/check.yml`](../.github/workflows/check.yml). Without the required check, `--auto` either fails or merges immediately with no CI gate.

The ruleset also requires `guard`, which always passes. To drop it, remove it from the ruleset first, then delete `.github/workflows/guard.yml`.

### Do NOT auto-merge (`ship.py --no-merge`, then report the link)
- The owner asked to review this one before merging.
- A product question is open that the owner has to answer.

### When blocked
- If `gh` is missing or unauthenticated, or branch protection requires an approval the agent cannot give, **do not work around it** (no direct pushes to `develop`, no admin overrides). Push the branch, report the exact blocker, and tell the operator the one-time fix (e.g., `brew install gh && gh auth login`).
