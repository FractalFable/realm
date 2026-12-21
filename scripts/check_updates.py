#!/usr/bin/env python3
"""Read-only report of pinned versions vs. latest releases (0 LLM tokens).

Used by the `update` skill (.claude/skills/update/SKILL.md). Changes nothing.
"""

from __future__ import annotations

import json
import pathlib
import re
import subprocess
import sys
import urllib.request

ROOT = pathlib.Path(__file__).resolve().parent.parent
RELEASES_URL = (
    "https://storage.googleapis.com/flutter_infra_release/releases/"
    "releases_linux.json"
)


def run(*cmd: str) -> str:
    return subprocess.run(
        cmd, cwd=ROOT, check=True, capture_output=True, text=True, timeout=180
    ).stdout


def report_flutter() -> None:
    pinned = (ROOT / ".flutter-version").read_text(encoding="utf-8").strip()
    with urllib.request.urlopen(RELEASES_URL, timeout=30) as response:
        data = json.load(response)
    stable_hash = data["current_release"]["stable"]
    latest = next(
        r
        for r in data["releases"]
        if r["hash"] == stable_hash and r["channel"] == "stable"
    )
    if latest["version"] == pinned:
        print(f"  OK      {pinned}")
        return
    print(
        f"  UPDATE  {pinned} -> {latest['version']} "
        f"(released {latest['release_date'][:10]}, "
        f"Dart {latest.get('dart_sdk_version', '?')})\n"
        f"          linux sha256 {latest['sha256']}"
    )


def report_packages() -> None:
    out = run("flutter", "pub", "outdated", "--json")
    packages = json.loads(out[out.index("{") :])["packages"]

    def version(package: dict, key: str) -> str:
        return (package.get(key) or {}).get("version", "-")

    transitive = 0
    for package in packages:
        for flag, label in (
            ("isCurrentAffectedByAdvisory", "ADVISORY"),
            ("isCurrentRetracted", "RETRACTED"),
            ("isDiscontinued", "DISCONTINUED"),
        ):
            if package.get(flag):
                print(f"  {label} {package['package']} ({package['kind']})")
        current, upgradable, resolvable, latest = (
            version(package, key)
            for key in ("current", "upgradable", "resolvable", "latest")
        )
        if package["kind"] not in ("direct", "dev"):
            transitive += current != upgradable
            continue
        if current == latest:
            continue
        if resolvable == current:
            label, target, note = "HELD", latest, " (blocked by another package)"
        elif resolvable != upgradable:
            label, target, note = "MAJOR", resolvable, " (needs a pubspec.yaml edit)"
        else:
            label, target, note = "UPDATE", resolvable, ""
        if label != "HELD" and target != latest:
            note += f" (latest is {latest})"
        print(f"  {label:<7} {package['package']} {current} -> {target}{note}")
    print(f"  plus {transitive} transitive packages with a compatible update")


def report_actions() -> None:
    uses: set[tuple[str, str]] = set()
    for workflow in sorted((ROOT / ".github" / "workflows").glob("*.y*ml")):
        uses |= set(
            re.findall(
                r"uses:\s*([\w.-]+/[\w.-]+)@(\S+)",
                workflow.read_text(encoding="utf-8"),
            )
        )
    for repo, pinned in sorted(uses):
        refs = run("git", "ls-remote", "--tags", f"https://github.com/{repo}")
        majors = [int(m) for m in re.findall(r"refs/tags/v(\d+)(?:\.\d+)*$", refs, re.M)]
        latest = f"v{max(majors)}" if majors else "?"
        label = "OK" if pinned.split(".")[0] == latest else "UPDATE"
        change = pinned if label == "OK" else f"{pinned} -> {latest}"
        print(f"  {label:<7} {repo} {change}")


def report_models() -> None:
    text = (ROOT / "docs" / "MODEL_ROUTING.md").read_text(encoding="utf-8")
    verified = re.search(r"Last verified: ([\d-]+)", text)
    for alias, model_id in re.findall(r"^\| `(\w+)` \| `([^`]+)`", text, re.M):
        print(f"  PINNED  {alias} = {model_id}")
    print(f"  last verified {verified.group(1) if verified else '?'}; compare online")


def main() -> int:
    failed = False
    for title, report in (
        ("Flutter SDK (.flutter-version)", report_flutter),
        ("Dart/Flutter packages (pubspec.lock)", report_packages),
        ("GitHub Actions (.github/workflows)", report_actions),
        ("AI models (docs/MODEL_ROUTING.md)", report_models),
    ):
        print(title)
        try:
            report()
        except Exception as error:  # Keep reporting the other groups.
            failed = True
            print(f"  FAILED  {type(error).__name__}: {error}")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
