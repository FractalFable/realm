#!/usr/bin/env python3
"""Blocks a PR that is too big or lacks its review result (0 LLM tokens).

    ./scripts/pr_gate.py <pr_body.md>

Lines it reads from the PR body, each on its own line (a leading "- " is fine):

    Critic: PASS (sonnet, round 1) 0123456789ab
    After review: <what changed since that review>
    Lesson: <where it was recorded, or "none" and why>
    Too big because: <why it cannot be split>
    Sensitive lines: <"Tier 4", or why the lines that changes.py flagged are harmless>
    Evals: <score lines, after changing `critic` or a skill that has a test case>

The id comes from `./scripts/changes.py --fingerprint` on the reviewed commit. A
rebase keeps it; an edit changes it, and then `After review:` must say what changed.
"""

from __future__ import annotations

import pathlib
import re
import sys
from collections.abc import Sequence

from changes import (
    MAX_FILES, MAX_LINES, ROOT, Report, changed_files, classify, fingerprint, merge_base,
    sensitive_files,
)

STRENGTH = {"haiku": 1, "sonnet": 2, "opus": 3}
CRITIC_RE = re.compile(r"PASS \((haiku|sonnet|opus), round (\d+)\) ([0-9a-f]{12})\Z")


def field(body: str, name: str) -> str | None:
    """Value of the last `name: value` line, or None if missing or a <placeholder>."""
    found = fields(body, name)
    return found[-1] if found else None


def fields(body: str, name: str) -> list[str]:
    found = re.findall(rf"^(?:- )?{re.escape(name)}:[ \t]*(\S.*?)[ \t]*\r?$", body, re.MULTILINE)
    return [value for value in found if not value.startswith("<")]


def is_tier_4(report: Report, body: str) -> bool:
    """By path, or because the author says so about flagged content."""
    said = " ".join(fields(body, "Sensitive lines"))
    return report.tier == 4 or re.search(r"tier\W*4", said, re.IGNORECASE) is not None


def needs_evals(paths: list[str]) -> list[str]:
    """Names of changed prompts that have test cases: `critic`, or a skill."""
    tested = {p.stem for p in (ROOT / "evals/skills").glob("*.json")}
    tested |= {pathlib.Path(p).stem for p in paths if re.match(r"evals/skills/[\w-]+\.json", p)}
    changed = {p.split("/")[2] for p in paths if p.startswith(".claude/skills/")}
    critic = {"critic"} if ".claude/agents/critic.md" in paths else set()
    return sorted(critic | (changed & tested))


def problems(
    report: Report, print_id: str, body: str, sensitive: Sequence[str] = (), evals: Sequence[str] = (),
) -> list[str]:
    out = []
    if report.too_big and not field(body, "Too big because"):
        out.append(
            f"{report.files} files and {report.lines} lines (limit {MAX_FILES} and {MAX_LINES}): "
            "split the PR, or add `Too big because: <reason>`"
        )
    if sensitive and report.tier < 4 and not field(body, "Sensitive lines"):
        out.append(
            f"new lines mention secrets, payments, or tables in {', '.join(sensitive[:5])}: add "
            "`Sensitive lines: Tier 4` (opus review, a human merges) or `Sensitive lines: <why harmless>`"
        )
    scores = fields(body, "Evals")
    for name in evals:
        if not any(re.match(rf"{re.escape(name)}, \d+/\d+ ", score) for score in scores):
            out.append(f"`{name}` changed: run the `evals` skill, add its `Evals: {name}, ...` line")
    needed = "opus" if is_tier_4(report, body) else report.critic
    if needed == "skip":
        return out
    line = field(body, "Critic")
    match = CRITIC_RE.match(line or "")
    if not match:
        out.append(
            f"this PR needs a `critic` review. After it passes, add "
            f"`Critic: PASS ({needed}, round 1) {print_id}`"
        )
        return out
    model, rounds, reviewed = match.groups()
    if STRENGTH[model] < STRENGTH[needed]:
        out.append(f"this PR needs {needed} for the review, not {model}")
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
    found = files and problems(
        classify(files), fingerprint(base), body,
        sensitive=sensitive_files(base, files), evals=needs_evals(list(files)),
    )
    for problem in found:
        print(f"PR_GATE_FAILED: {problem}", file=sys.stderr)
    if not found:
        print("PR_GATE_OK")
    return 1 if found else 0


if __name__ == "__main__":
    raise SystemExit(main())
