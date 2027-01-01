#!/usr/bin/env python3
"""Blocks a PR that is too big or lacks its review result (0 LLM tokens).

    ./scripts/pr_gate.py <pr_body.md>

Lines it reads from the PR body, each on its own line (a leading "- " is fine):

    Critic: PASS (sonnet, round 1) 0123456789ab
    After review: <what changed since that review>
    Lesson: <where it was recorded, or "none" and why>
    Cause: <why the first review failed: one or more of CAUSES, with commas>
    Money cases: <which failures are tested, or "none" and why, after changing code that handles money>
    Too big because: <why it cannot be split>
    Sensitive lines: <"Tier 4", or why the lines that changes.py flagged are harmless>
    Patch notes: <"none" and why, if a change of Corsair adds no file to PATCH_NOTES>
    Feature list: <"none" and why, if a new patch note says `New:` or `Better:` and FEATURES stays as it was>
    Evals: <score lines, after changing `critic` or a skill that has a test case>

The text must not have a name that `reserved_names.py` refuses, because everyone can read it.

The id comes from `./scripts/changes.py --fingerprint` on the reviewed commit. A
rebase keeps it; an edit changes it, and then `After review:` must say what changed.
"""

from __future__ import annotations

import pathlib
import re
import subprocess
import sys
from collections.abc import Sequence

import reserved_names

from changes import (
    MAX_FILES, MAX_LINES, ROOT, Report, changed_files, classify, fingerprint, merge_base,
    sensitive_files,
)

STRENGTH = {"haiku": 1, "sonnet": 2, "opus": 3}
# `pr_history.py` counts these, so that a mistake that repeats stands out.
CAUSES = {
    "late-answer": "an answer that was late, lost, repeated, or out of order",
    "overwrite": "a save undid somebody else's change, or two ran at once",
    "money": "an amount, a double payment or receipt, a refund, a restore",
    "database": "a migration, a lock, or a query",
    "input": "a value that one side accepts and the other does not",
    "screen": "clipped, hidden, or out of reach at some size, or for a screen reader",
    "wording": "a text or document that says something untrue",
    "clash": "two features that work alone and not together",
    "interaction": "a card effect, cost, or rule that is wrong together with another one",
    "missing-test": "the code was right, but nothing proved it",
    "random-test": "a test that depends on time, order, or the machine",
    "other": "none of these; say what in the Lesson line",
}
MONEY_RE = re.compile(
    r"(?:apps/\w+_server/(?:lib|migrations)|packages/\w+_core/lib)/.*"
    r"(?:bill|payment|refund|fiscal|cash|till|order|statistic|money)",
    re.IGNORECASE,
)
PATCH_NOTES = "apps/corsair/patch_notes/"
PATCH_NOTE_RE = re.compile(re.escape(PATCH_NOTES) + r"(\d{4}-\d\d-\d\d)_[a-z0-9_]+\.txt\Z")
FEATURES = "docs/apps/corsair/features.md"
# What can change the app that players have. The server counts, because they notice that, too.
PLAYERS_RE = re.compile(r"(?:apps/corsair(?:_server)?|packages/corsair_\w+)/(?:lib|web|windows|macos|assets|sounds)/")
CRITIC_RE = re.compile(r"PASS \((haiku|sonnet|opus), round (\d+)\) ([0-9a-f]{12})\Z")


def field(body: str, name: str) -> str | None:
    """Value of the last `name: value` line, or None if missing or a <placeholder>."""
    found = fields(body, name)
    return found[-1] if found else None


def fields(body: str, name: str) -> list[str]:
    found = re.findall(rf"^(?:- )?{re.escape(name)}:[ \t]*(\S.*?)[ \t]*\r?$", body, re.MULTILINE)
    return [value for value in found if not value.startswith("<")]


def causes(body: str) -> list[str]:
    """The known causes that the PR names; empty if one of them is unknown."""
    named = [word.strip(" `.") for word in (field(body, "Cause") or "").split(",")]
    return named if all(word in CAUSES for word in named) else []


def is_tier_4(report: Report, body: str) -> bool:
    """By path, or because the author says so about flagged content or money."""
    said = " ".join(fields(body, "Sensitive lines"))
    money = field(body, "Money cases")
    if money and not re.match(r"none\s*,", money, re.IGNORECASE):
        return True
    return report.tier == 4 or re.search(r"tier\W*4", said, re.IGNORECASE) is not None


def needs_evals(paths: list[str]) -> list[str]:
    """Names of changed prompts that have test cases: `critic`, or a skill."""
    tested = {p.stem for p in (ROOT / "evals/skills").glob("*.json")}
    tested |= {pathlib.Path(p).stem for p in paths if re.match(r"evals/skills/[\w-]+\.json", p)}
    changed = {p.split("/")[2] for p in paths if p.startswith(".claude/skills/")}
    critic = {"critic"} if ".claude/agents/critic.md" in paths else set()
    return sorted(critic | (changed & tested))


