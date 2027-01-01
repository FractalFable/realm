#!/usr/bin/env python3
"""Deterministic repository hygiene checks (0 LLM tokens)."""

from __future__ import annotations

import pathlib
import re
import sys
from collections import Counter

import reserved_names

ROOT = pathlib.Path(__file__).resolve().parent.parent

LINK_RE = re.compile(r"(?<!!)\[[^\]]*\]\(([^)]+)\)")
MODEL_ID_RE = re.compile(
    r"\b(gemini-\d[\w.-]*|claude-(?:sonnet|opus|haiku)-[\w.-]+)\b",
    re.IGNORECASE,
)
WORKSPACE_RES_RE = re.compile(r"^\s*resolution:\s*workspace\s*$", re.MULTILINE)
LEGACY_GENUI_RE = re.compile(r"^\s*genui\s*:", re.MULTILINE)
MATERIAL_ICONS_RE = re.compile(
    r"^\s+uses-material-design:\s*true\s*$", re.MULTILINE
)
ELAPSED_LIMIT_RE = re.compile(r"\bexpect\([^;]*?\.elapsed\w*[^;]*?\blessThan")
URL_RE = re.compile(r"https?://", re.IGNORECASE)
# Flutter's own old copies of Material and Cupertino count as packages.
PACKAGE_IMPORT_RE = re.compile(
    r"""^\s*(?:import|export)\s+['"]package:(flutter/(?:material|cupertino)\b|[A-Za-z0-9_]+)""",
    re.MULTILINE,
)
DIRECTIVE_RE = re.compile(r"^(?:import|export)\s+'(?!dart:)([^']+)'([^;]*);", re.MULTILINE)
FORBIDDEN_CODEGEN_PACKAGES = {
    "build_runner",
    "freezed",
    "freezed_annotation",
    "json_serializable",
    "go_router_builder",
}
PURE_DART_PACKAGES = {"realm_crypto", "realm_llm", "realm_server_kit", "realm_vault", "realm_web_push"}
PURE_DART_SUFFIXES = ("_core", "_protocol")


def iter_markdown_files() -> list[pathlib.Path]:
    files: list[pathlib.Path] = []
    for name in ("README.md", "SETUP.md", "AGENTS.md", "CLAUDE.md"):
        p = ROOT / name
        if p.is_file():
            files.append(p)
    for folder in ("docs", ".claude"):
        d = ROOT / folder
        if d.is_dir():
            files.extend(
                p for p in sorted(d.rglob("*.md")) if "worktrees" not in p.parts
            )
    for pattern in ("packages/*/AGENTS.md", "apps/*/AGENTS.md", "packages/*/CLAUDE.md", "apps/*/CLAUDE.md", "deploy/*/README.md"):
        files.extend(sorted(ROOT.glob(pattern)))
    return files


def strip_fenced_blocks(lines: list[str]) -> list[tuple[int, str]]:
    """Return (1-based line_no, text) excluding fenced code blocks."""
    out: list[tuple[int, str]] = []
    in_fence = False
    fence_char = ""
    for idx, line in enumerate(lines, start=1):
        stripped = line.lstrip()
        if not in_fence:
            if stripped.startswith("```") or stripped.startswith("~~~"):
                in_fence = True
                fence_char = stripped[:3]
                continue
            out.append((idx, line))
        else:
            if stripped.startswith(fence_char):
                in_fence = False
    return out


def strip_inline_code(line: str) -> str:
    return re.sub(r"`[^`]*`", "", line)


def check_markdown_files(errors: list[str]) -> None:
    model_routing_path = (ROOT / "docs" / "MODEL_ROUTING.md").resolve()
    for md in iter_markdown_files():
        rel = md.relative_to(ROOT)
        lines = md.read_text(encoding="utf-8").splitlines()
        for line_no, raw_line in strip_fenced_blocks(lines):
            clean_line = strip_inline_code(raw_line)
            for match in LINK_RE.finditer(clean_line):
                target = match.group(1).strip().split()[0]
                if target.startswith("<") and target.endswith(">"):
                    target = target[1:-1]
                if (
                    not target
                    or target.startswith("#")
                    or re.match(r"^(?:https?|mailto|file):", target, re.IGNORECASE)
                ):
                    continue
                path_part = target.split("#", 1)[0]
                if not path_part:
                    continue
                resolved = (md.parent / path_part).resolve()
                if not resolved.exists():
                    errors.append(
                        f"{rel}:{line_no}: broken relative link '{target}'"
                    )

            if md.resolve() != model_routing_path:
                for m in MODEL_ID_RE.finditer(raw_line):
                    errors.append(
                        f"{rel}:{line_no}: model ID '{m.group(1)}' must live only in docs/MODEL_ROUTING.md"
                    )


