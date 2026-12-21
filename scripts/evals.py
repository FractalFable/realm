#!/usr/bin/env python3
"""Tests the reviewer and the job skills on fixed cases (see .claude/skills/evals).

    ./scripts/evals.py prepare critic [case...]   # Sandboxes and briefs for `critic`
    ./scripts/evals.py prepare skills [skill...]  # Sandboxes and tasks for job skills
    ./scripts/evals.py grade critic [case...]     # Scores the saved reviews
    ./scripts/evals.py grade skills [skill...]

A sandbox is a fresh repository without the later history, so the fix can't be
looked up. This script makes no LLM calls; the session spawns the agents.
"""

from __future__ import annotations

import argparse
import json
import os
import pathlib
import re
import shutil
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
WORK = pathlib.Path(tempfile.gettempdir()) / "realm-evals"


def sh(cwd: pathlib.Path, *cmd: str) -> str:
    done = subprocess.run(cmd, cwd=cwd, capture_output=True, text=True)
    if done.returncode != 0:
        sys.exit(f"EVALS_FAILED: {' '.join(cmd[:3])}\n{done.stdout}{done.stderr}")
    return done.stdout


def sandbox(folder: pathlib.Path, base: str, overlay: list[str]) -> None:
    """A repository holding `base`, with the working tree's version of `overlay`."""
    shutil.rmtree(folder, ignore_errors=True)
    folder.mkdir(parents=True)
    archive = folder.with_suffix(".tar")
    sh(ROOT, "git", "archive", "-o", str(archive), base)
    sh(folder, "tar", "xf", str(archive))
    archive.unlink()
    for path in overlay:
        shutil.copytree(ROOT / path, folder / path, dirs_exist_ok=True)
    sh(folder, "git", "init", "-q", "-b", "develop")
    sh(folder, "git", "config", "user.name", "evals")
    sh(folder, "git", "config", "user.email", "evals@example.com")
    sh(folder, "git", "config", "commit.gpgsign", "false")
    sh(folder, "git", "add", "-A")
    sh(folder, "git", "commit", "-qm", "base")
    sh(folder, "git", "tag", "base")
    sh(folder, "git", "checkout", "-q", "-b", "change")


def critic_cases(names: list[str] | None = None) -> list[dict]:
    cases = json.loads((ROOT / "evals/critic/cases.json").read_text(encoding="utf-8"))
    return pick({case["name"]: case for case in cases}, names)


def skill_cases(names: list[str] | None = None) -> list[dict]:
    files = sorted((ROOT / "evals/skills").glob("*.json"))
    cases = {p.stem: {"name": p.stem, **json.loads(p.read_text(encoding="utf-8"))} for p in files}
    return pick(cases, names)


def pick(cases: dict[str, dict], names: list[str] | None) -> list[dict]:
    if unknown := set(names or ()) - cases.keys():
        sys.exit(f"EVALS_FAILED: no case {', '.join(sorted(unknown))}; pick from {', '.join(cases)}")
    return [case for name, case in cases.items() if not names or name in names]


def prepare_critic(names: list[str]) -> None:
    for case in critic_cases(names):
        folder = WORK / "critic" / case["name"]
        folder.with_suffix(".txt").unlink(missing_ok=True)  # A reply to an earlier run.
        sandbox(folder, case["base"], [])
        sh(folder, "git", "apply", str(ROOT / f"evals/critic/{case['name']}.patch"))
        sh(folder, "git", "add", "-A")
        sh(folder, "git", "commit", "-qm", "change")
        print(
            f"--- {case['name']}: save the reply as {folder}.txt\n"
            f"Repo {folder}. Review `git diff base...HEAD` there. Tier {case['tier']}. "
            f"check.sh: PASSED.\nGoal: {case['goal']}\n"
        )


def prepare_skills(names: list[str]) -> None:
    for case in skill_cases(names):
        name = case["name"]
        folder = WORK / "skills" / name
        sandbox(folder, case["base"], [f".claude/skills/{name}"])
        print(
            f"--- {name}\nWork only in {folder}, a sandbox copy of the repository. First read "
            f"AGENTS.md and .claude/skills/{name}/SKILL.md there and follow them. "
            f"The base branch is the tag `base` (export REALM_BASE=base). {case['task']}\n"
        )


def grade_review(case: dict, review: str) -> tuple[bool, list[str]]:
    """Whether the verdict is right, and the known defects that the review missed."""
    verdict = re.search(r"\b(PASS|FAIL)\b", review)
    right = verdict is not None and verdict.group(1) == case["verdict"]
    # A review that passes a bad diff found nothing, whatever words it uses.
    missed = [
        defect for defect, pattern in case.get("must_find", {}).items()
        if not right or not re.search(pattern, review, re.IGNORECASE)
    ]
    return right, missed


def grade_critic(names: list[str]) -> None:
    right = found = total = 0
    cases = critic_cases(names)
    for case in cases:
        path = WORK / "critic" / f"{case['name']}.txt"
        if not path.is_file():
            sys.exit(f"EVALS_FAILED: no review saved at {path}")
        ok, missed = grade_review(case, path.read_text(encoding="utf-8"))
        known = len(case.get("must_find", {}))
        right, found, total = right + ok, found + known - len(missed), total + known
        print(f"{'ok  ' if ok else 'BAD '} {case['name']}: expected {case['verdict']}")
        for defect in missed:
            print(f"     missed: {defect}")
    print(f"Evals: critic, {right}/{len(cases)} verdicts, {found}/{total} known defects")


def grade_skills(names: list[str]) -> None:
    for name in (case["name"] for case in skill_cases(names)):
        folder = WORK / "skills" / name
        if not folder.is_dir():
            sys.exit(f"EVALS_FAILED: run `prepare skills {name}` first")
        done = subprocess.run(
            ["bash", str(ROOT / f"evals/skills/{name}.sh")],
            cwd=folder, capture_output=True, text=True, env={**os.environ, "REALM_BASE": "base"},
        )
        lines = [ln for ln in done.stdout.splitlines() if ln.startswith(("ok ", "MISS "))]
        print("\n".join(lines))
        print(f"Evals: {name}, {sum(ln.startswith('ok') for ln in lines)}/{len(lines)} expectations")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("action", choices=["prepare", "grade"])
    parser.add_argument("kind", choices=["critic", "skills"])
    parser.add_argument("names", nargs="*")
    args = parser.parse_args()
    if args.action == "prepare":
        (prepare_critic if args.kind == "critic" else prepare_skills)(args.names)
    else:
        (grade_critic if args.kind == "critic" else grade_skills)(args.names)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