def money_files(paths: list[str]) -> list[str]:
    return [p for p in paths if MONEY_RE.match(p)]


def lacks_patch_notes(paths: list[str], there: list[str], before: list[str]) -> bool:
    """Whether players of Corsair could notice the change, and no new note tells them.

    `there` are the notes with the change, and `before` those without it. One for a
    day before the newest would not get the version a new name.
    """
    newest = max((m[1] for p in before if (m := PATCH_NOTE_RE.match(p))), default="")
    new = [m[1] for p in set(there) - set(before) if (m := PATCH_NOTE_RE.match(p))]
    return any(PLAYERS_RE.match(p) for p in paths) and not any(day >= newest for day in new)


def lacks_features(paths: list[str], notes: Sequence[str]) -> bool:
    """Whether the texts of the new patch notes have more than fixes, and the list of features does not change."""
    return FEATURES not in paths and any(re.search(r"^(?:New|Better):", note, re.MULTILINE) for note in notes)


def problems(
    report: Report, print_id: str, body: str, sensitive: Sequence[str] = (), evals: Sequence[str] = (),
    money: Sequence[str] = (), no_notes: bool = False, no_features: bool = False,
) -> list[str]:
    out = []
    if no_notes and not re.match(r"none\s*,", field(body, "Patch notes") or "", re.IGNORECASE):
        out.append(
            f"what do players of Corsair notice? Add {PATCH_NOTES}<today, as 2027-01-31>_<topic>.txt with lines "
            "such as `New: ...`, `Better: ...`, or `Fixed: ...`, or `Patch notes: none, <why>` to the PR"
        )
    if no_features and not re.match(r"none\s*,", field(body, "Feature list") or "", re.IGNORECASE):
        out.append(
            f"what can Corsair do now? Add it to {FEATURES}, or correct what it says there, also how to use it if "
            "nobody finds that alone, or add `Feature list: none, <why>` to the PR"
        )
    if report.too_big and not field(body, "Too big because"):
        out.append(
            f"{report.files} files and {report.lines} lines (limit {MAX_FILES} and {MAX_LINES}): "
            "split the PR, or add `Too big because: <reason>`"
        )
    if sensitive and report.tier < 4 and not field(body, "Sensitive lines"):
        out.append(
            f"new lines mention secrets, payments, or tables in {', '.join(sensitive[:5])}: add "
            "`Sensitive lines: Tier 4` (opus review) or `Sensitive lines: <why harmless>`"
        )
    if money and not field(body, "Money cases"):
        out.append(
            f"{', '.join(money[:3])} handles money: test the failures in the `money-change` skill, "
            "and add `Money cases: <which ones have a test>` (opus review) or `Money cases: none, <why no "
            "amount is touched>`"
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
    if int(rounds) > 1 and not causes(body):
        out.append(f"the first review failed: add `Cause: <one or more of {', '.join(CAUSES)}>`")
    return out


def notes_at(commit: str) -> list[str]:
    command = ["git", "ls-tree", "--name-only", commit, PATCH_NOTES]
    return subprocess.run(command, cwd=ROOT, capture_output=True, text=True, check=True).stdout.splitlines()


def new_notes(base: str) -> list[str]:
    """The texts of the patch notes that are not in `base`."""
    added = sorted(path for path in set(notes_at("HEAD")) - set(notes_at(base)) if PATCH_NOTE_RE.match(path))
    return [
        subprocess.run(["git", "show", f"HEAD:{path}"], cwd=ROOT, capture_output=True, text=True, check=True).stdout
        for path in added
    ]


def main() -> int:
    if len(sys.argv) != 2:
        sys.exit("usage: pr_gate.py <pr_body.md>")
    body = pathlib.Path(sys.argv[1]).read_text(encoding="utf-8")
    base = merge_base()
    files = changed_files(base)
    found = reserved_names.text_problems("PR text", body)
    if files:
        found += problems(
            classify(files), fingerprint(base), body,
            sensitive=sensitive_files(base, files), evals=needs_evals(list(files)),
            money=money_files(list(files)), no_notes=lacks_patch_notes(list(files), notes_at("HEAD"), notes_at(base)),
            no_features=lacks_features(list(files), new_notes(base)),
        )
    for problem in found:
        print(f"PR_GATE_FAILED: {problem}", file=sys.stderr)
    if not found:
        print("PR_GATE_OK")
    return 1 if found else 0


if __name__ == "__main__":
    raise SystemExit(main())