def extract_pubspec_dependencies(pubspec_text: str) -> set[str]:
    """Extract direct dependency package names from a pubspec.yaml without PyYAML."""
    deps: set[str] = set()
    in_deps_section = False
    dep_indent: int | None = None

    for raw_line in pubspec_text.splitlines():
        line = raw_line.split("#", 1)[0].rstrip()
        if not line.strip():
            continue
        indent = len(line) - len(line.lstrip())
        stripped = line.lstrip()
        if indent == 0:
            in_deps_section = stripped in (
                "dependencies:",
                "dev_dependencies:",
                "dependency_overrides:",
            )
            dep_indent = None
            continue
        if not in_deps_section:
            continue
        if ":" not in stripped:
            continue
        if dep_indent is None or indent <= dep_indent:
            dep_indent = indent
            pkg_name = stripped.split(":", 1)[0].strip()
            if pkg_name:
                deps.add(pkg_name)
    return deps


def check_pubspecs(errors: list[str]) -> None:
    for pattern in ("packages/*/pubspec.yaml", "apps/*/pubspec.yaml"):
        for pubspec in sorted(ROOT.glob(pattern)):
            rel = pubspec.relative_to(ROOT)
            text = pubspec.read_text(encoding="utf-8")
            if not WORKSPACE_RES_RE.search(text):
                errors.append(f"{rel}: missing 'resolution: workspace'")
            if LEGACY_GENUI_RE.search(text):
                errors.append(
                    f"{rel}: legacy 'genui:' dependency forbidden (use a2ui_core/a2ui_flutter)"
                )
            deps = extract_pubspec_dependencies(text)
            for forbidden in sorted(deps & FORBIDDEN_CODEGEN_PACKAGES):
                errors.append(
                    f"{rel}: codegen dependency '{forbidden}' is forbidden (use plain Dart 3.14 classes)"
                )


def check_package_docs(errors: list[str]) -> None:
    """new_package.py leaves TODO lines that must be filled in before merge."""
    for doc in sorted(ROOT.glob("packages/*/AGENTS.md")):
        if "TODO:" in doc.read_text(encoding="utf-8"):
            errors.append(f"{doc.relative_to(ROOT)}: fill in the TODO lines")


def uses_material(pubspec: pathlib.Path) -> bool:
    """Whether an app or a package that it needs has Material's widgets."""
    seen: set[str] = set()
    todo = [pubspec]
    while todo:
        deps = extract_pubspec_dependencies(todo.pop().read_text(encoding="utf-8"))
        if "material_ui" in deps:
            return True
        for name in deps - seen:
            seen.add(name)
            own = ROOT / "packages" / name / "pubspec.yaml"
            if own.is_file():
                todo.append(own)
    return False


def check_flutter_apps(errors: list[str]) -> None:
    """Flutter apps must run on web, ship the icon font, and have CI flows."""
    for pubspec in sorted(ROOT.glob("apps/*/pubspec.yaml")):
        text = pubspec.read_text(encoding="utf-8")
        if "flutter" not in extract_pubspec_dependencies(text):
            continue
        rel = pubspec.relative_to(ROOT)
        if not (pubspec.parent / "web" / "index.html").is_file():
            errors.append(f"{rel}: Flutter app has no web/index.html")
        if not (pubspec.parent / "flows.json").is_file():
            errors.append(f"{rel}: Flutter app has no flows.json (see scripts/run_flows.mjs)")
        if uses_material(pubspec) and not MATERIAL_ICONS_RE.search(text):
            errors.append(
                f"{rel}: missing 'uses-material-design: true' (icons render as empty boxes)"
            )


APP_PREFIXES = ("tavern_", "grimoire_", "corsair_")


OTHER_LOOKS = {"material_ui", "cupertino_ui", "flutter/material", "flutter/cupertino"}


def _check_forbidden_edge(
    source_kind: str,
    pkg_name: str,
    target: str,
    origin: str,
    errors: list[str],
) -> None:
    if source_kind == "packages" and pkg_name.startswith("realm_"):
        if target.startswith(APP_PREFIXES):
            errors.append(
                f"{origin}: app-neutral '{pkg_name}' must not depend on or import '{target}'"
            )
    for prefix in APP_PREFIXES:
        if pkg_name.startswith(prefix):
            other_prefixes = tuple(p for p in APP_PREFIXES if p != prefix)
            if target.startswith(other_prefixes):
                errors.append(
                    f"{origin}: '{pkg_name}' must not depend on or import '{target}'"
                )
            break
    is_pure = pkg_name in PURE_DART_PACKAGES or pkg_name.endswith(PURE_DART_SUFFIXES)
    if is_pure and target in {"flutter", "material_ui"}:
        errors.append(
            f"{origin}: pure-Dart package '{pkg_name}' must not depend on or import '{target}'"
        )
    if target in OTHER_LOOKS and pkg_name != "realm_a2ui":
        errors.append(f"{origin}: use the widgets of 'realm_ui' instead of '{target}'")


