#!/usr/bin/env python3
"""Classifies the current diff (0 LLM tokens): risk tier, review route, size.

    ./scripts/changes.py             # Tier, reviewer, merge rule, size
    ./scripts/changes.py --packages  # Changed packages plus everything that depends on them
    ./scripts/changes.py --shard 1/4 # One of four equal shares of all packages, for CI
    ./scripts/changes.py --test-files packages/x#1/3 # The test files of one part of a package
    ./scripts/changes.py --flows     # Apps whose flows.json must run (see run_flows.mjs)
    ./scripts/changes.py --releases  # Apps whose release build must run, as JSON for CI
    ./scripts/changes.py --fingerprint  # Id of the committed diff, for the PR's Critic line

RULES below is the source of truth for path tiers (docs/REVIEW_POLICY.md explains
what each tier means). Content can still raise a tier; it can never lower one.
"""

from __future__ import annotations

import argparse
import dataclasses
import json
import os
import pathlib
import re
import subprocess
import sys
import tempfile

from check_hygiene import ROOT, extract_pubspec_dependencies

MAX_FILES = 30
MAX_LINES = 1200

# First matching tier wins, highest first. Unmatched files are Tier 2.
RULES: list[tuple[int, list[str]]] = [
    (4, [
        "**/payment*/**", "**/billing/**", "**/checkout/**", "**/pos/**",
        "**/fiscal*/**", "**/auth/**", "**/security/**", "**/crypto/**",
        "**/e2ee/**", "**/migrations/**", "**/integrations/**",
        "packages/realm_auth/**", "packages/realm_vault/**", "packages/realm_crypto/**",
        "packages/realm_web_push/**", "packages/realm_llm/**",
        "docs/CONFIG_AND_SECRETS.md", "scripts/deploy*", "compose*.y*ml", "compose.production*", "**/Caddyfile",
        "deploy/**",
        ".claude/agents/security-auditor.md",
    ]),
    (3, [
        "packages/realm_core/**", "packages/realm_server_kit/**", "packages/*_protocol/**",
        # Each rule and effect meets all others, and a wrong one ruins a match.
        "packages/corsair_core/lib/**",
        "apps/*_server/**", "**/bloc/**", "**/cubit/**", "**/services/**",
        "**/repositories/**", "**/server/**", "**/db/**", "**/pubspec.*", ".claude/**",
        ".mcp.json", ".github/**", "docs/REVIEW_POLICY.md", "docs/MODEL_ROUTING.md",
        # What judges the agents' work: a change always gets a review.
        "scripts/changes.py", "scripts/pr_gate.py", "scripts/ship.py", "scripts/check.sh",
        "scripts/check_hygiene.py", "scripts/reserved_names.*", ".githooks/**", "scripts/run_flows.mjs", "scripts/preview_app.mjs",
        "scripts/run_order_e2e.mjs", "scripts/run_online_e2e.mjs", "scripts/test_deploy*", "scripts/test_install.sh", "scripts/release_bundle.py", "scripts/play_corsair_match.mjs", "scripts/write_grimoire_notes.mjs", "scripts/test_offline_worker.mjs", "scripts/evals.py", "scripts/post_edit_format.sh", "evals/**",
    ]),
    (1, ["**/*.md", ".gitignore", "scripts/check_updates.py"]),
]
ROUTES = {
    1: ("skip", "auto-merge once CI passes"),
    2: ("haiku", "auto-merge once CI passes"),
    3: ("sonnet", "auto-merge once CI passes"),
    4: ("opus", "auto-merge once CI passes"),
}
# Hints that a file outside the Tier 4 paths may still be Tier 4 work.
SENSITIVE_RE = re.compile(
    r"password|passphrase|client_?secret|(?:secret|api|private)_?key|(?:access|refresh|bearer)_?token|payment|fiscal|\b(?:create|alter|drop)\s+table\b",
    re.IGNORECASE,
)
# A change to one of these can break any package.
GLOBAL_FILES = ("pubspec.yaml", "pubspec.lock", ".flutter-version", "analysis_options.yaml")
# For `--shard`: seconds on a CI machine that tests three packages at once. The `tests`
# jobs print the time of each package; correct these when the shares drift apart. What
# has the machine for itself, as corsair_core and the static checks, counts about double.
SLOW_TESTS = {
    "packages/corsair_table": 750, "apps/tavern_server": 310, "packages/corsair_core": 250,
    "apps/corsair": 220, "apps/corsair_server": 170, "packages/corsair_lobby": 125,
    "packages/corsair_looks": 120, "apps/tavern_staff": 107, "packages/corsair_voyage": 105,
    "packages/corsair_vision": 100, "packages/grimoire_vault": 98, "packages/corsair_catalog": 76,
    "packages/corsair_decks": 62, "packages/corsair_meta": 61, "packages/corsair_review": 61,
}
# A package that alone takes longer than a share should: into how many parts its test
# files are split. Each part is written as `packages/x#1/3`.
SPLIT_TESTS = {"packages/corsair_table": 3}
STATIC_SECONDS = 120
# A change to one of these can break any app flow.
FLOW_FILES = (
    "scripts/run_flows.mjs", "scripts/run_order_e2e.mjs", "scripts/run_online_e2e.mjs", "scripts/preview_app.mjs",
    "scripts/changes.py",
    ".github/workflows/check.yml",
)

