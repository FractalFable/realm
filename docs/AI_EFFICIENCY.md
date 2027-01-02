# AI Efficiency & Autonomy

Autonomous execution, verification, and self-improvement protocol. Goal: nothing merges unverified, while LLM tokens go only where risk justifies them. Deterministic checks cost 0 tokens, so they always run first.

## 1. Classify Before Acting

Estimate the tier before you start, and plan each PR as one usable step under 1,200 lines (§5). Once there is a diff, run `./scripts/changes.py`: it prints the tier, `critic` model, merge rule, and size ([Code Review Policy](REVIEW_POLICY.md); content overrides path; highest file tier wins).

| Tier | Examples | Deterministic gate | Runtime proof | `critic` | Merge |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **1** Low | Docs, styles, small single-file edits | Yes | Skip | Skip | Auto (CI-gated) |
| **2** Standard | UI widgets, theming, standard fixes | Yes | Affected flow | `haiku`, only if `>= 3` files | Auto (CI-gated) |
| **3** High | `realm_core` domain, shared DTOs, deps, agent config | Yes | Affected flow | `sonnet`, always | Auto (CI-gated) |
| **4** Critical | Payments/fiscal, auth, E2EE/key derivation, BYOK storage, DB migrations, prod deploy | Yes | Full | `opus`, always | Auto (CI-gated) |

## 2. Execution & Verification Loop

Work on a branch from `develop` (see [Git Workflow](GIT_WORKFLOW.md)); never commit to `develop` directly.

1. **Reproduce first (bugs only)**: Write a failing test before editing source and note the exact failure output. Keep it as a permanent regression test.
2. **Minimal changes**: Targeted edits, not full-file rewrites. Never weaken or delete test assertions to get green.
3. **Deterministic gate (hard gate)**: `./scripts/check.sh --quiet --changed` (format, `dart analyze --fatal-infos`, hygiene, and tests of changed packages plus their dependents). While iterating, pass one package path instead. CI runs every test, so a full local run is not needed. Run it once, after the last edit: `ship.py` does not repeat its tests while the files stay the same, and committing keeps them the same. One summary line on pass, full errors on failure. Nothing below runs until it exits `0`. When touching entrypoints, also run the app's build command (e.g. `flutter build web`) and require exit `0`.
4. **Runtime proof (Tier 2–4)**: Prove the affected flow actually works, then stop background processes:
   - **Packages**: widget/unit tests in `check.sh` are the proof (light + dark, `>= 2` `VenueBranding` seeds).
   - **App flows**: CI runs `apps/<app>/flows.json` for every affected app in Chrome against its real server ([`run_flows.mjs`](../scripts/run_flows.mjs)) and blocks the merge on failure. The path from a table's QR code to the staff's board runs with a real database for every Tavern app change ([`run_order_e2e.mjs`](../scripts/run_order_e2e.mjs)), and two players of Corsair who meet, lose their connections, and play again for every Corsair change ([`run_online_e2e.mjs`](../scripts/run_online_e2e.mjs)). Add or update a flow when you add or change a user-facing feature.
   - **Flutter apps**: the [`preview`](../.claude/skills/preview/SKILL.md) skill (`PREVIEW_OK`, plus a look at the screenshot). It drives widgets by their `Semantics(identifier: ...)`; plain Playwright selectors do not see Flutter's canvas. For live state, use the Dart MCP ([Testing & Debugging](TESTING_AND_DEBUGGING.md) §3).
   - **Backend REST**: `curl` (see `preview`) or test-client assertions on status codes and response schemas.
   - **Non-Flutter web apps**: Playwright MCP, zero console errors.
5. **`critic` review** per the tier table: brief = goal, tier, `check.sh: PASSED`, `git diff --stat`, truncated verification output (last `<= 30` lines). `critic` reads the diff itself, so never dump a full diff into the main session.

## 3. Circuit Breaker (Anti-Spin)

- **A failing check**: max 2 fix attempts. Then **stop**. Report what failed, the last 20 lines of error output, and what you tried. Open no PR (or leave it as draft).
- **A `critic` FAIL**: fix it and get a delta review, without asking the owner for another round. [Code Review Policy](REVIEW_POLICY.md) rule 4 says when to change the approach and when to stop.
- **Ask the owner** only about a product choice, or a risk that only they can accept. Go on with whatever does not depend on the answer.
- **A test that fails at random** (it passes on a re-run of the same commit): fix its cause at once, in its own PR, before the work it interrupted. A second re-run is not a fix. Never wait for it to happen again, and never skip the test. A job that needs more than 15 of its 20 minutes gets split the same way.

## 4. Self-Improvement (Only on Friction)