def check_import_direction(errors: list[str]) -> None:
    for base in ("packages", "apps"):
        base_dir = ROOT / base
        if not base_dir.is_dir():
            continue
        for pkg_dir in sorted(base_dir.iterdir()):
            if not pkg_dir.is_dir():
                continue
            pkg_name = pkg_dir.name
            pubspec = pkg_dir / "pubspec.yaml"
            if pubspec.is_file():
                rel_pubspec = str(pubspec.relative_to(ROOT))
                deps = extract_pubspec_dependencies(
                    pubspec.read_text(encoding="utf-8")
                )
                for dep in sorted(deps):
                    _check_forbidden_edge(
                        base, pkg_name, dep, rel_pubspec, errors
                    )

            lib_dir = pkg_dir / "lib"
            if not lib_dir.is_dir():
                continue
            for dart_file in sorted(lib_dir.rglob("*.dart")):
                rel_dart = str(dart_file.relative_to(ROOT))
                text = dart_file.read_text(encoding="utf-8")
                for match in PACKAGE_IMPORT_RE.finditer(text):
                    _check_forbidden_edge(
                        base, pkg_name, match.group(1), rel_dart, errors
                    )


def check_dart_lib_urls(errors: list[str]) -> None:
    for base in ("packages", "apps"):
        base_dir = ROOT / base
        if not base_dir.is_dir():
            continue
        for pkg in sorted(base_dir.iterdir()):
            lib_dir = pkg / "lib"
            if not lib_dir.is_dir():
                continue
            for dart_file in sorted(lib_dir.rglob("*.dart")):
                rel = dart_file.relative_to(ROOT)
                for line_no, line in enumerate(
                    dart_file.read_text(encoding="utf-8").splitlines(), start=1
                ):
                    stripped = line.lstrip()
                    if stripped.startswith("//") or "realm-allow-url" in line:
                        continue
                    if URL_RE.search(line):
                        errors.append(
                            f"{rel}:{line_no}: hardcoded http(s):// URL in lib/ (use ClientEndpointConfig or realm-allow-url)"
                        )


def check_test_clocks(errors: list[str]) -> None:
    """A limit on elapsed time measures the machine, so it fails at random in CI."""
    for base in ("packages", "apps"):
        for test in sorted((ROOT / base).glob("*/test/**/*_test.dart")):
            text = test.read_text(encoding="utf-8")
            for match in ELAPSED_LIMIT_RE.finditer(text):
                line_no = text.count("\n", 0, match.start()) + 1
                errors.append(
                    f"{test.relative_to(ROOT)}:{line_no}: upper limit on elapsed time "
                    "(give the test a generous `timeout:` instead)"
                )


def check_offline_workers(errors: list[str]) -> None:
    """Flutter copies only files of the app itself to its web build, so each app
    has its own copy of the worker. scripts/test_offline_worker.mjs tests one."""
    workers = sorted(ROOT.glob("apps/*/web/offline_worker.js"))
    for worker in workers[1:]:
        if worker.read_bytes() != workers[0].read_bytes():
            errors.append(
                f"{worker.relative_to(ROOT)}: must be the same as "
                f"{workers[0].relative_to(ROOT)}; copy the one you changed over the other"
            )


def unchosen_twins(directory: pathlib.Path) -> list[tuple[pathlib.Path, str]]:
    """Where a library is used that has a twin for browsers, without `if (dart.library...)`.

    Tests and the analyzer only see the one for the device, so only the web build fails.
    With `show`, somebody chose what both have, such as a type.
    """
    found = []
    for path in sorted(directory.rglob("*.dart")):
        if path.stem.endswith("_web"):
            continue
        for uri, choice in DIRECTIVE_RE.findall(path.read_text(encoding="utf-8")):
            own = f"package:{directory.parent.name}/"
            if uri.startswith(own):
                used = directory / uri.removeprefix(own)
            elif uri.startswith("package:"):
                continue
            else:
                used = path.parent / uri
            is_chosen = "dart.library." in choice or re.search(r"\bshow\b", choice)
            if not is_chosen and used.with_name(f"{used.stem}_web.dart").is_file():
                found.append((path, uri))
    return found