# What only a release build tests: ARM, the packed files, and the scripts outside the
# repository's folders. Code of the apps is left to the other jobs, which are faster.
RELEASE_FILES = (
    "pubspec.yaml", "pubspec.lock", ".flutter-version",
    ".github/workflows/release.yml", ".github/workflows/release_build.yml",
    "deploy/install.sh", "scripts/release_bundle.py", "scripts/test_install.sh",
)
# The same for one app, besides its folder in deploy/: its test and what that runs.
RELEASE_SCRIPTS = {
    "corsair": ("scripts/test_deploy_corsair.sh", "scripts/play_corsair_match.mjs"),
    "grimoire": (
        "scripts/test_deploy_grimoire.sh", "scripts/write_grimoire_notes.mjs",
        "scripts/test_offline_worker.mjs",
    ),
    "tavern": ("scripts/test_deploy.sh", "scripts/run_order_e2e.mjs"),
}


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


def is_generated(path: str) -> bool:
    """Not counted in the size: nobody writes or reviews these by hand."""
    return path == "pubspec.lock" or (path.startswith("evals/") and path.endswith(".patch"))


def git(*args: str) -> str:
    return subprocess.run(
        ["git", "-c", "core.quotePath=false", *args],
        cwd=ROOT, check=True, capture_output=True, text=True,
    ).stdout


def working_tree() -> str:
    """Id of all files as they are now. Committing them as they are keeps it."""
    with tempfile.TemporaryDirectory() as folder:
        env = {**os.environ, "GIT_INDEX_FILE": str(pathlib.Path(folder) / "index")}
        for args in (["read-tree", "HEAD"], ["add", "--all"]):
            subprocess.run(["git", *args], cwd=ROOT, check=True, capture_output=True, env=env)
        done = subprocess.run(["git", "write-tree"], cwd=ROOT, check=True, capture_output=True, text=True, env=env)
    return done.stdout.strip()


def tested_trees() -> pathlib.Path:
    return pathlib.Path(git("rev-parse", "--path-format=absolute", "--git-dir").strip()) / "realm-tested"


def mark_tested(tree: str) -> None:
    path = tested_trees()
    before = path.read_text(encoding="utf-8").split() if path.exists() else []
    path.write_text("\n".join([*before[-19:], tree]) + "\n", encoding="utf-8")


def was_tested(tree: str) -> bool:
    """Whether `check.sh --changed` has passed with exactly these files."""
    path = tested_trees()
    return path.exists() and tree in path.read_text(encoding="utf-8").split()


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


def test_seconds(deps: dict[str, set[str]]) -> dict[str, int]:
    """Rough time to test each package. Only the balance of the shares depends on it."""
    return {p: SLOW_TESTS.get(p, 25 if "flutter" in names else 8) for p, names in deps.items()}


