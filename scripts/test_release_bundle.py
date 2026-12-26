"""Tests for release_bundle.py: `python3 -m unittest discover -s scripts -p "test_*.py"`."""

from __future__ import annotations

import hashlib
import io
import re
import tarfile
import unittest

import release_bundle as bundle

DIGESTS = {"caddy": "sha256:" + "a" * 64, "server": "sha256:" + "b" * 64}


class ReleaseBundleTest(unittest.TestCase):
    def test_every_app_runs_from_images_and_builds_nothing(self) -> None:
        self.assertIn("tavern", bundle.apps())
        for app in bundle.apps():
            with self.subTest(app=app):
                files = bundle.contents(app, "1.2.3", "ghcr.io/example/realm", DIGESTS)
                compose = files["compose.yaml"][0].decode()
                for target, digest in DIGESTS.items():
                    self.assertIn(f"    image: ghcr.io/example/realm/{app}-{target}:1.2.3@{digest}\n", compose)
                self.assertNotIn("build:", compose)

    def test_has_every_file_that_the_containers_and_the_owner_need(self) -> None:
        for app in bundle.apps():
            with self.subTest(app=app):
                files = bundle.contents(app, "1.2.3", "ghcr.io/example/realm", {})
                # What compose.yaml mounts from its own folder, and init.sh does not create.
                compose = files["compose.yaml"][0].decode()
                for mounted in ("backup.sh", "create-database.sh"):
                    self.assertIn(f"./{mounted}:", compose)
                    self.assertIn(mounted, files)
                self.assertEqual(files["VERSION"][0], b"1.2.3\n")
                self.assertIn(b"0001_accounts.sql\n", files["MIGRATIONS"][0])
                own = {path.name for path in (bundle.ROOT / f"apps/{app}_server/migrations").glob("*.sql")}
                self.assertLess(own, set(files["MIGRATIONS"][0].decode().split()))
                self.assertEqual(files["init.sh"][1], 0o755)
                self.assertFalse({".env", "Dockerfile"} & set(files))

    def test_stops_when_an_image_is_missing_or_unknown(self) -> None:
        compose = "services:\n  a:\n    build: { context: ., target: server }\n"
        self.assertIn("image: x/a-server:1.0.0\n", bundle.with_images(compose, "x/a", "1.0.0"))
        for digests in ({"caddy": DIGESTS["caddy"]}, DIGESTS):
            with self.assertRaises(ValueError):
                bundle.with_images(compose, "x/a", "1.0.0", digests)
        for text in ("services: {}\n", compose + "  b:\n    build: .\n"):
            with self.assertRaises(ValueError):
                bundle.with_images(text, "x/a", "1.0.0")

    def test_versions(self) -> None:
        for good in ("0.1.0", "10.20.30"):
            self.assertTrue(bundle.VERSION_RE.match(good))
        for bad in ("1.0", "v1.0.0", "01.0.0", "1.0.0-rc1", "1.0.0\n", "1.0.0;id", ""):
            self.assertFalse(bundle.VERSION_RE.match(bad), bad)

    def test_the_installer_knows_its_release_and_what_it_downloads(self) -> None:
        packed = b"the archive"
        script = bundle.installer("tavern", "1.2.3", "https://example.com/tavern-1.2.3.tar.gz", packed)
        for line in ("app='tavern'", "version='1.2.3'", "address='https://example.com/tavern-1.2.3.tar.gz'",
                     f"checksum='{hashlib.sha256(packed).hexdigest()}'"):
            self.assertIn(f"\n{line}\n", script)
        self.assertIsNone(re.search(r"@[A-Z]+@", script))
        for bad in ("http://example.com", "https://example.com/'; id'", "https://example.com/$(id)", ""):
            self.assertFalse(bundle.ADDRESS_RE.match(bad), bad)

    def test_lists_the_checksum_of_every_other_file(self) -> None:
        files = bundle.contents("tavern", "1.2.3", "ghcr.io/example/realm", DIGESTS)
        sums = dict(reversed(line.split("  ")) for line in files.pop("SHA256SUMS")[0].decode().splitlines())
        self.assertEqual(sums, {name: hashlib.sha256(data).hexdigest() for name, (data, _) in files.items()})

    def test_packs_the_same_bytes_each_time_into_one_folder(self) -> None:
        files = bundle.contents("tavern", "1.2.3", "ghcr.io/example/realm", DIGESTS)
        packed = bundle.pack(files, "tavern-1.2.3")
        self.assertEqual(packed, bundle.pack(files, "tavern-1.2.3"))
        with tarfile.open(fileobj=io.BytesIO(packed)) as tar:
            self.assertEqual({name.split("/")[0] for name in tar.getnames()}, {"tavern-1.2.3"})
            self.assertEqual(tar.getmember("tavern-1.2.3/init.sh").mode, 0o755)


if __name__ == "__main__":
    unittest.main()
