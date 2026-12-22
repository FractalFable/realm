#!/usr/bin/env python3
"""Turns the current branch into a checked PR that merges itself when CI passes.

    ./scripts/ship.py --title "feat: add x" --body /tmp/pr.md [--branch <remote>] [--no-merge]

Rebases on develop, runs check.sh and pr_gate.py, pushes, opens or updates the PR,
and enables auto-merge for Tier 1-3 (changes to the agents' rules wait for the owner). Stops at the first problem; safe to run again.

Stacked work: keep one commit per PR, each on its own local branch on top of the
last. Ship the first; after it merges, check out the next and ship that. The rebase
drops commits that are already merged. `--branch` pushes them all to one remote
branch, for sessions that may push only to one.
"""

from __future__ import annotations

import argparse
import json
import os
import pathlib
import re
import subprocess
import sys

from changes import ROOT, changed_files, classify, merge_base
from pr_gate import is_tier_4

TITLE_RE = re.compile(r"(feat|fix|chore|docs|refactor|test|perf|ci)(\([\w-]+\))?!?: \S")
REMOTE_RE = re.compile(r"[/:]([\w.-]+)/([\w.-]+?)(?:\.git)?/?\Z")


def stop(message: str) -> None:
    sys.exit(f"SHIP_FAILED: {message}")


def run(*cmd: str, check: bool = True) -> subprocess.CompletedProcess[str]:
    result = subprocess.run(cmd, cwd=ROOT, capture_output=True, text=True)
    if check and result.returncode != 0:
        output = (result.stdout + result.stderr).strip().splitlines()
        stop(f"{' '.join(cmd[:3])}\n" + "\n".join(output[-20:]))
    return result


def git(*args: str) -> str:
    return run("git", *args).stdout.strip()


def api(path: str, *args: str) -> dict | list:
    return json.loads(run("gh", "api", path, *args).stdout or "{}")


def repo_path() -> str:
    """API path of this repository, e.g. `repos/owner/name`."""
    owner, name = REMOTE_RE.search(git("remote", "get-url", "origin")).groups()
    return f"repos/{owner}/{name}"


def rebase() -> None:
    git("fetch", "-q", "origin", "develop")
    result = run("git", "rebase", "-q", "origin/develop", check=False)
    if result.returncode != 0:
        files = git("diff", "--name-only", "--diff-filter=U")
        run("git", "rebase", "--abort", check=False)
        stop(f"conflicts with develop, rebase by hand:\n{files or result.stderr.strip()}")


def replaceable_tip(pulls: str, owner: str, branch: str) -> str:
    """Remote tip of `branch` ("" if new). Stops if replacing it could lose commits."""
    tip = git("ls-remote", "origin", f"refs/heads/{branch}").split("\t")[0]
    if not tip:
        return ""
    included = run("git", "merge-base", "--is-ancestor", tip, "HEAD", check=False).returncode == 0
    # An earlier tip of this very branch, before an amend or rebase. HEAD's own log
    # won't do: it also lists other agents' branches that were only checked out.
    local = git("branch", "--show-current")
    own = bool(local) and tip in git("log", "-g", "--format=%H", f"refs/heads/{local}").split()
    if not included and not own:
        closed = api(f"{pulls}?state=closed&head={owner}:{branch}&per_page=100")
        if not any(pr["merged_at"] and pr["head"]["sha"] == tip for pr in closed):
            stop(f"origin/{branch} has commits that are not in this branch; merge them first")
    return tip


def required_checks(repo: str) -> set[str]:
    return {
        check["context"]
        for rule in api(f"{repo}/rules/branches/develop")
        if rule["type"] == "required_status_checks"
        for check in rule["parameters"]["required_status_checks"]
    }


def set_auto_merge(repo: str, number: int, on: bool) -> None:
    if on and "check" not in required_checks(repo):
        stop(f"develop does not require `check`, so PR {number} would merge unchecked; left open")
    # This route exists only in Claude Code cloud sessions, where `gh pr` is refused.
    route = ("gh", "api", f"{repo}/pulls/{number}/ccr/auto_merge", "-X")
    cloud = (*route, "PUT", "-f", "merge_method=squash") if on else (*route, "DELETE")
    if run(*cloud, check=False).returncode != 0:
        run("gh", "pr", "merge", str(number), *(("--auto", "--squash") if on else ("--disable-auto",)))


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--title", required=True)
    parser.add_argument("--body", required=True, type=pathlib.Path)
    parser.add_argument("--branch", help="remote branch (default: the current branch name)")
    parser.add_argument("--no-merge", action="store_true", help="leave the merge to a human")
    args = parser.parse_args()

    if not TITLE_RE.match(args.title):
        stop("the title must be a conventional commit, e.g. `feat: add x`")
    body = args.body.resolve(strict=True)
    os.environ["REALM_BASE"] = "origin/develop"  # Judge the diff that the PR will show.
    if git("status", "--porcelain"):
        stop("commit your changes first")
    branch = args.branch or git("branch", "--show-current")
    if branch in ("", "develop", "staging", "production"):
        stop("check out a feature branch, or pass --branch")
    repo = repo_path()
    owner = repo.split("/")[1]
    pulls = f"{repo}/pulls"

    open_prs = api(f"{pulls}?state=open&head={owner}:{branch}")
    if open_prs and open_prs[0]["title"] != args.title:
        stop(f"PR {open_prs[0]['number']} is still open on {branch}; ship this after it merges")
    if open_prs and open_prs[0]["base"]["ref"] != "develop":
        stop(f"PR {open_prs[0]['number']} does not target develop")
    tip = replaceable_tip(pulls, owner, branch)

    rebase()
    files = changed_files(merge_base())
    if not files:
        stop("nothing to ship: develop already has these changes")
    run("flutter", "pub", "get")
    if git("status", "--porcelain"):
        stop("`flutter pub get` changed files; commit them")
    print(run("./scripts/check.sh", "--quiet", "--changed").stdout.strip())
    print(run("./scripts/pr_gate.py", str(body)).stdout.strip())

    report = classify(files)
    tier = 4 if is_tier_4(report, body.read_text(encoding="utf-8")) else report.tier
    # Without the required `guard` check, nothing would hold a protected change back.
    unguarded = bool(report.protected) and "guard" not in required_checks(repo)
    by_human = args.no_merge or tier == 4 or unguarded
    if by_human and open_prs and open_prs[0]["auto_merge"]:
        set_auto_merge(repo, open_prs[0]["number"], on=False)  # Before the push, so it can't race.
    git(
        "push", "-q", f"--force-with-lease=refs/heads/{branch}:{tip}",
        "origin", f"HEAD:refs/heads/{branch}",
    )
    fields = ("-f", f"title={args.title}", "-F", f"body=@{body}")
    if open_prs:
        pr = api(f"{pulls}/{open_prs[0]['number']}", "-X", "PATCH", *fields)
    else:
        pr = api(pulls, *fields, "-f", f"head={branch}", "-f", "base=develop")
    print(f"PR {pr['number']}: {pr['html_url']}")

    if by_human:
        print(f"SHIP_OK: Tier {tier}, waits for a human to merge. Report the link.")
        return 0
    set_auto_merge(repo, pr["number"], on=True)
    approval = " and the owner approves the guard run" if report.protected else ""
    print(f"SHIP_OK: Tier {tier}, merges itself once CI passes{approval}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