def check_web_twins(errors: list[str]) -> None:
    for base in ("packages", "apps"):
        for lib in sorted((ROOT / base).glob("*/lib")):
            for path, uri in unchosen_twins(lib):
                errors.append(
                    f"{path.relative_to(ROOT)}: '{uri}' has a twin for browsers; add "
                    "`if (dart.library.js_interop) '..._web.dart'`, or use the library that chooses"
                )


# Corsair grew the fastest, so its files and notes have limits. A long file here may
# not grow past its number. Lower the number when it gets shorter, and add no file.
LONGEST_FILE = 1500
LONG_FILES = {
    "packages/corsair_core/lib/src/bot_network.dart": 1750,
    "packages/corsair_core/lib/src/engine/effects.dart": 2250,
    "packages/corsair_core/lib/src/starter_pack.dart": 1850,
    "packages/corsair_looks/lib/src/paint/glow_powers.dart": 1800,
    "packages/corsair_table/lib/src/ui/card_tile.dart": 1650,
}
LONGEST_NOTE = 30_000  # Bytes. An agent reads the whole note for each task.
LONGEST_INDEX = 15_000


def check_corsair_sizes(errors: list[str]) -> None:
    lengths = {
        str(p.relative_to(ROOT)): p.read_text(encoding="utf-8").count("\n")
        for base in ("packages", "apps")
        for p in ROOT.glob(f"{base}/corsair*/lib/**/*.dart")
    }
    for rel, lines in sorted(lengths.items()):
        limit = LONG_FILES.get(rel, LONGEST_FILE)
        if lines > limit:
            errors.append(
                f"{rel}: {lines} lines, over its limit of {limit}; "
                "move a topic of its own into another file"
            )
    for rel in sorted(LONG_FILES):
        if lengths.get(rel, 0) <= LONGEST_FILE:
            errors.append(
                f"scripts/check_hygiene.py: {rel} is short enough now; "
                "take it out of LONG_FILES"
            )
    index = ROOT / "docs" / "apps" / "CORSAIR.md"
    for note in (index, *sorted(ROOT.glob("docs/apps/corsair/*.md"))):
        if not note.is_file():
            continue
        size, limit = note.stat().st_size, LONGEST_INDEX if note == index else LONGEST_NOTE
        if size > limit:
            errors.append(
                f"{note.relative_to(ROOT)}: {size} bytes, over its limit of {limit}; "
                "split it by topic"
            )


TEXT_OR_COMMENT_RE = re.compile(
    r"(?P<text>'''.*?'''|\"\"\".*?\"\"\"|'(?:\\.|[^'\\\n])*'|\"(?:\\.|[^\"\\\n])*\")"
    r"|//[^\n]*|/\*.*?\*/",
    re.DOTALL,
)
WORD_RE = re.compile(r"[A-Za-z_]\w*")
TYPE_RE = re.compile(r"^(?:[a-z]+ )*(class|enum|mixin|typedef|extension(?: type)?)(?: const)? (\w+)")
# What comes before a public name where a file or a class of it declares the name.
BEFORE_NAME_RE = re.compile(
    r"^(?:  (?:const |factory )?[A-Z]\w*\."
    r"|(?:  )?(?!(?:return|await|else|case|throw|yield|new|assert|if|for|while|switch"
    r"|import|export|part|library|extension|on|extends|with|implements)\b)[A-Za-z(]"
    r"(?:(?! (?:=|=>|extends|with|implements|on) ).)* )$"
)
AFTER_NAME_RE = re.compile(r"(?:<[^()]*>)?(?:\(| =|;| a?sync| \{|$)")
# A field in the constructor beside the name of a class.
FIELD_RE = re.compile(r"\bfinal (?:[^=;]*? )?(\w+)(?= = |[,)}]|$)")
# What a function takes that is a type: its names belong to nobody.
TAKES_RE = re.compile(r"\bFunction(?:<[^()]*>)?\([^()]*\)")
# The type of a function or method whose name did not fit on the same line.
LONE_TYPE_RE = re.compile(r"^(?:  )?(?:static )?[A-Z(][^=;{]*[\w>)?]$")
KEEP_RE = re.compile(r"@override|@visibleForTesting|@Preview|@pragma|realm-allow-unused: \S")
KEEP_FILE_RE = re.compile(r"^// realm-allow-unused-file: \S", re.MULTILINE)


def _without_comments(text: str) -> str:
    return TEXT_OR_COMMENT_RE.sub(lambda m: m["text"] or "", text)