Skip entirely on clean first-pass runs. After a `critic` FAIL, a failed CI run, a user correction, or a fix that took 2 attempts, ask: **could another agent make this mistake again?** If yes, record it in the same PR, in the first place that fits:

1. A check in `scripts/check_hygiene.py`, a lint, or a test. It costs no tokens and can't be forgotten.
2. The skill or package `AGENTS.md` that covers that job.
3. `## Learned Constraints` in [`CLAUDE.md`](../CLAUDE.md), only if it applies to most tasks, because every session loads it.

Each rule is `<= 3` lines. Replace or delete rules that no longer hold. The PR body states the outcome: `Lesson: <where it was recorded>` or `Lesson: none, <why it can't recur>`. If the first review failed, it also has `Cause: <word>`, from the list in [`pr_gate.py`](../scripts/pr_gate.py). "It has a test now" keeps this one bug away, not the next one of its kind, so it is no reason for `none` when the cause has come up before.

**What went wrong**: when the last PR of a piece of work has merged and any of its PRs failed a review or CI, or needed a fix afterwards:

1. Run `./scripts/pr_history.py --days 30`, then again with `--details <cause>` for the causes of your own PRs. For a failed CI run or a later fix, use `--details fixes` and the closest cause.
2. If another PR made the same mistake, this is the second time: record it now in the first place above that fits, as one small PR. A rule that already exists and didn't help becomes a check.
3. End the report to the owner with one line: `What went wrong: <what>, now prevented by <what>`, or that it was a one-off.

Once a week, a scheduled task in the owner's Claude account runs the [`retro`](../.claude/skills/retro/SKILL.md) skill. It looks across PRs for causes that repeat, stops at once if nothing went wrong, and merges its PR like any other.

Changes to agent prompts, routing, or review policy go through [`agent-improver`](../.claude/agents/agent-improver.md) (A/B track), only when one of its 5 triggers fires ([Agent Improvement](AGENT_IMPROVEMENT.md)).

## 5. Commit, PR & Merge

Merges run one after another, and each waits for CI, so ship few PRs. A feature is usually two or three: contract, database, and server together, then one per app. Don't split further only to make a review easier.

1. Conventional commit (`feat:`, `fix:`, `chore:`, `docs:`).
2. Write the PR body with a **Verification Evidence** block: exact commands run, test pass counts, runtime/API proof, and the `Critic:`, `Lesson:`, `Cause:`, and `Money cases:` lines in the format that [`pr_gate.py`](../scripts/pr_gate.py) reads. CI blocks a PR that is too big, has no review result for its tier, or changed after the review without saying how. If only the PR text was wrong, edit it and re-run the failed job. No vague prose.
3. [`ship.py`](../scripts/ship.py) opens it ([Git Workflow](GIT_WORKFLOW.md) step 3): it merges itself once CI passes.
4. End the final response with a one-line reminder to run `/clear` before an unrelated task.

## 6. Token Rules

| Subagent (model) | Delegate when | Handle directly when |
| :--- | :--- | :--- |
| [`critic`](../.claude/agents/critic.md) (tiered) | Per the tier table | Tier 1, or Tier 2 with `< 3` files |
| [`doc-writer`](../.claude/agents/doc-writer.md) (`sonnet`) | `> 3` doc files or `> 80` changed lines | Smaller doc syncs + `./scripts/check_hygiene.py` |
| [`web-researcher`](../.claude/agents/web-researcher.md) (`haiku`) | `2+` searches or version verification | One fact checkable via local CLI/files |
| [`security-auditor`](../.claude/agents/security-auditor.md) (`opus`) | Dependency/CVE audits, lockfile upgrades, SSH patching | Routine non-security edits |
| [`agent-improver`](../.claude/agents/agent-improver.md) (`sonnet`) | One of its 5 triggers fires | **Never** on clean runs |

- **Main session** implements on the strongest model: first-pass quality avoids retries, which cost more than the model difference.
- **Unnamed helpers** (`Explore`, `general-purpose`) default to `sonnet` via `CLAUDE_CODE_SUBAGENT_MODEL` in [`.claude/settings.json`](../.claude/settings.json); named agents pin their own `model` in frontmatter, which takes precedence.
- **Parallel work**: at most 4 tasks at a time across all sessions, because they share one usage limit. Finish what is open before starting more. Two tasks that change the same screen, app shell, or tables run one after the other.
- **Lazy reads**: Never pre-read `docs/*.md`; use `rg`/`grep`, line-ranged reads, and Dart MCP (`analyze_files`) over repeated whole-file reads.
- **Fresh context**: `/clear` (or a new session) per unrelated task; `/compact` in long ones.
