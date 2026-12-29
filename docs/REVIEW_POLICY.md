# Code Review Policy

Agents review each other's work through one read-only subagent, [`critic`](../.claude/agents/critic.md). Review depth and model scale with risk so cheap changes cost nothing and critical ones get the strongest model. No PR waits for the owner (their decision, 2026-12-23), so CI and `critic` are the only gates.

## Pre-Review Gate (0 LLM Tokens)

Run [`./scripts/check.sh --quiet --changed`](../scripts/check.sh) (format, `dart analyze --fatal-infos`, hygiene, tests of changed packages and their dependents; CI runs all tests) **before** `critic` and pass `check.sh: PASSED` in the brief. `critic` never re-runs it and ignores anything it enforces.

## Risk Tiers

**Run [`./scripts/changes.py`](../scripts/changes.py) to get the tier, `critic` model, merge rule, and diff size.** Its `RULES` list is the source of truth for paths; the table gives examples and what to look for. CI prints the same report on every PR.

| Tier | Risk | Example Paths | Focus |
| :--- | :--- | :--- | :--- |
| **Tier 1** | Low | `docs/**` *(non-Tier 3/4)*, `*.md`, `.gitignore`, formatting diffs | Clarity, valid links, lean root `AGENTS.md`, zero fixed venue brands or external project names, no secrets |
| **Tier 2** | Standard | `packages/realm_ui/**`, `**/widgets/**`, `**/screens/**`, `**/theme/**`, `packages/realm_lints/**`, UI tests | Brand-agnostic theming (`VenueBranding`), no hardcoded `lib/` URLs or client secrets, `ValueKey` + `Semantics`, light/dark tests, widget disposal |
| **Tier 3** | High | `packages/realm_core/**`, `packages/realm_server_kit/**`, `packages/*_protocol/**`, `packages/corsair_core/lib/**`, `apps/*_server/**`, `**/bloc/**`, `**/cubit/**`, `**/services/**`, `**/repositories/**`, `**/server/**`, `**/db/**`, `pubspec.*`, `.claude/**`, `.mcp.json`, `.github/**`, `docs/REVIEW_POLICY.md`, `docs/MODEL_ROUTING.md`, `evals/**`, `scripts/{changes,pr_gate,ship,check_hygiene}.py`, `scripts/check.sh`, `scripts/run_flows.mjs`, `scripts/run_order_e2e.mjs`, `scripts/run_online_e2e.mjs`, `scripts/test_deploy*`, `scripts/test_install.sh`, `scripts/release_bundle.py`, `scripts/play_corsair_match.mjs` | Domain invariants, edge cases, concurrency/races, reversible migrations, error handling, failure-path tests |
| **Tier 4** | Critical | `**/payment*/**`, `**/billing/**`, `**/checkout/**`, `**/pos/**`, `**/fiscal*/**`, `**/auth/**`, `**/security/**`, `**/crypto/**`, `docs/CONFIG_AND_SECRETS.md`, `scripts/deploy*`, `compose*.yaml`, `compose.production*`, `Caddyfile`, `deploy/**`, `**/integrations/**`, `.claude/agents/security-auditor.md`, `**/migrations/**`, `**/e2ee/**`, key derivation | Adversarial audit: integer-cents/rounding, idempotency/double-charge, authz, AAD-bound AEAD BYOK encryption, masked `keyHint` (`>= 16` chars), injection, rollback safety |

## Review Routing by Tier

| Tier | `critic` | Model (pass as the `Agent` `model` param) | Merge |
| :--- | :--- | :--- | :--- |
| **1** | Skip | — | CI-gated auto-merge |
| **2** | Only if `>= 3` files changed | `haiku` (frontmatter default) | CI-gated auto-merge |
| **3** | Always | `sonnet` | CI-gated auto-merge |
| **4** | Always | `opus` | CI-gated auto-merge |

**Why scale the model**: a review reads one diff and writes `<= 15` lines, so even the top model costs a fraction of the implementation. Haiku is reliable for rule-list checks (Tier 2) but misses subtle logic, concurrency, and crypto defects, where one escaped bug costs far more than the review.

## Routing & Token Rules

1. **Content overrides path**: `changes.py` prints `MAYBE TIER 4` when new lines mention secrets, payments, or tables; decide, and say so in the PR (`Sensitive lines: Tier 4`, or why they are harmless); CI and `ship.py` follow it. Any file touching payments, fiscalization, authn/authz, E2EE/key handling, BYOK secrets, DB migrations, or financial math promotes to **Tier 4**; shared client/server models (DTOs) promote to **Tier 3**. Server or `*_core` code that handles money also needs a `Money cases:` line in the PR, which makes it **Tier 4** unless it says `none, <why>` ([`money-change`](../.claude/skills/money-change/SKILL.md) skill). Put that line in the brief, so that `critic` can check it against the tests.
2. **Highest tier wins**: A multi-file diff is reviewed at the tier of its riskiest file, in **1 single pass** (no fan-out). When `changes.py` prints `TOO BIG` (`> 30` files or `> 1,200` lines, not counting tests and the lockfile), split the work into PRs that each pass on their own. If it cannot be split, say why in the PR (`Too big because: <reason>`); CI blocks it otherwise.
3. **Diff stays in the critic**: `critic` runs `git diff` itself; the caller sends only the goal, tier, file list (`git diff --stat`), and truncated verification output.
4. **Delta-only re-reviews, until it passes**: After a FAIL, fix every finding, re-run `check.sh --quiet --changed`, and send only the touched files + prior findings. Don't ask the owner for another round (their decision, 2026-12-25).
   - **Go on** while it converges: what was fixed stays fixed, and no new finding is worse than the worst one of the round before.
   - **From the 3rd round**, look for the one cause behind the findings and fix that first. Patching them one by one is what makes a review fail again.
   - **If it does not converge, or round 5 fails**, change the approach once: a simpler design, or a PR without the part that keeps failing. The first review of it reads the whole diff, and it gets at most 5 rounds of its own. The `round <n>` in the PR goes on counting. If this one does not converge or fails its last round, for whatever reason, stop and report. A part that was left out is reported to the owner, and nobody starts it again without their answer.
   - **Never merge on a FAIL**, however small the finding looks.

## Changes to These Rules

Agents may change the rules that judge them (CI workflows, this policy, `critic`, `evals/`, and the scripts that classify, gate, test, and ship) without the owner's approval. They are at least Tier 3, so `critic` always reads them. A PR that loosens one states the reason and who asked for it; `critic` fails a diff that loosens a check without one (the `loosened_checks` eval case). Never loosen a check to get your own PR through.

## Verdicts

- **`PASS`** — merge per the tier table. Record it in the PR as `Critic: PASS (<model>, round <n>) <id>`, with the id from `./scripts/changes.py --fingerprint` on the reviewed commit. CI checks it ([`pr_gate.py`](../scripts/pr_gate.py)).
- **`FAIL`** — any `CRITICAL`/`HIGH`/`MEDIUM` finding; fix and delta re-review (rule 4).
