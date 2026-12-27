"""Run with: python3 scripts/test_reserved_names.py"""

import io
import pathlib
import subprocess
import tempfile
import unittest
from unittest import mock

import reserved_names
from reserved_names import UNPUSHED, commit_problems, file_problems, mark, names_in, text_problems

# Made up, because real ones must not be in this file either.
NAMES = ("quorbin", "tallowjack", "zq##", "q-042", "blip!!")


class WithNames(unittest.TestCase):
    def setUp(self):
        known = frozenset(mark(name) for name in NAMES)
        patch = mock.patch.object(reserved_names, "reserved", lambda: known)
        patch.start()
        self.addCleanup(patch.stop)


class Text(WithNames):
    def found(self, text):
        return [shown for _, shown, _ in names_in(text)]

    def test_words_in_every_spelling(self):
        for text in ("Quorbin", "a QUORBIN!", "quorbin's", "quorbinDeck", "theQuorbin", "my_quorbin.dart", "Quórbin"):
            self.assertEqual(len(self.found(text)), 1, text)
        for text in ("Quorbins", "corbin", ""):
            self.assertEqual(self.found(text), [], text)

    def test_two_words(self):
        for text in ("Tallow Jack", "tallow-jack", "tallow_jack", "tallowJackDeck", "Tallow.Jack", "tallowjack", "TALLOW JACK"):
            self.assertEqual(len(self.found(text)), 1, text)
        for text in ("tallow jack", "Tallow, Jack", "Tallow and Jack", "Tallow\nJack"):
            self.assertEqual(self.found(text), [], text)

    def test_numbers(self):
        for text in ("ZQ01-016", "zq12-003.webp", "ZQ01_016", "ZQ01-016_p1", "(Q-042)"):
            self.assertEqual(len(self.found(text)), 1, text)
        for text in ("EX01-016", "ZQ-01", "ZQ01-0161", "AZQ01-016", "Q-256", "5e2-zq01-016f"):
            self.assertEqual(self.found(text), [], text)

    def test_exclamation_marks(self):
        self.assertEqual(self.found("1 BLIP!! card"), ["BLIP!!"])
        self.assertEqual(self.found("a blip!"), [])

    def test_message_names_line_and_fingerprint(self):
        [problem] = text_problems("a.md", "one\ntwo Quorbin")
        self.assertIn("a.md:2: 'Quorbin'", problem)
        self.assertIn(mark("quorbin"), problem)


class Files(WithNames):
    def test_pictures_need_a_known_source(self):
        self.assertEqual(len(file_problems("docs/card.png", b"\x89PNG\0")), 1)
        self.assertEqual(len(file_problems("docs/card.svg", b"<svg/>")), 1)
        self.assertEqual(len(file_problems("docs/card.dat", b"\0")), 1)
        self.assertEqual(file_problems("packages/realm_ui/fonts/New.ttf", b"\0"), [])
        self.assertEqual(len(file_problems("packages/realm_ui/fonts/card.webp", b"\0")), 1)
        self.assertEqual(file_problems("lib/a.dart", b"const a = 1;"), [])

    def test_pictures_inside_text(self):
        text = b"src='data:image/webp;base64," + b"A" * 300 + b"'"
        self.assertEqual(len(file_problems("lib/a.dart", text)), 1)

    def test_file_name(self):
        self.assertEqual(len(file_problems("test/quorbin_test.dart", b"")), 1)


class Unpushed(WithNames):
    def setUp(self):
        super().setUp()
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        root = pathlib.Path(folder.name)
        self.repo = root / "repo"
        self.git(root, "init", "-q", "--bare", "remote.git")
        self.git(root, "clone", "-q", "remote.git", "repo")
        patch = mock.patch.object(reserved_names, "ROOT", self.repo)
        patch.start()
        self.addCleanup(patch.stop)
        self.commit("first", "a.txt", "fine\n")

    def git(self, cwd, *args):
        identity = ("-c", "user.name=t", "-c", "user.email=t@example.com")
        subprocess.run(["git", *identity, *args], cwd=cwd, check=True, capture_output=True)

    def commit(self, message, path, text):
        (self.repo / path).write_text(text, encoding="utf-8")
        self.git(self.repo, "add", "-A")
        self.git(self.repo, "commit", "-qm", message)

    def test_name_that_a_later_commit_removes(self):
        self.commit("second", "a.txt", "Quorbin\n")
        self.commit("third", "a.txt", "fine again\n")
        [problem] = commit_problems("HEAD", *UNPUSHED)
        self.assertIn("a.txt:1", problem)

    def test_message(self):
        self.commit("add Quorbin", "b.txt", "fine\n")
        self.assertIn("message of commit", commit_problems("HEAD", *UNPUSHED)[0])

    def test_what_is_pushed_already_is_not_checked_again(self):
        self.commit("add Quorbin", "b.txt", "Quorbin\n")
        self.git(self.repo, "push", "-q", "origin", "HEAD:develop")
        self.assertEqual(commit_problems("HEAD", *UNPUSHED), [])

    def test_range_for_ci_ignores_what_origin_has(self):
        self.commit("add Quorbin", "b.txt", "fine\n")
        self.git(self.repo, "push", "-q", "origin", "HEAD:feature")
        self.assertEqual(len(commit_problems("HEAD~1..HEAD")), 1)

    def test_hook_reads_branches_and_skips_deleted_ones(self):
        def push(line):
            with (
                mock.patch("sys.argv", ["reserved_names.py", "--pre-push"]),
                mock.patch("sys.stdin", io.StringIO(line)), mock.patch("sys.stderr", io.StringIO()),
            ):
                return reserved_names.main()

        self.assertEqual(push(f"refs/heads/x HEAD refs/heads/x {'0' * 40}\n"), 0)
        self.assertEqual(push(f"(delete) {'0' * 40} refs/heads/quorbin {'1' * 40}\n"), 0)
        self.assertEqual(push(f"refs/heads/x HEAD refs/heads/quorbin {'0' * 40}\n"), 1)
        self.git(self.repo, "tag", "-a", "v1", "-m", "Quorbin")
        self.assertEqual(push(f"refs/tags/v1 v1 refs/tags/v1 {'0' * 40}\n"), 1)
        self.commit("second", "a.txt", "Quorbin\n")
        self.assertEqual(push(f"refs/heads/x HEAD refs/heads/x {'0' * 40}\n"), 1)


if __name__ == "__main__":
    unittest.main()
