#!/usr/bin/env python3
"""Creates a workspace package that already follows Realm's conventions (0 LLM tokens).

    ./scripts/new_package.py tavern_menu "Tavern menu browsing for guests." --flutter
    ./scripts/new_package.py tavern_protocol "Tavern DTOs and endpoints." --deps realm_protocol

Flutter feature packages get flutter_bloc, material_ui, and realm_ui. Then run
`flutter pub get`, and fill in the TODO lines in the new AGENTS.md.
"""

from __future__ import annotations

import argparse
import json
import re
import sys

from changes import tier_of
from check_hygiene import ROOT, extract_pubspec_dependencies

FLUTTER_DEPS = ["flutter_bloc", "material_ui", "realm_ui"]


def known_constraints() -> dict[str, str]:
    """Package -> version constraint already used somewhere in the workspace."""
    found: dict[str, str] = {}
    for pubspec in sorted(ROOT.glob("*/*/pubspec.yaml")):
        text = pubspec.read_text(encoding="utf-8")
        for name in extract_pubspec_dependencies(text):
            if match := re.search(rf"^  {name}: (\S.*)$", text, re.MULTILINE):
                found[name] = match.group(1)
        version = re.search(r"^version: (\S+)$", text, re.MULTILINE)
        if version and pubspec.parent.parent.name == "packages":
            found[pubspec.parent.name] = f"^{version.group(1)}"
    return found


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("name")
    parser.add_argument("description")
    parser.add_argument("--flutter", action="store_true", help="feature package with UI")
    parser.add_argument("--deps", nargs="*", default=[], help="extra dependencies")
    args = parser.parse_args()

    if not re.fullmatch(r"(realm|[a-z][a-z0-9]*)_[a-z0-9_]+", args.name):
        parser.error("name must look like realm_<thing> or <app>_<thing>")
    target = ROOT / "packages" / args.name
    if target.exists():
        parser.error(f"packages/{args.name} already exists")

    constraints = known_constraints()
    deps = sorted({"meta", *args.deps, *(FLUTTER_DEPS if args.flutter else [])})
    if unknown := [d for d in deps if d not in constraints]:
        parser.error(
            f"no version known for {', '.join(unknown)}; create the package first, "
            f"then run: dart pub -C packages/{args.name} add {' '.join(unknown)}"
        )

    lines = [
        f"name: {args.name}", f"description: {json.dumps(args.description, ensure_ascii=False)}", "version: 0.1.0",
        "publish_to: none", "", "environment:", "  sdk: ^3.14.0",
    ]
    if args.flutter:
        lines.append('  flutter: ">=3.50.0"')
    lines += ["", "resolution: workspace", "", "dependencies:"]
    if args.flutter:
        lines += ["  flutter:", "    sdk: flutter"]
    lines += [f"  {d}: {constraints[d]}" for d in deps]
    lines += ["", "dev_dependencies:"]
    if args.flutter:
        lines += ["  flutter_test:", "    sdk: flutter"]
    lines.append(f"  realm_lints: {constraints['realm_lints']}")
    if not args.flutter:
        lines.append(f"  test: {constraints['test']}")

    runner = "flutter" if args.flutter else "dart"
    tier = tier_of(f"packages/{args.name}/lib/{args.name}.dart")
    never = "" if args.flutter else " (never Flutter, never `dart:io`)"
    files = {
        "pubspec.yaml": "\n".join(lines) + "\n",
        "analysis_options.yaml": f"include: package:realm_lints/{runner}.yaml\n",
        "CLAUDE.md": "@AGENTS.md\n",
        "AGENTS.md": f"""# packages/{args.name}

- **Purpose**: {args.description}
- **Allowed deps**: {', '.join(f'`{d}`' for d in deps)}{never}.
- **Public API**: `lib/{args.name}.dart` (TODO: exported types).
- **Commands**: `./scripts/check.sh --quiet packages/{args.name}`.
- **Invariants**: TODO: rules a change here must not break.
- **Tier**: at least Tier {tier}; run `./scripts/changes.py`.
""",
        f"lib/{args.name}.dart": f"/// {args.description}\nlibrary;\n",
    }
    for path, content in files.items():
        file = target / path
        file.parent.mkdir(parents=True, exist_ok=True)
        file.write_text(content, encoding="utf-8")
    for folder in ("lib/src", "test"):
        (target / folder).mkdir(parents=True, exist_ok=True)
    print(f"Created packages/{args.name}. Next: flutter pub get, then fill in AGENTS.md.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
