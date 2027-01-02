"""Run with: python3 scripts/test_ship.py"""

import os
import pathlib
import subprocess
import tempfile
import unittest
from unittest import mock

import ship

IDENTITY = ("-c", "user.name=t", "-c", "user.email=t@example.com", "-c", "commit.gpgsign=false")


class MigrationClashes(unittest.TestCase):
    mine = ["apps/a/migrations/0007_x.sql", "apps/a/lib/a.dart"]

    def clashes(self, own, others):
        return ship.migration_clashes(self.mine, own, others)

    def test_same_number_in_the_same_folder(self):
        others = {
            4: ["apps/a/migrations/0007_y.sql", "apps/a/lib/b.dart"],
            5: ["apps/b/migrations/0007_x.sql", "apps/a/migrations/0008_z.sql"],
        }
        self.assertEqual(self.clashes(None, others), ["PR 4 already adds apps/a/migrations/0007_y.sql"])

    def test_the_pr_that_opened_first_keeps_it(self):
        both = {n: ["apps/a/migrations/0007_y.sql"] for n in (3, 4)}
        self.assertEqual(self.clashes(3, both), [])
        self.assertEqual(len(self.clashes(4, both)), 1)

    def test_an_older_pr_that_adds_the_number_later_has_to_wait(self):
        self.assertEqual(len(self.clashes(3, {3: ["apps/a/lib/a.dart"], 4: ["apps/a/migrations/0007_y.sql"]})), 1)

    def test_a_number_that_merged_in_the_meantime(self):
        merged = ["apps/a/migrations/0006_w.sql", "apps/a/migrations/0007_y.sql", "apps/b/migrations/0007_z.sql"]
        self.assertEqual(ship.merged_clashes(self.mine, merged), ["develop already has apps/a/migrations/0007_y.sql"])
        self.assertEqual(ship.merged_clashes(self.mine, [merged[0], *self.mine]), [])


class WithRemote(unittest.TestCase):
    """A bare remote, this clone (`me`), and another agent's clone (`other`)."""

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        root = pathlib.Path(folder.name)
        self.me, self.other = root / "me", root / "other"
        self.git(root, "init", "-q", "--bare", "-b", "develop", "remote.git")
        self.git(root, "clone", "-q", "remote.git", "me")
        self.commit(self.me, "a.txt", "one\n")
        self.git(self.me, "push", "-q", "origin", "HEAD:develop")
        self.git(root, "clone", "-q", "remote.git", "other")
        self.git(self.me, "checkout", "-q", "-b", "feature")
        self.commit(self.me, "b.txt", "mine\n")
        self.git(self.me, "push", "-q", "origin", "feature")
        self.closed = []
        for name, value in (("ROOT", self.me), ("api", lambda *_: self.closed)):
            patch = mock.patch.object(ship, name, value)
            patch.start()
            self.addCleanup(patch.stop)

    def git(self, cwd, *args):
        done = subprocess.run(["git", *IDENTITY, *args], cwd=cwd, check=True, capture_output=True, text=True)
        return done.stdout.strip()

    def commit(self, repo, path, text, *flags):
        (repo / path).write_text(text, encoding="utf-8")
        self.git(repo, "add", "-A")
        self.git(repo, "commit", "-qm", path, *flags)

    def tip(self, branch="feature"):
        return ship.replaceable_tip("pulls", "o", branch)

    def test_own_commits_can_be_replaced(self):
        pushed = self.git(self.me, "rev-parse", "HEAD")
        self.commit(self.me, "b.txt", "amended\n", "--amend")
        self.assertEqual(self.tip(), pushed)
        self.assertEqual(self.tip("new-branch"), "")

    def test_fetched_foreign_commit_is_never_replaced(self):
        self.git(self.other, "fetch", "-q")
        self.git(self.other, "checkout", "-q", "feature")
        self.commit(self.other, "c.txt", "theirs\n")
        self.git(self.other, "push", "-q", "origin", "feature")
        self.git(self.me, "fetch", "-q", "origin", "feature")
        with self.assertRaisesRegex(SystemExit, "not in this branch"):
            self.tip()
        # Looking at their commit must not make it ours.
        self.git(self.me, "checkout", "-q", "--detach", "FETCH_HEAD")
        self.git(self.me, "checkout", "-q", "feature")
        with self.assertRaisesRegex(SystemExit, "not in this branch"):
            self.tip()
        self.git(self.me, "merge", "-q", "origin/feature")
        self.assertTrue(self.tip())

    def test_merged_branch_can_be_reused_from_a_fresh_clone(self):
        self.git(self.other, "checkout", "-q", "-b", "next")
        old = self.git(self.me, "rev-parse", "HEAD")
        with mock.patch.object(ship, "ROOT", self.other):
            with self.assertRaises(SystemExit):
                self.tip()
            self.closed = [{"merged_at": "2026-01-01", "head": {"sha": old}}]
            self.assertEqual(self.tip(), old)

    def test_rebase_conflict_leaves_the_branch_as_it_was(self):
        self.git(self.other, "checkout", "-q", "develop")
        self.commit(self.other, "b.txt", "conflict\n")
        self.git(self.other, "push", "-q", "origin", "develop")
        before = self.git(self.me, "rev-parse", "HEAD")
        with self.assertRaisesRegex(SystemExit, "b.txt"):
            ship.rebase()
        self.assertEqual(self.git(self.me, "rev-parse", "HEAD"), before)
        self.assertEqual(self.git(self.me, "status", "--porcelain", "--branch"), "## feature")


