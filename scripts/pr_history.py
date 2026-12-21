#!/usr/bin/env python3
"""Shows where recent PRs went wrong (0 LLM tokens). Input for the `retro` skill.

    ./scripts/pr_history.py [--days 7]

Prints NOTHING_TO_LEARN if no review failed, no CI run failed, and no bug was fixed.
"""

from __future__ import annotations

import argparse
import datetime
import json
import re
import subprocess
import sys

from changes import ROOT
from pr_gate import field
from ship import repo_path

KEEP_RE = re.compile(r"^(?:[-*] )?(?:Lesson|After review|Too big because|Rounds? \d)|\bFAIL\b")


def get(path: str) -> dict | list:
    done = subprocess.run(["gh", "api", path], cwd=ROOT, capture_output=True, text=True)
    if done.returncode != 0:
        sys.exit(f"pr_history.py: {done.stderr.strip()}")
    return json.loads(done.stdout)


def since(days: int) -> str:
    now = datetime.datetime.now(datetime.timezone.utc)
    return (now - datetime.timedelta(days=days)).strftime("%Y-%m-%dT%H:%M:%SZ")


def merged_prs(repo: str, start: str) -> list[dict]:
    out = []
    for page in range(1, 11):
        query = f"state=closed&base=develop&sort=updated&direction=desc&per_page=100&page={page}"
        prs = get(f"{repo}/pulls?{query}")
        out += [pr for pr in prs if (pr["merged_at"] or "") >= start]
        # Merging updates a PR, so nothing older can follow.
        if len(prs) < 100 or prs[-1]["updated_at"] < start:
            break
    return sorted(out, key=lambda pr: pr["number"])


def review_failed(body: str) -> bool:
    rounds = re.search(r"round (\d+)", field(body, "Critic") or "")
    return (int(rounds.group(1)) > 1) if rounds else re.search(r"\bFAIL\b", body) is not None


def report(prs: list[dict], failed_runs: list[dict]) -> str:
    """`failed_runs` are CI runs that ended in failure, on PRs and on develop."""
    failed = [pr for pr in prs if review_failed(pr["body"] or "")]
    fixes = [pr for pr in prs if pr["title"].startswith("fix")]
    if not (failed or fixes or failed_runs):
        return f"NOTHING_TO_LEARN: {len(prs)} PRs merged"
    out = [
        f"{len(prs)} PRs merged, {len(failed)} failed their first review, "
        f"{len(fixes)} fixed a bug, {len(failed_runs)} CI runs failed"
    ]
    for pr in prs:
        if pr not in failed and pr not in fixes:
            continue
        out.append(f"\n#{pr['number']} {pr['title']}")
        lines = [ln.strip() for ln in (pr["body"] or "").splitlines() if KEEP_RE.search(ln)]
        out += [f"  {ln[:300]}" for ln in lines]
    if failed_runs:
        out.append("\nFailed CI runs:")
        out += [f"  {run['head_branch']}: {run['display_title']} {run['html_url']}" for run in failed_runs]
    return "\n".join(out)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--days", type=int, default=7)
    start = since(parser.parse_args().days)
    repo = repo_path()
    query = f"status=failure&created=%3E%3D{start}&per_page=100"
    runs = get(f"{repo}/actions/workflows/check.yml/runs?{query}")["workflow_runs"]
    print(report(merged_prs(repo, start), runs))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
