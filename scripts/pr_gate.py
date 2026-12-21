#!/usr/bin/env python3
"""Blocks a PR that is too big or lacks its review result (0 LLM tokens).

    ./scripts/pr_gate.py <pr_body.md>

Lines it reads from the PR body, each on its own line (a leading "- " is fine):

    Critic: PASS (sonnet, round 1) 0123456789ab
    After review: <what changed since that review>
    Lesson: <where it was recorded, or "none" and why>
    Too big because: <why it cannot be split>

The id comes from `./scripts/changes.py --fingerprint` on the reviewed commit. A
rebase keeps it; an edit changes it, and then `After review:` must say what changed.
"""

from __future__ import annotations

import pathlib
import re
import sys

from changes import (
    MAX_FILES, MAX_LINES, Report, changed_files, classify, fingerprint, merge_base,
)

STRENGTH = {"haiku": 1, "sonnet": 2, "opus": 3}
CRITIC_RE = re.compile(r"PASS \((haiku|sonnet|opus), round (\d+)\) ([0-9a-f]{12})\Z")


def field(body: str, name: str) -> str | None:
    """Value of the last `name: value` line, or None if missing or a <placeholder>."""
    found = re.findall(rf"^(?:- )?{re.escape(name)}:[ \t]*(\S.*?)[ \t]*\r?$", body, re.MULTILINE)
    return found[-1] if found and not found[-1].startswith("<") else None


def problems(report: Report, print_id: str, body: str) -> list[str]:
    out = []
    if report.too_big and not field(body, "Too big because"):
        out.append(
            f"{report.files} files and {report.lines} lines (limit {MAX_FILES} and {MAX_LINES}): "
            "split the PR, or add `Too big because: <reason>`"
        )
    if report.critic == "skip":
        return out
    line = field(body, "Critic")
    match = CRITIC_RE.match(line or "")
    if not match:
        out.append(
            f"Tier {report.tier} needs a `critic` review. After it passes, add "
            f"`Critic: PASS ({report.critic}, round 1) {print_id}`"
        )
        return out
    model, rounds, reviewed = match.groups()
    if STRENGTH[model] < STRENGTH[report.critic]:
        out.append(f"Tier {report.tier} needs a {report.critic} review, not {model}")
    if reviewed != print_id and not field(body, "After review"):
        out.append(
            f"the diff changed since the review ({reviewed}, now {print_id}): get a delta "
            "review, or add `After review: <what changed>` for a trivial edit"
        )
    if int(rounds) > 1 and not field(body, "Lesson"):
        out.append("the first review failed: add a `Lesson:` line (docs/AI_EFFICIENCY.md §4)")
    return out


def main() -> int:
    if len(sys.argv) != 2:
        sys.exit("usage: pr_gate.py <pr_body.md>")
    body = pathlib.Path(sys.argv[1]).read_text(encoding="utf-8")
    base = merge_base()
    files = changed_files(base)
    found = problems(classify(files), fingerprint(base), body) if files else []
    for problem in found:
        print(f"PR_GATE_FAILED: {problem}", file=sys.stderr)
    if not found:
        print("PR_GATE_OK")
    return 1 if found else 0


if __name__ == "__main__":
    raise SystemExit(main())
