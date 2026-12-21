#!/usr/bin/env python3
"""Classifies the current diff (0 LLM tokens): risk tier, review route, size.

    ./scripts/changes.py             # Tier, reviewer, merge rule, size
    ./scripts/changes.py --packages  # Changed packages plus everything that depends on them
    ./scripts/changes.py --flows     # Apps whose flows.json must run (see run_flows.mjs)

RULES below is the source of truth for path tiers (docs/REVIEW_POLICY.md explains
what each tier means). Content can still raise a tier; it can never lower one.
"""

from __future__ import annotations

import argparse
import json
import os
import pathlib
import re
import subprocess
import sys

from check_hygiene import ROOT, extract_pubspec_dependencies

MAX_FILES = 15
MAX_LINES = 500

# First matching tier wins, highest first. Unmatched files are Tier 2.
RULES: list[tuple[int, list[str]]] = [
    (4, [
        "**/payment*/**", "**/billing/**", "**/checkout/**", "**/pos/**",
        "**/fiscal*/**", "**/auth/**", "**/security/**", "**/crypto/**",
        "**/e2ee/**", "**/migrations/**", "**/integrations/**",
        "packages/realm_auth/**", "packages/realm_vault/**", "packages/realm_crypto/**",
        "docs/CONFIG_AND_SECRETS.md", "scripts/deploy*", "compose*.y*ml", "compose.production*", "**/Caddyfile",
        ".claude/agents/security-auditor.md",
    ]),
    (3, [
        "packages/realm_core/**", "packages/realm_server_kit/**", "packages/*_protocol/**",
        "apps/*_server/**", "**/bloc/**", "**/cubit/**", "**/services/**",
        "**/repositories/**", "**/server/**", "**/db/**", "**/pubspec.*", ".claude/**",
        ".mcp.json", ".github/workflows/**", "docs/REVIEW_POLICY.md", "docs/MODEL_ROUTING.md",
        "scripts/changes.py",
    ]),
    (1, ["**/*.md", ".gitignore", "scripts/check*"]),
]
ROUTES = {
    1: ("skip", "auto-merge once CI passes"),
    2: ("haiku", "auto-merge once CI passes"),
    3: ("sonnet", "auto-merge once CI passes"),
    4: ("opus", "HUMAN SIGN-OFF, do not enable auto-merge"),
}
# Hints that a file outside the Tier 4 paths may still be Tier 4 work.
SENSITIVE_RE = re.compile(
    r"password|passphrase|secret_?key|api_?key|payment|fiscal|\b(?:create|alter|drop)\s+table\b",
    re.IGNORECASE,
)
# A change to one of these can break any package.
GLOBAL_FILES = ("pubspec.yaml", "pubspec.lock", ".flutter-version", "analysis_options.yaml")
# A change to one of these can break any app flow.
FLOW_FILES = (
    "scripts/run_flows.mjs", "scripts/preview_app.mjs", "scripts/changes.py",
    ".github/workflows/check.yml",
)


def glob_to_regex(glob: str) -> re.Pattern[str]:
    out = re.escape(glob).replace(r"\*\*/", "(?:.*/)?").replace(r"\*\*", ".*")
    return re.compile(out.replace(r"\*", "[^/]*") + r"\Z")


COMPILED = [(tier, [glob_to_regex(g) for g in globs]) for tier, globs in RULES]


def tier_of(path: str) -> int:
    for tier, patterns in COMPILED:
        if any(p.match(path) for p in patterns):
            return tier
    return 2


def is_test(path: str) -> bool:
    return "/test/" in path or path.startswith("scripts/test_")


def git(*args: str) -> str:
    return subprocess.run(
        ["git", "-c", "core.quotePath=false", *args],
        cwd=ROOT, check=True, capture_output=True, text=True,
    ).stdout


def merge_base() -> str:
    for ref in (os.environ.get("REALM_BASE"), "origin/develop", "develop"):
        if not ref:
            continue
        try:
            return git("merge-base", ref, "HEAD").strip()
        except subprocess.CalledProcessError:
            continue
    sys.exit("changes.py: no base branch; run `git fetch origin develop` or set REALM_BASE")


