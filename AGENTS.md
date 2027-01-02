# AGENTS.md

Multi-app monorepo for **Realm** (Dart & Flutter shared platform + modular backend hosting **Tavern**, **Grimoire**, and future apps). **Token rule: Do NOT pre-read `docs/*.md` upfront—read only the specific doc needed for your active task.**

**Setting up or running an app for an owner, not changing the code? Follow [SETUP.md](SETUP.md) and skip the rest of this file.**

**Not Claude Code (Google Antigravity or another tool)? Read [Working Without Claude Code](docs/OTHER_AGENTS.md) before you change anything:** it has the owner's rules, what you must load yourself, Windows, and the review.

## Docs Index (Read On Demand Only)
- [Project Overview](docs/PROJECT_OVERVIEW.md) — Multi-app scope, package naming (`realm_*` vs `<app>_*`), white-label, BYOK, and self-hosting rules.
- [Architecture Decisions](docs/ARCHITECTURE.md) — Read §1 before scaffolding packages/apps or picking a library; then only the section for your task.
- [Tavern Architecture](docs/apps/TAVERN.md) — Read when working on Tavern (pub/restaurant management suite).
- [Grimoire Architecture](docs/apps/GRIMOIRE.md) — Read when working on Grimoire (E2EE interactive notes, local-first RAG, A2UI, and sandboxed scripts).
- [Corsair Architecture](docs/apps/CORSAIR.md) — Read when working on Corsair (zero-IP online card battle simulator), then only the note in `docs/apps/corsair/` for your topic.
- [Config, Branding & BYOK Secrets](docs/CONFIG_AND_SECRETS.md) — Read when touching endpoints (`ClientEndpointConfig`), `/api/v1/bootstrap`, or backend secrets.
- [Monorepo & Linting](docs/MONOREPO.md) — Read when adding packages/dependencies or configuring `realm_lints`.
- [Testing & Debugging](docs/TESTING_AND_DEBUGGING.md) — Read Sec 1–2 for unit/widget tests & Previews; Sec 3–5 only when live-debugging via DTD/VM Service or scaffolding `apps/*`.
- [A2UI Architecture Note](docs/A2UI.md) — Read only when working on generative UI (`a2ui_flutter` / `a2ui_core`).
- [AI Efficiency & Autonomy](docs/AI_EFFICIENCY.md) — **Read before any code task**: risk-tier routing, verification loop, circuit breaker, self-improvement, PR delivery.
- [Model Routing](docs/MODEL_ROUTING.md) — Read only when choosing a subagent model or hitting quota limits.
- [Code Review Policy](docs/REVIEW_POLICY.md) — Tier 1–4 path table, which tiers get `critic`, and on which model.
- [Agent Improvement & Evals](docs/AGENT_IMPROVEMENT.md) — Read only when one of the 5 drift/failure triggers fires for `agent-improver`.
- [Agent & MCP Setup](docs/AGENT_SETUP.md) — Read only when a required MCP/plugin is missing or onboarding a new IDE/stack.
- [Deploying Tavern](deploy/tavern/README.md) — Read when touching `deploy/`, or to install, update, back up, or restore a server.
- [Git Workflow & Branching](docs/GIT_WORKFLOW.md) — Branch from `develop`; open PRs that merge themselves once CI passes.

## Core Conventions
- **Zero fixed brands or hardcoded `lib/` URLs**: Use neutral placeholders (`Example Venue`, `example.com`); never ship BYOK secrets in clients.
- **No code generation**: Code generation (`build_runner`, `freezed`, `json_serializable`, `go_router_builder`) is frowned upon; write plain Dart 3.14 primary constructors, sealed classes, and pure-Dart shared DTOs.
- **Classify first**: Estimate the risk tier (1–4) before you start; `./scripts/changes.py` confirms it from the diff and prints the review, merge, and PR size rules.
- **Skills**: Use `new-feature`, `new-endpoint`, `db-change`, `money-change`, `preview`, and for Corsair `new-effect` and `playtest` (after changes of the bot, effects, or rules) (`.claude/skills/`) for those jobs instead of working out the steps again.
- **Updates**: On "run update agent" (or any ask to check for new models, SDKs, or packages), use the `update` skill (`.claude/skills/update/`).
- **Evals**: after changing `critic` or a job skill, test it with the `evals` skill. The `retro` skill looks for mistakes that repeat across PRs; the owner's scheduled task runs it weekly.
- **Subagents** (`.claude/agents/`): `critic` (review), `web-researcher`, `security-auditor`, `doc-writer` (`> 3` files or `> 80` lines). Never spawn `agent-improver` on clean runs.
- **Deterministic gate first**: `./scripts/check.sh --quiet --changed` must pass before `critic` or any runtime proof; pass `check.sh: PASSED` in the brief.
- **Ship**: `./scripts/ship.py` checks, pushes, and opens the PR with auto-merge; don't do those steps by hand.
- **Corsair's Rust engine** (`rust/corsair_engine`) only trains bots and is not yours to port: change rules and cards in Dart only. After a merge, the `parity` workflow reports where Rust is behind ([PARITY.md](rust/corsair_engine/PARITY.md)); a difference there is not a failure of your PR.
- **Circuit breaker**: Max 2 fix attempts per failing check, then stop and report. After a `critic` FAIL, fix and review again without asking the owner, within the limits in `docs/REVIEW_POLICY.md`.
