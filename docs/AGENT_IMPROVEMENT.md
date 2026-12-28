# Agent Improvement & Evals

[`agent-improver`](../.claude/agents/agent-improver.md) maintains `.claude/**` and agent-ops policy docs using evidence and strict anti-bloat discipline.

## Scope & Ownership Split

- **`agent-improver` owns**: `.claude/**` and agent-ops policy docs ([`docs/MODEL_ROUTING.md`](MODEL_ROUTING.md), [`docs/REVIEW_POLICY.md`](REVIEW_POLICY.md), [`docs/AGENT_IMPROVEMENT.md`](AGENT_IMPROVEMENT.md)).
- **[`doc-writer`](../.claude/agents/doc-writer.md) owns**: `README.md`, `AGENTS.md`, `**/AGENTS.md`, and general `docs/*.md` (edit directly when `<= 3` files and `<= 80` lines; spawn `doc-writer` for larger doc work).
- **Never modifies**: `apps/` or `packages/`.

## Lightweight Path (No Subagent)

Record a lesson as described in [AI Efficiency](AI_EFFICIENCY.md) §4: a check first, then the relevant skill or `AGENTS.md`, then `## Learned Constraints` in [`CLAUDE.md`](../CLAUDE.md). Use `agent-improver` only for changes to agent prompts, routing, or review policy.

## Strict Trigger Rules (Never Spawn on Clean Runs)

Invoke `agent-improver` **only** when one of these 5 events occurs during a task:
1. User corrects an agent's behavior, convention, or model/quota usage.
2. `critic` finds a recurring defect pattern or false positive.
3. A build, lint, SDK, or setup command fails due to stale docs/prompts.
4. A new app, package, stack, or MCP server causes doc/agent drift.
5. Model availability or quota shifts change the routing rules in [`docs/MODEL_ROUTING.md`](MODEL_ROUTING.md) (new model IDs go through the `update` skill instead).

*If normal feature work succeeds cleanly, do **not** invoke `agent-improver`.*

## Two Tracks

1. **Fast Track (Factual / Compression / Syncs — Tier 1)**:
   - Objective updates: SDK/model table updates, link fixes, CLI command adjustments, or prompt token compression that preserves all invariants.
   - Verify via files, `./scripts/check_hygiene.py`, or [`web-researcher`](../.claude/agents/web-researcher.md) (no A/B eval needed).
2. **A/B Track (Behavioral Prompt / Policy Changes — Tier 3)**:
   - For `critic` and the job skills, use the [`evals`](../.claude/skills/evals/SKILL.md) skill: fixed cases built from real bugs.
   - Otherwise define pass/fail rubric upfront (target fix, non-regression on baseline, conciseness).
   - Run **Variant A (Control)** vs. **Variant B (Candidate via a temporary `Agent` call with the candidate prompt)** on identical input and model.
   - **Promote only strict wins** with zero regressions and no added bloat.

## Summary

No approval is needed. Put `Trigger`, `Track & Score`, `Target Files`, and `2–4 Summary Bullets` in the PR body.

## Experiment Log

| Date | Target | Hypothesis | Benchmark | A vs B | Decision |
| :--- | :--- | :--- | :--- | :--- | :--- |
| 2026-11-22 | `.agents/**`, `docs/*`, `scripts/check*`, `CLAUDE.md`, `AGENTS.md` | Quiet `--reporter=failures-only`, deterministic hygiene gate, lazy doc reads, Tier 1 pinning, and prompt de-duplication cut cold-start and per-turn tokens without weakening Tier 1–4 guardrails | Repo-wide token & policy audit (user-approved direct rollout) | Baseline 59.7 KB / mandatory turn-1 reads → lean lazy prompts + 0-token hygiene gate | Accepted |
| 2026-11-22 | `.agents/agents/*`, `docs/*`, `AGENTS.md`, `scripts/*` | Self-contained 0-doc-read subagents, trimmed tool schemas, Argon quota fallback, `--quiet` check.sh, and fast-path hook cut subagent turns and context size ~35% while isolating diff/search noise | Repo-wide token & subagent efficiency overhaul (user-approved) | 76.7 KB total / multi-read subagents → self-contained 1-pass subagents + quiet gate | Accepted |
| 2026-11-22 | `.claude/**`, `.mcp.json`, `.github/workflows/check.yml`, `docs/*`, `AGENTS.md`, `CLAUDE.md`, `scripts/*` | Port agents/hook to Claude Code; one tiered `critic` (haiku → sonnet → opus by risk) replaces the single-model reviewer; 2-retry circuit breaker and Learned Constraints keep review and self-improvement cheap | Claude Code readiness audit + user-supplied protocol (user-approved) | Antigravity-only agents/hook (inactive in Claude Code) → native `.claude/` config + CI-gated auto-merge | Accepted |
| 2026-12-21 | `.claude/skills/**`, `scripts/{changes,new_package,preview_app}`, `docs/*`, `AGENTS.md` | Skills for repeated jobs, scripted tiering, and a required `Lesson:` step cut repeated reasoning and make self-improvement happen | Repo and PR audit (user-approved direct rollout, no A/B run) | Prose golden paths, tiers judged by hand, 0 lessons recorded after 3 PRs failed review → on-demand skills, `changes.py`, lessons tied to review failures | Accepted |
| 2026-12-21 | `.claude/agents/critic.md` | Tracing one awkward input per promise in the goal finds more defects than a checklist alone | `evals`: `guest_menu_screen` three times per prompt, plus both `PASS` cases, `loosened_checks` and `money_digits` with the new one (sonnet) | Known defects found: 1, 2, 2 of 3 → 3, 3, 3 of 3; no wrong `FAIL`; about 20% more tokens per review | Proposed; accepted when the owner merges |
| 2026-12-23 | `docs/*`, `scripts/{changes,ship}.py`, `guard.yml`, `critic.md`, skills | Waiting for the owner on Tier 4 and rule changes delays work without adding a real review | Owner's decision, no A/B run | Human sign-off and `guard` approval → every tier merges on CI and `critic` | Accepted |
| 2026-12-25 | `docs/*`, `AGENTS.md`, `changes.py`, `critic.md`, `new-feature` | Stopping after 2 failed reviews and splitting features into 9–11 PRs costs hours, and the owner allowed another round every time | Owner's decision, from 321 PRs: 47 needed 3 or more rounds. `critic.md`: 3/3 verdicts right (`guest_menu_screen`, `loosened_checks`, `small_fixes`), one run each, no control run | Max 2 rounds, 500 lines → go on while it converges (5 rounds, then a new approach), 1,200 lines | Accepted |
| 2026-12-25 | `scripts/{pr_gate,pr_history,ship,check_hygiene}.py`, `money-change`, `new-feature`, `retro` | Lessons judged one PR at a time hide repeats: 190 of 322 PRs failed their first review, about half of them with `Lesson: none` | Owner's request, no A/B run | Free text → counted causes, a check at the end of each piece of work, and checks for clashing migrations and time limits in tests | Accepted; compare the share of failed first reviews in January |
| 2026-12-28 | `playtest`, `preview`, `new-feature`, `scripts/{changes,pr_gate,preview_app}` | The owner found bad moves, wrong effects, and unreadable screens by playing, after every check had passed; 40 failed first reviews of two days had the cause `other` | Owner approved the list from a retrospective of 204 PRs, no A/B run | Only tests and random matches → agents read matches move by move, look at 1920x1080 with real cards, `corsair_core` is Tier 3, and the cause `interaction` | Accepted; compare the owner's own finds and the share of `other` in January |