def split(seconds: dict[str, int]) -> dict[str, int]:
    """The same with the parts of each package in SPLIT_TESTS in its place."""
    out = {}
    for package, time in seconds.items():
        parts = SPLIT_TESTS.get(package, 1)
        names = [package] if parts == 1 else [f"{package}#{i + 1}/{parts}" for i in range(parts)]
        out.update({name: time // parts for name in names})
    return out


def part_files(sizes: dict[str, int], index: int, count: int) -> list[str]:
    """Part `index` (from 1) of `count`. Every file is in exactly one part, and a long one counts more."""
    parts: list[list[str]] = [[] for _ in range(count)]
    load = [0] * count
    for path in sorted(sizes, key=lambda p: (-sizes[p], p)):
        lightest = load.index(min(load))
        parts[lightest].append(path)
        load[lightest] += sizes[path]
    return sorted(parts[index - 1])


def test_files(part: str) -> list[str]:
    """Test files of a part such as `packages/x#1/3`, from the folder of its package."""
    package, _, share = part.partition("#")
    folder = ROOT / package
    sizes = {str(p.relative_to(folder)): p.stat().st_size for p in (folder / "test").rglob("*_test.dart")}
    return part_files(sizes, *shard_arg(share))


def shard(seconds: dict[str, int], index: int, count: int) -> list[str]:
    """Share `index` (from 1) of `count`. Every package is in exactly one share."""
    shares: list[list[str]] = [[] for _ in range(count)]
    load = [STATIC_SECONDS] + [0] * (count - 1)  # share 1 also formats, analyzes, and lints
    for package in sorted(seconds, key=lambda p: (-seconds[p], p)):
        lightest = load.index(min(load))
        shares[lightest].append(package)
        load[lightest] += seconds[package]
    return shares[index - 1]


def shard_arg(value: str) -> tuple[int, int]:
    match = re.fullmatch(r"([1-9]\d*)/([1-9]\d*)", value)
    if not match or int(match[1]) > int(match[2]):
        raise argparse.ArgumentTypeError(f"{value!r} is not a share such as 1/3")
    return int(match[1]), int(match[2])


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


def release_apps(paths: list[str]) -> list[str]:
    if any(p in RELEASE_FILES for p in paths):
        return sorted(RELEASE_SCRIPTS)
    return sorted(
        app for app, scripts in RELEASE_SCRIPTS.items()
        if any(p in scripts or (p.startswith(f"deploy/{app}/") and not p.endswith(".md")) for p in paths)
    )


def sensitive_files(base: str, files: dict[str, int]) -> list[str]:
    hits = []
    for path in files:
        if tier_of(path) == 4 or is_test(path) or not path.endswith((".dart", ".sql")):
            continue
        diff = git("diff", "-U0", base, "--", path)
        added = [ln for ln in diff.splitlines() if ln.startswith("+") and not ln.startswith("+++ ")]
        if not diff and (ROOT / path).is_file():
            added = (ROOT / path).read_text(encoding="utf-8").splitlines()
        if any(SENSITIVE_RE.search(ln) for ln in added):
            hits.append(path)
    return hits


def fingerprint(base: str) -> str:
    """Id of the committed diff. Survives a rebase; changes with any edit."""
    # Bytes: as text, Windows would turn each line end into two characters, and the
    # id would not be the one that CI gets.
    diff = subprocess.run(
        [
            "git", "-c", "core.quotePath=false", "diff", "--no-ext-diff", "--no-color", "--no-renames",
            "--full-index", "--binary", "-U3", base, "HEAD",
        ],
        cwd=ROOT, check=True, capture_output=True,
    ).stdout
    out = subprocess.run(
        ["git", "patch-id", "--verbatim"],  # --stable alone ignores indentation
        cwd=ROOT, input=diff, check=True, capture_output=True,
    ).stdout.decode()
    return out[:12]


@dataclasses.dataclass(frozen=True)
class Report:
    tier: int
    critic: str
    merge: str
    because: list[str]
    files: int
    lines: int
    test_lines: int

    @property
    def too_big(self) -> bool:
        return self.files > MAX_FILES or self.lines > MAX_LINES


def classify(files: dict[str, int]) -> Report:
    tier = max(tier_of(p) for p in files)
    critic, merge = ROUTES[tier]
    if tier == 2 and len(files) < 3:
        critic = "skip"
    counted = {p: n for p, n in files.items() if not is_generated(p)}
    lines = sum(n for p, n in counted.items() if not is_test(p))
    return Report(
        tier=tier,
        critic=critic,
        merge=merge,
        because=[p for p in files if tier_of(p) == tier],
        files=len(counted),
        lines=lines,
        test_lines=sum(counted.values()) - lines,
    )


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--packages", action="store_true")
    parser.add_argument("--flows", action="store_true")
    parser.add_argument("--releases", action="store_true")
    parser.add_argument("--fingerprint", action="store_true")
    parser.add_argument("--shard", type=shard_arg, metavar="I/N")
    parser.add_argument("--tree", action="store_true", help="id of all files as they are now")
    parser.add_argument("--tested", metavar="TREE", help="for check.sh: these files have passed")
    parser.add_argument("--test-files", metavar="PACKAGE#I/N")
    args = parser.parse_args()

    if args.shard:
        print("\n".join(shard(split(test_seconds(workspace_deps())), *args.shard)))
        return 0
    if args.tree:
        print(working_tree())
        return 0
    if args.tested:
        mark_tested(args.tested)
        return 0
    if args.test_files:
        print("\n".join(test_files(args.test_files)))
        return 0
    base = merge_base()
    if args.fingerprint:
        if git("status", "--porcelain"):
            sys.exit("changes.py: commit first; the fingerprint covers committed work only")
        print(fingerprint(base))
        return 0
    files = changed_files(base)
    if args.releases:
        print(json.dumps(release_apps(list(files))))
        return 0
    if args.packages or args.flows:
        names = affected_packages(list(files), workspace_deps())
        if args.flows:
            names = flow_apps(list(files), names, workspace_flows())
        print("\n".join(names))
        return 0
    if not files:
        print("No changes.")
        return 0

    r = classify(files)
    more = f" (+{len(r.because) - 5} more)" if len(r.because) > 5 else ""
    print(f"TIER {r.tier} | critic: {r.critic} | merge: {r.merge}")
    print(f"because: {', '.join(r.because[:5])}{more}")
    print(f"size: {r.files} files, {r.lines} lines + {r.test_lines} test lines")
    warnings = []
    if r.too_big:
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
