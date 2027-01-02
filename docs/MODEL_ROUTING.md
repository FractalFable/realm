# Model Routing

Model tier policy for implementation, review, and agent-ops work. Concrete model IDs live **only** in this file so upgrading is a single-file change. Agent frontmatter and docs use Claude Code aliases (`haiku`, `sonnet`, `opus`), which resolve to the latest release of each family that the installed Claude Code knows (Opus 5.6 and Sonnet 5.6 need v2.1.354 or later).

*Last verified: 2026-12-21*

## Model Ladder

| Alias | Current model ID | Use for |
| :--- | :--- | :--- |
| `opus` | `claude-opus-5-6` | Main session (implementation), Tier 4 `critic`, `security-auditor` |
| `sonnet` | `claude-sonnet-5-6` | Tier 3 `critic`, `doc-writer`, `agent-improver`, unnamed helpers (`Explore`, `general-purpose`) |
| `haiku` | `claude-haiku-5-5` | Tier 2 `critic`, `web-researcher` (read-only, rule-list or digest work) |

## Rules

- **Haiku is read-only only**: never use it to write code, edit policy, or review Tier 3–4 changes.
- **Per-call override**: Callers set the `critic` model per tier via the `Agent` tool's `model` param ([Code Review Policy](REVIEW_POLICY.md)); it beats frontmatter, which beats `CLAUDE_CODE_SUBAGENT_MODEL`.
- **Do not set `CLAUDE_CODE_SUBAGENT_MODEL_FORCE`**: it overrides every agent's pinned model and would put Tier 4 review on the default.
- **Quota pressure**: If `opus` is unavailable, drop the main session to `sonnet` but keep Tier 4 `critic` on the strongest available model; if none is available for Tier 4, leave the PR open until one is.
- **Unknown provider**: On a non-Claude harness, ask the user once which models map to `haiku` / `sonnet` / `opus`. Not for the review: only a real Claude model counts there ([Working Without Claude Code](OTHER_AGENTS.md#4-the-review)).
- **Refresh**: When new releases appear, run the [`update`](../.claude/skills/update/SKILL.md) skill. It verifies them online and asks the user before updating this file's IDs and date; that answer is the approval. Changes to the routing rules still go through [`agent-improver`](../.claude/agents/agent-improver.md).
