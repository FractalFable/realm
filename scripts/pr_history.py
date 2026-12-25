#!/usr/bin/env python3
"""Shows where recent PRs went wrong (0 LLM tokens). Input for the `retro` skill.

    ./scripts/pr_history.py [--days 7]                     # Counts per cause, tests that fail at random, slow jobs
    ./scripts/pr_history.py [--days 7] --details <cause>   # What the PRs with this cause say about it

A PR names its cause in its `Cause:` line (see CAUSES in pr_gate.py); one without
that line counts as `unnamed`. `--details fixes` lists the PRs that fixed a bug.
Prints NOTHING_TO_LEARN if no review failed, no CI run failed, no job passed only
on a re-run or came near its time limit, and no bug was fixed.
"""

from __future__ import annotations

import argparse
import collections
import datetime
import json
import re
import subprocess
import sys

from changes import ROOT
from pr_gate import CAUSES, causes, field
from ship import repo_path

KEEP_RE = re.compile(r"^(?:[-*] )?(?:Lesson|After review|Too big because|Rounds? \d)|\bFAIL\b")
SLOW_MINUTES = 15  # Jobs in check.yml stop at 20.
NOT_TESTS = ("check", "gate")  # A re-run of these follows an edit of the PR's text.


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


def ci_runs(repo: str, start: str, status: str) -> list[dict]:
    out = []
    for page in range(1, 11):
        query = f"status={status}&created=%3E%3D{start}&per_page=100&page={page}"
        runs = get(f"{repo}/actions/workflows/check.yml/runs?{query}")["workflow_runs"]
        out += runs
        if len(runs) < 100:
            break
    return out


def passed_on_rerun(repo: str, passed: list[dict]) -> list[str]:
    """Jobs that failed and then passed on the same commit: they fail at random."""
    out = []
    for run in passed:
        for attempt in range(1, run["run_attempt"]):
            jobs = get(f"{repo}/actions/runs/{run['id']}/attempts/{attempt}/jobs?per_page=100")["jobs"]
            out += [
                f"{job['name']}: {run['display_title']} {job['html_url']}"
                for job in jobs
                if job["conclusion"] in ("failure", "cancelled", "timed_out") and job["name"] not in NOT_TESTS
            ]
    return out


def slow_jobs(jobs: list[dict]) -> list[str]:
    def minutes(job: dict) -> float:
        start, end = (datetime.datetime.fromisoformat(job[k]) for k in ("started_at", "completed_at"))
        return (end - start).total_seconds() / 60

    return [
        f"{job['name']}: {minutes(job):.0f} minutes"
        for job in jobs
        if job["completed_at"] and minutes(job) >= SLOW_MINUTES
    ]


def review_failed(body: str) -> bool:
    rounds = re.search(r"round (\d+)", field(body, "Critic") or "")
    return (int(rounds.group(1)) > 1) if rounds else re.search(r"\bFAIL\b", body) is not None


def by_cause(prs: list[dict]) -> dict[str, list[dict]]:
    """PRs whose first review failed, under each cause they name; most frequent first."""
    out = collections.defaultdict(list)
    for pr in prs:
        body = pr["body"] or ""
        if review_failed(body):
            for cause in causes(body) or ["unnamed"]:
                out[cause].append(pr)
    return dict(sorted(out.items(), key=lambda item: (-len(item[1]), item[0])))


def bug_fixes(prs: list[dict]) -> list[dict]:
    return [pr for pr in prs if pr["title"].startswith("fix")]


def report(
    prs: list[dict], failed_runs: list[dict], reruns: list[str] = (), slow: list[str] = (),
) -> str:
    """`failed_runs` are CI runs that ended in failure, on PRs and on develop."""
    failed = [pr for pr in prs if review_failed(pr["body"] or "")]
    fixes = bug_fixes(prs)
    if not (failed or fixes or failed_runs or reruns or slow):
        return f"NOTHING_TO_LEARN: {len(prs)} PRs merged"
    out = [
        f"{len(prs)} PRs merged, {len(failed)} failed their first review, "
        f"{len(fixes)} fixed a bug, {len(failed_runs)} CI runs failed"
    ]
    if failed:
        out.append("\nWhy first reviews failed (`--details <cause>` shows the lessons):")
    for cause, group in by_cause(prs).items():
        numbers = " ".join(f"#{pr['number']}" for pr in group[-8:])
        out.append(f"  {len(group)} {cause}: {'... ' if len(group) > 8 else ''}{numbers}")
    for title, lines in (
        ("Bugs fixed after a merge:", [f"#{pr['number']} {pr['title']}" for pr in fixes]),
        ("Failed, then passed on a re-run, so random:", reruns),
        (f"Took {SLOW_MINUTES} minutes or more of 20:", slow),
        ("Failed CI runs:", [f"{r['head_branch']}: {r['display_title']} {r['html_url']}" for r in failed_runs]),
    ):
        if lines:
            out += [f"\n{title}", *(f"  {line}" for line in lines)]
    return "\n".join(out)


def details(prs: list[dict]) -> str:
    out = []
    for pr in prs:
        out.append(f"\n#{pr['number']} {pr['title']}")
        lines = [ln.strip() for ln in (pr["body"] or "").splitlines() if KEEP_RE.search(ln)]
        out += [f"  {ln[:300]}" for ln in lines]
    return "\n".join(out).strip() or "No PRs."


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--days", type=int, default=7)
    parser.add_argument("--details", choices=[*CAUSES, "unnamed", "fixes"], metavar="CAUSE")
    args = parser.parse_args()
    start = since(args.days)
    repo = repo_path()
    prs = merged_prs(repo, start)
    if args.details:
        print(details(bug_fixes(prs) if args.details == "fixes" else by_cause(prs).get(args.details, [])))
        return 0
    passed = ci_runs(repo, start, "success")
    latest = next((run for run in passed if run["head_branch"] == "develop"), None)
    jobs = get(f"{repo}/actions/runs/{latest['id']}/jobs?per_page=100")["jobs"] if latest else []
    print(report(prs, ci_runs(repo, start, "failure"), passed_on_rerun(repo, passed), slow_jobs(jobs)))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
