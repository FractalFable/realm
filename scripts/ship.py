#!/usr/bin/env python3
"""Turns the current branch into a checked PR that merges itself when CI passes.

    ./scripts/ship.py --title "feat: add x" --body /tmp/pr.md [--branch <remote>] [--no-merge]

Rebases on develop, checks that no open PR takes the same migration number, runs pr_gate.py and check.sh
(without the tests, if `check.sh --changed` has passed with the same files), pushes, opens or updates the PR,
and enables auto-merge. Stops at the first problem; safe to run again.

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

import reserved_names
from changes import ROOT, changed_files, classify, merge_base, was_tested
from pr_gate import is_tier_4

TITLE_RE = re.compile(r"(feat|fix|chore|docs|refactor|test|perf|ci)(\([\w-]+\))?!?: \S")
MIGRATION_RE = re.compile(r"(.*/migrations/\d{4})_[^/]*\.sql\Z")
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


def migration_clashes(mine: list[str], own: int | None, open_prs: dict[int, list[str]]) -> list[str]:
    """New migrations whose number another open PR takes too. `open_prs` maps PRs to added files.

    If this PR already took it on GitHub as well, the one that opened first keeps it.

    Each branch passes its own tests, but `develop` would not start with both.
    """
    def number_of(path: str) -> str | None:
        match = MIGRATION_RE.match(path)
        return match and match[1]

    numbers = {number_of(path) for path in mine} - {None}
    taken = {number_of(path) for path in open_prs.get(own, [])}
    return [
        f"PR {pr} already adds {path}"
        for pr, paths in sorted(open_prs.items()) if pr != own
        for path in paths if number_of(path) in numbers and (pr < (own or pr + 1) or number_of(path) not in taken)
    ]


def merged_clashes(mine: list[str], merged: list[str]) -> list[str]:
    """New migrations whose number a file on `develop` has by now."""
    names = {match[1]: path for path in merged if (match := MIGRATION_RE.match(path))}
    return [
        f"develop already has {names[match[1]]}"
        for path in mine
        if (match := MIGRATION_RE.match(path)) and names.get(match[1], path) != path
    ]


def check_migrations(pulls: str, own: int | None) -> None:
    added = git("diff", "--name-only", "--no-renames", "--diff-filter=A", "origin/develop...HEAD").splitlines()
    if not any(MIGRATION_RE.match(path) for path in added):
        return
    open_prs = {
        pr["number"]: [
            f["filename"] for f in api(f"{pulls}/{pr['number']}/files?per_page=100") if f["status"] == "added"
        ]
        for pr in api(f"{pulls}?state=open&base=develop&per_page=100")
        if pr["number"] == own or not pr["draft"]
    }
    git("fetch", "-q", "origin", "develop")
    merged = git("ls-tree", "-r", "--name-only", "origin/develop").splitlines()
    if clashes := merged_clashes(added, merged) + migration_clashes(added, own, open_prs):
        stop(
            "\n".join(clashes)
            + "\nOnce that has merged, give yours the next free number and ship again"
        )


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
    parser.add_argument("--no-merge", action="store_true", help="leave the merge to the owner")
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
    if found := reserved_names.text_problems("title or branch name", f"{args.title}\n{branch}"):
        stop("\n".join(found))
    repo = repo_path()
    owner = repo.split("/")[1]
    pulls = f"{repo}/pulls"

    open_prs = api(f"{pulls}?state=open&head={owner}:{branch}")
    if open_prs and open_prs[0]["title"] != args.title:
        stop(f"PR {open_prs[0]['number']} is still open on {branch}; ship this after it merges")
    if open_prs and open_prs[0]["base"]["ref"] != "develop":
        stop(f"PR {open_prs[0]['number']} does not target develop")
    tip = replaceable_tip(pulls, owner, branch)

    tested = was_tested(git("rev-parse", "HEAD^{tree}"))  # Before the rebase brings what others merged.
    rebase()
    files = changed_files(merge_base())
    if not files:
        stop("nothing to ship: develop already has these changes")
    check_migrations(pulls, open_prs[0]["number"] if open_prs else None)
    run("flutter", "pub", "get")
    if git("status", "--porcelain"):
        stop("`flutter pub get` changed files; commit them")
    run("./scripts/pr_gate.py", str(body))  # So that a wrong line in the text does not wait for the tests.
    # CI runs every test on the merged result anyway, so the same change is not tested here twice.
    print(run("./scripts/check.sh", "--quiet", "--static" if tested else "--changed").stdout.strip())
    # Again, because the tests take minutes, and another PR can open or merge meanwhile, or the text change.
    print(run("./scripts/pr_gate.py", str(body)).stdout.strip())
    check_migrations(pulls, open_prs[0]["number"] if open_prs else None)
    run("./scripts/reserved_names.py", "--unpushed")  # Every commit, because all of them get public.

    report = classify(files)
    tier = 4 if is_tier_4(report, body.read_text(encoding="utf-8")) else report.tier
    if args.no_merge and open_prs and open_prs[0]["auto_merge"]:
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

    if args.no_merge:
        print(f"SHIP_OK: Tier {tier}, waits for the owner to merge. Report the link.")
        return 0
    set_auto_merge(repo, pr["number"], on=True)
    print(f"SHIP_OK: Tier {tier}, merges itself once CI passes")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
