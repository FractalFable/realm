# Code Review Policy

Agents review each other's work through one read-only subagent, [`critic`](../.claude/agents/critic.md). Review depth and model scale with risk so cheap changes cost nothing and critical ones get the strongest model plus a human.

## Pre-Review Gate (0 LLM Tokens)

Run [`./scripts/check.sh --quiet --changed`](../scripts/check.sh) (format, `dart analyze --fatal-infos`, hygiene, tests of changed packages and their dependents; CI runs all tests) **before** `critic` and pass `check.sh: PASSED` in the brief. `critic` never re-runs it and ignores anything it enforces.

## Risk Tiers

**Run [`./scripts/changes.py`](../scripts/changes.py) to get the tier, `critic` model, merge rule, and diff size.** Its `RULES` list is the source of truth for paths; the table gives examples and what to look for. CI prints the same report on every PR.

| Tier | Risk | Example Paths | Focus |
| :--- | :--- | :--- | :--- |
| **Tier 1** | Low | `docs/**` *(non-Tier 3/4)*, `*.md`, `.gitignore`, `scripts/check*`, formatting diffs | Clarity, valid links, lean root `AGENTS.md`, zero fixed venue brands or external project names, no secrets |
| **Tier 2** | Standard | `packages/realm_ui/**`, `**/widgets/**`, `**/screens/**`, `**/theme/**`, `packages/realm_lints/**`, UI tests | Brand-agnostic theming (`VenueBranding`), no hardcoded `lib/` URLs or client secrets, `ValueKey` + `Semantics`, light/dark tests, widget disposal |
| **Tier 3** | High | `packages/realm_core/**`, `packages/realm_server_kit/**`, `packages/*_protocol/**`, `apps/*_server/**`, `**/bloc/**`, `**/cubit/**`, `**/services/**`, `**/repositories/**`, `**/server/**`, `**/db/**`, `pubspec.*`, `.claude/**`, `.mcp.json`, `.github/workflows/**`, `docs/REVIEW_POLICY.md`, `docs/MODEL_ROUTING.md`, `scripts/changes.py` | Domain invariants, edge cases, concurrency/races, reversible migrations, error handling, failure-path tests |
| **Tier 4** | Critical | `**/payment*/**`, `**/billing/**`, `**/checkout/**`, `**/pos/**`, `**/fiscal*/**`, `**/auth/**`, `**/security/**`, `**/crypto/**`, `docs/CONFIG_AND_SECRETS.md`, `scripts/deploy*`, `compose*.yaml`, `compose.production*`, `Caddyfile`, `**/integrations/**`, `.claude/agents/security-auditor.md`, `**/migrations/**`, `**/e2ee/**`, key derivation | Adversarial audit: integer-cents/rounding, idempotency/double-charge, authz, AAD-bound AEAD BYOK encryption, masked `keyHint` (`>= 16` chars), injection, rollback safety (+ human sign-off) |

## Review Routing by Tier

| Tier | `critic` | Model (pass as the `Agent` `model` param) | Merge |
| :--- | :--- | :--- | :--- |
| **1** | Skip | — | CI-gated auto-merge |
| **2** | Only if `>= 3` files changed | `haiku` (frontmatter default) | CI-gated auto-merge |
| **3** | Always | `sonnet` | CI-gated auto-merge |
| **4** | Always | `opus` | **No auto-merge**: open PR, `NEEDS HUMAN SIGN-OFF` |

**Why scale the model**: a review reads one diff and writes `<= 15` lines, so even the top model costs a fraction of the implementation. Haiku is reliable for rule-list checks (Tier 2) but misses subtle logic, concurrency, and crypto defects, where one escaped bug costs far more than the review.

## Routing & Token Rules

1. **Content overrides path**: `changes.py` prints `MAYBE TIER 4` when new lines mention secrets, payments, or tables; decide, and say so in the PR (`Sensitive lines: Tier 4`, or why they are harmless); CI and `ship.py` follow it. Any file touching payments, fiscalization, authn/authz, E2EE/key handling, BYOK secrets, DB migrations, or financial math promotes to **Tier 4**; shared client/server models (DTOs) promote to **Tier 3**.
2. **Highest tier wins**: A multi-file diff is reviewed at the tier of its riskiest file, in **1 single pass** (no fan-out). When `changes.py` prints `TOO BIG` (`> 15` files or `> 500` lines, not counting tests and the lockfile), split the work into smaller PRs, each passing on its own. If it cannot be split, say why in the PR (`Too big because: <reason>`); CI blocks it otherwise.
3. **Diff stays in the critic**: `critic` runs `git diff` itself; the caller sends only the goal, tier, file list (`git diff --stat`), and truncated verification output.
4. **Delta-only re-reviews, max 2**: After a FAIL, fix, re-run `check.sh --quiet --changed`, and send only the touched files + prior findings. After the 2nd FAIL, stop and report (circuit breaker).

## Owner Approval

Agents may not loosen the rules that judge them. A PR that changes a file matched by `PROTECTED` in [`changes.py`](../scripts/changes.py) (CI workflows, this policy, `critic`, `settings.json`, hooks, `evals/`, and the scripts that classify, gate, test, and ship) needs the owner's approval at any tier. [`guard.yml`](../.github/workflows/guard.yml) asks for it. An agent never gives this approval itself, not even through the owner's credentials.

Two limits are accepted. `check_hygiene.py` is not on the list, because lessons add checks there often; `critic` fails a diff that loosens one without a stated reason (the `loosened_checks` eval case). And the guard stops drift, not sabotage: a PR that adds its own workflow job named `guard` or `check` could imitate the status, so `critic` fails that too.

## Verdicts

- **`PASS`** — merge per the tier table. Record it in the PR as `Critic: PASS (<model>, round <n>) <id>`, with the id from `./scripts/changes.py --fingerprint` on the reviewed commit. CI checks it ([`pr_gate.py`](../scripts/pr_gate.py)).
- **`FAIL`** — any `CRITICAL`/`HIGH`/`MEDIUM` finding; fix and delta re-review (max 2).
- **`NEEDS HUMAN SIGN-OFF`** — appended on every Tier 4 review; open the PR and stop.
<!-- guard test, not for merging -->
