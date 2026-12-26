#!/usr/bin/env python3
"""Packs what a server needs to run an app from ready-made images.

    ./scripts/release_bundle.py <app> <version> --images <registry path> --address <url> --out <dir>
        [--digest <target>=sha256:<hex> ...]

Writes `<dir>/<app>-<version>.tar.gz` with one folder of the same name, and
`<dir>/install.sh`, which downloads that file from `--address`, checks it, and
installs it or updates to it. The folder is
`deploy/<app>` without the Dockerfile: `compose.yaml` pulls
`<registry path>/<app>-<target>:<version>` instead of building it. With
`--digest`, each image is fixed to exactly these bytes, so nobody can swap it
later by moving the tag.
"""

from __future__ import annotations

import argparse
import gzip
import hashlib
import io
import pathlib
import re
import sys
import tarfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
FILES = (".env.example", "backup.sh", "compose.yaml", "create-database.sh", "init.sh")
VERSION_RE = re.compile(r"(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)\Z")
BUILD_RE = re.compile(r"^( +)build: \{.*\btarget: (\w+) \}$", re.MULTILINE)
ADDRESS_RE = re.compile(r"https://[\w./-]+\Z", re.ASCII)
DIGEST_RE = re.compile(r"sha256:[0-9a-f]{64}\Z")


def apps() -> list[str]:
    return sorted(path.parent.name for path in ROOT.glob("deploy/*/compose.yaml"))


def with_images(compose: str, prefix: str, version: str, digests: dict[str, str] | None = None) -> str:
    """`compose` with an `image:` in place of every `build:`."""
    digests = digests or {}
    found: set[str] = set()

    def image(match: re.Match[str]) -> str:
        indent, target = match.groups()
        found.add(target)
        if digests and target not in digests:
            raise ValueError(f"no digest for the image {target}")
        pin = f"@{digests[target]}" if digests else ""
        return f"{indent}image: {prefix}-{target}:{version}{pin}"

    out = BUILD_RE.sub(image, compose)
    if not found or re.search(r"^\s*build:", out, re.MULTILINE):
        raise ValueError("compose.yaml has a `build:` that this script does not understand")
    if unknown := set(digests) - found:
        raise ValueError(f"compose.yaml builds no {', '.join(sorted(unknown))}")
    return out


def contents(app: str, version: str, images: str, digests: dict[str, str]) -> dict[str, tuple[bytes, int]]:
    """Path in the archive -> content and file mode."""
    folder = ROOT / "deploy" / app
    out = {"LICENSE": ((ROOT / "LICENSE").read_bytes(), 0o644), "VERSION": (f"{version}\n".encode(), 0o644)}
    for name in FILES:
        path = folder / name
        data = path.read_bytes()
        if name == "compose.yaml":
            data = with_images(data.decode(), f"{images}/{app}", version, digests).encode()
        out[name] = (data, 0o755 if path.stat().st_mode & 0o100 else 0o644)
    # Lets install.sh see whether the database of a server is newer than this release.
    known = [path.name for source in (f"apps/{app}_server", "packages/realm_auth")
             for path in sorted((ROOT / source / "migrations").glob("*.sql"))]
    out["MIGRATIONS"] = ("".join(f"{name}\n" for name in known).encode(), 0o644)
    # Lets install.sh see whether an owner changed one of them before it replaces them.
    sums = "".join(f"{hashlib.sha256(data).hexdigest()}  {name}\n" for name, (data, _) in sorted(out.items()))
    out["SHA256SUMS"] = (sums.encode(), 0o644)
    return out


def installer(app: str, version: str, address: str, packed: bytes) -> str:
    out = (ROOT / "deploy/install.sh").read_text(encoding="utf-8")
    values = {"APP": app, "VERSION": version, "ADDRESS": address, "CHECKSUM": hashlib.sha256(packed).hexdigest()}
    for name, value in values.items():
        out = out.replace(f"@{name}@", value)
    return out


def pack(files: dict[str, tuple[bytes, int]], folder: str) -> bytes:
    """The same input always gives the same bytes."""
    raw = io.BytesIO()
    with gzip.GzipFile(fileobj=raw, mode="wb", mtime=0) as zipped, tarfile.open(fileobj=zipped, mode="w") as tar:
        for name, (data, mode) in sorted(files.items()):
            info = tarfile.TarInfo(f"{folder}/{name}")
            info.size, info.mode = len(data), mode
            tar.addfile(info, io.BytesIO(data))
    return raw.getvalue()


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("app", choices=apps())
    parser.add_argument("version")
    parser.add_argument("--images", required=True, help="such as ghcr.io/<owner>/<repository>")
    parser.add_argument("--address", required=True, help="folder of the release's downloads, with https://")
    parser.add_argument("--out", required=True, type=pathlib.Path)
    parser.add_argument("--digest", action="append", default=[], metavar="TARGET=DIGEST")
    args = parser.parse_args()
    if not VERSION_RE.match(args.version):
        sys.exit(f"BUNDLE_FAILED: {args.version!r} is not a version such as 1.2.3")
    if not ADDRESS_RE.match(args.address):
        sys.exit(f"BUNDLE_FAILED: {args.address!r} is not a plain https address")
    digests = dict(item.partition("=")[::2] for item in args.digest)
    if bad := [item for item in digests.values() if not DIGEST_RE.match(item)]:
        sys.exit(f"BUNDLE_FAILED: not a digest: {bad[0]!r}")
    try:
        files = contents(args.app, args.version, args.images.lower(), digests)
    except ValueError as error:
        sys.exit(f"BUNDLE_FAILED: {error}")
    name = f"{args.app}-{args.version}"
    args.out.mkdir(parents=True, exist_ok=True)
    target = args.out / f"{name}.tar.gz"
    packed = pack(files, name)
    target.write_bytes(packed)
    script = args.out / "install.sh"
    script.write_text(installer(args.app, args.version, f"{args.address.rstrip('/')}/{target.name}", packed), encoding="utf-8")
    script.chmod(0o755)
    print(target)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