def changed_files(base: str) -> dict[str, int]:
    """Path -> changed lines, including uncommitted and untracked files."""
    files: dict[str, int] = {}
    for row in git("diff", "--numstat", "--no-renames", base).splitlines():
        added, deleted, path = row.split("\t", 2)
        files[path] = 0 if added == "-" else int(added) + int(deleted)
    for path in git("ls-files", "--others", "--exclude-standard").splitlines():
        try:
            files[path] = len((ROOT / path).read_text(encoding="utf-8").splitlines())
        except UnicodeDecodeError:
            files[path] = 0
    return files


def affected_packages(paths: list[str], deps: dict[str, set[str]]) -> list[str]:
    """`deps` maps a package dir ("packages/x") to its dependency names."""
    if any(p in GLOBAL_FILES or p.startswith("packages/realm_lints/") for p in paths):
        return sorted(deps)
    hit = {"/".join(p.split("/")[:2]) for p in paths} & deps.keys()
    while True:
        names = {d.split("/")[1] for d in hit}
        more = {d for d, wants in deps.items() if wants & names} - hit
        if not more:
            return sorted(hit)
        hit |= more


def workspace_deps() -> dict[str, set[str]]:
    return {
        str(p.parent.relative_to(ROOT)): extract_pubspec_dependencies(
            p.read_text(encoding="utf-8")
        )
        for base in ("packages", "apps")
        for p in (ROOT / base).glob("*/pubspec.yaml")
    }


def flow_apps(
    paths: list[str], affected: list[str], servers: dict[str, str | None]
) -> list[str]:
    """`servers` maps each app with flows to the server app it runs against."""
    if any(p in FLOW_FILES for p in paths):
        return sorted(servers)
    return sorted(
        app for app, server in servers.items()
        if f"apps/{app}" in affected or f"apps/{server}" in affected
    )


def workspace_flows() -> dict[str, str | None]:
    return {
        p.parent.name: json.loads(p.read_text(encoding="utf-8")).get("server", {}).get("app")
        for p in (ROOT / "apps").glob("*/flows.json")
    }


def sensitive_files(base: str, files: dict[str, int]) -> list[str]:
    hits = []
    for path in files:
        if tier_of(path) == 4 or is_test(path) or not path.endswith((".dart", ".sql")):
            continue
        diff = git("diff", "-U0", base, "--", path)
        added = [ln for ln in diff.splitlines() if ln.startswith("+")]
        if not diff and (ROOT / path).is_file():
            added = (ROOT / path).read_text(encoding="utf-8").splitlines()
        if any(SENSITIVE_RE.search(ln) for ln in added):
            hits.append(path)
    return hits


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--packages", action="store_true")
    parser.add_argument("--flows", action="store_true")
    args = parser.parse_args()

    base = merge_base()
    files = changed_files(base)
    if args.packages or args.flows:
        names = affected_packages(list(files), workspace_deps())
        if args.flows:
            names = flow_apps(list(files), names, workspace_flows())
        print("\n".join(names))
        return 0
    if not files:
        print("No changes.")
        return 0

    tier = max(tier_of(p) for p in files)
    critic, merge = ROUTES[tier]
    if tier == 2 and len(files) < 3:
        critic = "skip"
    top = [p for p in files if tier_of(p) == tier]
    counted = {p: n for p, n in files.items() if p != "pubspec.lock"}
    lines = sum(n for p, n in counted.items() if not is_test(p))
    tests = sum(counted.values()) - lines

    print(f"TIER {tier} | critic: {critic} | merge: {merge}")
    print(f"because: {', '.join(top[:5])}{f' (+{len(top) - 5} more)' if len(top) > 5 else ''}")
    print(f"size: {len(counted)} files, {lines} lines + {tests} test lines")
    warnings = []
    if len(counted) > MAX_FILES or lines > MAX_LINES:
        warnings.append(
            f"TOO BIG: split it (limit {MAX_FILES} files, {MAX_LINES} lines without tests)"
        )
    if sensitive := sensitive_files(base, files):
        warnings.append(
            "MAYBE TIER 4: new lines mention secrets, payments, or tables in "
            + ", ".join(sensitive[:5])
        )
    for warning in warnings:
        prefix = "::warning::" if os.environ.get("GITHUB_ACTIONS") else ""
        print(f"{prefix}{warning}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
