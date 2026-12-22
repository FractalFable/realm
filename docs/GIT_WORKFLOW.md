# Git Workflow & Branching

## Branches
- **`develop`**: Main/default development branch. All day-to-day feature work and PRs target `develop`.
- **`staging`** *(planned)*: Pre-production environment branch promoted from `develop`.
- **`production`** *(planned)*: Live release branch promoted from `staging`.

## Rules for Agents
- Default to `develop` as the base/target branch (do not assume `main` or `master`).
- Never push directly to `develop`, `staging`, or `production`; all changes land via pull requests.
- Never force-push, rewrite shared history, or merge into `staging`/`production` unless explicitly instructed.

## Feature Completion: CI-Gated Auto-Merge

Agents own the delivery loop ([AI Efficiency & Autonomy](AI_EFFICIENCY.md) §5). Do not ask the operator for permission to merge Tier 1–3 work.

1. **Branch**: `<type>/<short-slug>` from an up-to-date `develop` (`feat/`, `fix/`, `docs/`, `chore/`, `refactor/`, `test/`).
2. **Verify**: `./scripts/changes.py` for the tier and size, `./scripts/check.sh --quiet --changed` passes, then `critic` returns `PASS` where its tier requires it ([Code Review Policy](REVIEW_POLICY.md)).
3. **Ship**: commit, write the PR body (summary, **Verification Evidence**, and the `Critic:` / `Lesson:` lines) to a file, then:
   ```bash
   ./scripts/ship.py --title "<type>: <summary>" --body /tmp/pr.md
   ```
   [`ship.py`](../scripts/ship.py) rebases on `develop`, runs `check.sh` and the PR gate, pushes, opens or updates the PR, and enables CI-gated auto-merge for Tier 1–3 only. For a stack of PRs, or a session that may push to only one branch (`--branch`), see its header.
4. **Report** the PR URL; fix and push again if CI fails (counts toward the 2-attempt circuit breaker).

### One-time repository setup (operator)
CI-gated auto-merge needs, under GitHub **Settings**: *General → Allow auto-merge*, and a branch protection rule (or ruleset) on `develop` requiring the `check` status check from [`.github/workflows/check.yml`](../.github/workflows/check.yml). Without the required check, `--auto` either fails or merges immediately with no CI gate.

Changes to the agents' own rules need the owner ([Review Policy](REVIEW_POLICY.md)). Three settings turn that on, in this order; until then, `ship.py` leaves such PRs for the owner to merge:
1. *Settings → Environments → New environment* `agent-rules`: tick **Required reviewers**, add yourself, and leave **Prevent self-review** off (agents open PRs under your account).
2. In a public repo, *Settings → Actions → Policies → New policy*: set it to **Active**, target only `.github/workflows/guard.yml`, and under **Restrict events** allow `pull_request_target`. GitHub blocks that trigger by default, and the run then ends as `startup_failure`. `guard` can use it safely because it is read-only and never runs PR code.
3. *Settings → Rules → the `develop` ruleset → Require status checks*: add `guard` next to `check`, with **GitHub Actions** as the source. Do this last: a required `guard` that cannot start blocks every PR.

A PR that touches those files then waits until you open its `guard` run and choose **Review deployments → Approve**.

### Do NOT auto-merge (`ship.py --no-merge`, then report the link)
- `critic` verdict is `NEEDS HUMAN SIGN-OFF` (any **Tier 4** critical/high finding or ambiguity: payments, POS/fiscal, auth, security, BYOK secret storage, production deploys).
- Behavioral prompt/agent changes gated by [Agent Improvement & Evals](AGENT_IMPROVEMENT.md).
- Unresolved product ambiguity, or the operator explicitly asked to review before merging.

### When blocked
- If `gh` is missing or unauthenticated, or branch protection requires a human approval the agent cannot give, **do not work around it** (no direct pushes to `develop`, no admin overrides). Push the branch, report the exact blocker, and tell the operator the one-time fix (e.g., `brew install gh && gh auth login`).
