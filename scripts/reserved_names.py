#!/usr/bin/env python3
"""Keeps names, card numbers, and pictures of other companies out of this public repository.

    ./scripts/reserved_names.py              # All files here
    ./scripts/reserved_names.py --unpushed   # What `git push` would publish: every commit, not only the last state
    ./scripts/reserved_names.py --pre-push   # The same as a Git hook (.githooks/pre-push)
    ./scripts/reserved_names.py --commits origin/develop..HEAD   # Every commit of a range, for CI
    ./scripts/reserved_names.py --text <file>   # Any text, such as a PR title, for CI

`reserved_names.txt` has only fingerprints of the names, because a readable list
would itself publish them. Its owner writes it from a private list. If it refuses an
ordinary word, delete the line with the fingerprint from the message, and tell the
owner, so that it does not come back.
"""

from __future__ import annotations

import fnmatch
import functools
import hashlib
import pathlib
import re
import subprocess
import sys
import unicodedata
from collections.abc import Iterator

ROOT = pathlib.Path(__file__).resolve().parent.parent
LIST = pathlib.Path(__file__).with_name("reserved_names.txt")

WORD_RE = re.compile(r"[A-Z]?[a-z]+|[A-Z]+(?![a-z])")
CARD_RE = re.compile(r"(?<![A-Za-z0-9])([A-Za-z]{1,4})\d{2}[-_]\d{3}(?![A-Za-z0-9])")
PROMO_RE = re.compile(r"(?<![A-Za-z0-9-])[A-Za-z]-\d{3}(?![A-Za-z0-9])")
# What may stand between the two words of a name: "Ab Cd", "ab-cd", "ab_cd", "AbCd".
GAP_RE = re.compile(r"[ .'’_-]{0,2}\Z")

MEDIA_RE = re.compile(
    r"\.(?:png|jpe?g|gif|webp|avif|bmp|ico|svg|pdf|mp[34]|wav|ogg|m4a|webm|mov|[ot]tf|woff2?|zip|gz|7z|bundle)\Z",
    re.IGNORECASE,
)
INLINE_MEDIA_RE = re.compile(r"data:(?:image|audio|video)/[\w.+-]+;base64,[A-Za-z0-9+/]{200}")
# Where pictures, sounds, and fonts may be, and whose they are. `*` stands for a file name.
MEDIA = {
    "apps/corsair/macos/Runner/Assets.xcassets/AppIcon.appiconset/*.png": "drawn for this project",
    "apps/corsair/test/pictures/deck_list.png": "drawn for this project, from the built-in starter deck",
    "apps/corsair/test/pictures/order.png": "drawn for this project, with the built-in cards",
    "apps/corsair/test/pictures/wants_list.png": "drawn for this project, with the built-in cards",
    "apps/corsair/windows/runner/resources/app_icon.ico": "drawn for this project",
    "packages/corsair_music/music/*.mp3": "free licenses, see its README.md",
    "packages/corsair_table/sounds/*.mp3": "CC0, see its README.md",
    "packages/realm_ui/fonts/*.ttf": "OFL and MIT, see the licenses there",
}


@functools.cache
def reserved() -> frozenset[str]:
    return frozenset(LIST.read_text(encoding="utf-8").split())


@functools.lru_cache(maxsize=1 << 20)
def mark(name: str) -> str:
    return hashlib.sha256(name.encode()).hexdigest()[:12]


def words_of(line: str) -> list[re.Match[str]]:
    return list(WORD_RE.finditer(line))


def names_in(text: str) -> Iterator[tuple[int, str, str]]:
    """Line number, name, and fingerprint of each reserved name."""
    known = reserved()
    for number, line in enumerate(text.splitlines(), start=1):
        if not line.isascii():
            parts = unicodedata.normalize("NFKD", line)
            line = "".join(c for c in parts if not unicodedata.combining(c))
        found = [(m[0], f"{m[1].lower()}##") for m in CARD_RE.finditer(line)]
        found += [(m[0], m[0].lower()) for m in PROMO_RE.finditer(line)]
        words = words_of(line)
        for i, word in enumerate(words):
            found.append((word[0], word[0].lower()))
            if line.startswith("!!", word.end()):
                found.append((word[0] + "!!", word[0].lower() + "!!"))
            if i + 1 == len(words):
                continue
            after = words[i + 1]
            gap = line[word.end():after.start()]
            # Two plain words in a sentence are not a name.
            sentence = " " in gap and word[0].islower() and after[0].islower()
            if GAP_RE.match(gap) and not sentence:
                found.append((line[word.start():after.end()], (word[0] + after[0]).lower()))
        for shown, name in found:
            if mark(name) in known:
                yield number, shown, mark(name)