class AutoMerge(unittest.TestCase):
    def test_refused_when_develop_does_not_require_ci(self):
        with mock.patch.object(ship, "api", return_value=[]), mock.patch.object(ship, "run") as run:
            with self.assertRaisesRegex(SystemExit, "unchecked"):
                ship.set_auto_merge("repos/o/r", 1, on=True)
            run.assert_not_called()


class Main(unittest.TestCase):
    """The order of outside effects, with git, GitHub, and the checks replaced."""

    def ship(self, pr, tier=3, *flags, tested=False):
        calls = []
        self.commands = []
        self.bases = []
        report = mock.Mock(tier=tier)

        def api(path, *args):
            if "PATCH" in args:
                calls.append("update PR")
            return {"number": 7, "html_url": "u"} if args else [pr]

        def git(*args):
            if args[0] == "push":
                calls.append("push")
            return {"branch": "feature", "remote": "https://example.com/o/r"}.get(args[0], "")

        def run(*cmd, **_):
            self.commands.append(" ".join(cmd))
            self.bases.append(os.environ.get("REALM_BASE"))
            return mock.Mock(returncode=0, stdout="")

        def auto_merge(_repo, number, on):
            calls.append(f"auto-merge {number} {'on' if on else 'off'}")

        argv = ["ship.py", "--title", "feat: x", "--body", __file__, *flags]
        with (
            mock.patch.multiple(
                ship, api=api, git=git, run=run, rebase=mock.Mock(),
                set_auto_merge=auto_merge,
                was_tested=mock.Mock(return_value=tested), merge_base=mock.Mock(), changed_files=mock.Mock(return_value={"a": 1}),
                classify=mock.Mock(return_value=report),
            ),
            mock.patch("sys.argv", argv), mock.patch.dict("os.environ", REALM_BASE="elsewhere"), mock.patch("builtins.print"),
        ):
            ship.main()
        return calls

    def pr(self, base="develop", auto_merge=None):
        return {"number": 7, "title": "feat: x", "base": {"ref": base}, "auto_merge": auto_merge}

    def test_every_tier_merges_itself(self):
        for tier in (1, 2, 3, 4):
            self.assertEqual(self.ship(self.pr(), tier), ["push", "update PR", "auto-merge 7 on"])

    def test_checks_compare_with_develop(self):
        self.ship(self.pr())
        self.assertEqual(set(self.bases), {"origin/develop"})

    def test_no_merge_turns_auto_merge_off_before_the_push(self):
        pr = self.pr(auto_merge={"merge_method": "squash"})
        expected = ["auto-merge 7 off", "push", "update PR"]
        self.assertEqual(self.ship(pr, 4, "--no-merge"), expected)

    def test_repeats_no_tests_that_passed_with_the_same_files(self):
        self.ship(self.pr())
        self.assertIn("./scripts/check.sh --quiet --changed", self.commands)
        self.ship(self.pr(), tested=True)
        self.assertIn("./scripts/check.sh --quiet --static", self.commands)
        self.assertNotIn("./scripts/check.sh --quiet --changed", self.commands)

    def test_other_base_is_refused(self):
        with self.assertRaisesRegex(SystemExit, "does not target develop"):
            self.ship(self.pr(base="production"))


if __name__ == "__main__":
    unittest.main()