def _only_code(text: str) -> list[str]:
    """The lines without comments and without what stands in quotes."""
    return TEXT_OR_COMMENT_RE.sub(lambda m: "\n" * m[0].count("\n"), text).split("\n")


def _declared(line: str, before: str) -> set[str]:
    """The public names that a line declares for other files. [before] is the line above."""
    while TAKES_RE.search(line):  # From the inside out.
        line = TAKES_RE.sub("Function", line)
    if start := TYPE_RE.match(line):
        names = set() if start[1] == "extension" else {start[2]}
        return names | set(FIELD_RE.findall(line))
    if line[:1] == "}" or line[:3] == "   ":
        return set()
    names = set(FIELD_RE.findall(line))
    if LONE_TYPE_RE.match(before) and (alone := re.match(r"(?:  )?(\w+)(?:<[^()]*>)?\(", line)):
        names.add(alone[1])
    return names | {
        word[0]
        for word in WORD_RE.finditer(line)
        if BEFORE_NAME_RE.match(line[: word.start()]) and AFTER_NAME_RE.match(line, word.end())
    }


def _is_kept(lines: list[str], index: int) -> bool:
    """Whether an annotation or a comment above line [index] says that it stays."""
    above = index
    while above > 0:
        start = above - 1
        if lines[start].lstrip().startswith(")"):  # Perhaps of an annotation of many lines.
            indent = len(lines[start]) - len(lines[start].lstrip())
            while start > 0 and (not lines[start].strip() or lines[start][indent] in " )"):
                start -= 1
        if not lines[start].lstrip().startswith(("//", "@")):
            break
        above = start
    return bool(KEEP_RE.search("\n".join(lines[above : index + 1])))


def unused_names(text: str, uses: Counter[str]) -> list[tuple[int, str]]:
    """The names in a file that nothing but their own declaration mentions.

    Leaves out the values of enums, which can be found by a name that was stored,
    what a fake repository has for tests, and what has one of [KEEP_RE] above it.
    """
    found: list[tuple[int, str]] = []
    lines = text.split("\n")
    owner = ""
    before = ""
    for index, line in enumerate(_only_code(text)):
        if start := TYPE_RE.match(line):
            owner = start[2]
        found += [
            (index + 1, name)
            for name in sorted(_declared(line, before))
            if uses[name] == 1
            and not name.startswith("_")
            and not owner.startswith("Fake")
            and not _is_kept(lines, index)
        ]
        before = line
    return found


def check_unused_names(errors: list[str]) -> None:
    """The analyzer only finds unused private names. This finds public ones in Corsair.

    It compares words, so it misses one whose name is also used for something else.
    """
    texts = {
        p: p.read_text(encoding="utf-8")
        for base in ("packages", "apps")
        for p in ROOT.glob(f"{base}/*/**/*.dart")
        if not {"build", ".dart_tool", "test", "integration_test"} & set(p.relative_to(ROOT).parts)
    }
    uses: Counter[str] = Counter()
    for text in texts.values():
        uses.update(WORD_RE.findall(_without_comments(text)))
    for path, text in sorted(texts.items()):
        rel = path.relative_to(ROOT)
        if not rel.parts[1].startswith("corsair") or rel.parts[2] != "lib" or rel.name == "testing.dart":
            continue
        errors += [f"{rel}{problem}" for problem in unused_problems(text, uses)]


def unused_problems(text: str, uses: Counter[str]) -> list[str]:
    """What to say about the unused names of a file, each after the path of the file.

    A feature can come in many PRs, the rules before the screens. Until then,
    [KEEP_FILE_RE] lets a whole file wait, but no longer than it has to.
    """
    found = unused_names(text, uses)
    if KEEP_FILE_RE.search(text):
        return [] if found else [": all of it is used now; remove its `realm-allow-unused-file`"]
    return [
        f":{line_no}: nothing outside of tests uses '{name}'; remove it, or say why it stays "
        "(@visibleForTesting, `// realm-allow-unused: <why>`, or `// realm-allow-unused-file: "
        "<why>` at the top while a later PR is to use the file)"
        for line_no, name in found
    ]


def main() -> int:
    errors: list[str] = []
    check_markdown_files(errors)
    check_pubspecs(errors)
    check_package_docs(errors)
    check_flutter_apps(errors)
    check_import_direction(errors)
    check_dart_lib_urls(errors)
    check_test_clocks(errors)
    check_offline_workers(errors)
    check_web_twins(errors)
    check_corsair_sizes(errors)
    check_unused_names(errors)
    errors += reserved_names.workspace_problems()
    if errors:
        for err in errors:
            print(err, file=sys.stderr)
        return 1
    print("Hygiene checks OK")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