def text_problems(where: str, text: str) -> list[str]:
    out = [
        f"{where}:{line}: '{shown}' belongs to someone else and must not be in this public repository: "
        f"use a made-up name or number (fingerprint {print_id})"
        for line, shown, print_id in names_in(text)
    ]
    if INLINE_MEDIA_RE.search(text):
        out.append(f"{where}: has a picture or sound inside its text; {MEDIA_ADVICE}")
    return out


MEDIA_ADVICE = (
    "only add what was made for this project or has a free license, "
    "and say which in MEDIA in scripts/reserved_names.py"
)


def file_problems(path: str, data: bytes) -> list[str]:
    out = text_problems("file name", path)
    binary = b"\0" in data[:8000]
    if (binary or MEDIA_RE.search(path)) and not any(fnmatch.fnmatchcase(path, known) for known in MEDIA):
        out.append(f"{path}: {MEDIA_ADVICE}")
    return out if binary else out + text_problems(path, data.decode("utf-8", "replace"))


def git(*args: str) -> bytes:
    return subprocess.run(
        ["git", "-c", "core.quotePath=false", *args], cwd=ROOT, check=True, capture_output=True
    ).stdout


def workspace_problems() -> list[str]:
    paths = git("ls-files", "-z", "--cached", "--others", "--exclude-standard").decode().split("\0")
    return [
        problem
        for path in sorted({*paths} - {""})
        if (ROOT / path).is_file()
        for problem in file_problems(path, (ROOT / path).read_bytes())
    ]


UNPUSHED = ("--not", "--remotes=origin")


def commit_problems(*revisions: str) -> list[str]:
    """Problems in the messages and new files of all these commits.

    A name that one commit adds and the next one removes is public all the same.
    """
    out: list[str] = []
    seen: set[str] = set()
    for commit in git("rev-list", *revisions).decode().split():
        out += text_problems(f"message of commit {commit[:8]}", git("log", "-1", "--format=%B", commit).decode())
        changes = git("diff-tree", "-r", "-m", "-z", "--root", "--no-commit-id", "--diff-filter=d", "--no-renames", commit)
        entries = changes.decode().split("\0")
        for entry, path in zip(entries[::2], entries[1::2]):
            _, mode, _, blob, _ = entry.split()
            if mode == "160000" or blob + path in seen:
                continue
            seen.add(blob + path)
            out += [f"commit {commit[:8]}: {p}" for p in file_problems(path, git("cat-file", "blob", blob))]
    return out


def main() -> int:
    mode = sys.argv[1] if len(sys.argv) > 1 else ""
    if mode == "--pre-push":
        # Git gives a line for each branch: local name, local commit, remote name, remote commit.
        rows = [line.split() for line in sys.stdin]
        rows = [row for row in rows if set(row[1]) != {"0"}]  # Deleting a branch publishes nothing.
        out = [p for row in rows for p in text_problems("branch name", row[2])]
        for _, tip, name, _ in rows:
            if git("cat-file", "-t", tip).strip() == b"tag":
                out += text_problems(f"message of {name}", git("cat-file", "tag", tip).decode("utf-8", "replace"))
        out += commit_problems(*(row[1] for row in rows), *UNPUSHED) if rows else []
    elif mode == "--unpushed":
        out = commit_problems("HEAD", *UNPUSHED)
    elif mode == "--commits" and len(sys.argv) == 3:
        out = commit_problems(sys.argv[2])
    elif mode == "--text" and len(sys.argv) == 3:
        out = text_problems("text", pathlib.Path(sys.argv[2]).read_text(encoding="utf-8"))
    elif not mode:
        out = workspace_problems()
    else:
        sys.exit(__doc__)
    for problem in out:
        print(problem, file=sys.stderr)
    if out and mode in ("--pre-push", "--unpushed"):
        print("Nothing was pushed. Take these out of the commits themselves, not in a new commit.", file=sys.stderr)
    return 1 if out else 0


if __name__ == "__main__":
    raise SystemExit(main())
