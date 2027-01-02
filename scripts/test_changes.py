"""Run with: python3 scripts/test_changes.py"""

import argparse
import pathlib
import re
import subprocess
import tempfile
import unittest
from unittest import mock

import changes
import release_bundle
from changes import affected_packages, flow_apps, release_apps, tier_of


class TierOf(unittest.TestCase):
    def test_paths(self):
        cases = {
            "docs/TESTING_AND_DEBUGGING.md": 1,
            "README.md": 1,
            "packages/realm_ui/lib/src/realm_theme.dart": 2,
            "packages/tavern_menu/lib/src/ui/menu_screen.dart": 2,
            "packages/realm_core/lib/src/app_branding.dart": 3,
            "packages/tavern_protocol/lib/src/menu.dart": 3,
            "packages/tavern_menu/lib/src/cubit/menu_cubit.dart": 3,
            "apps/tavern_server/lib/src/endpoints/menu.dart": 3,
            "apps/tavern_guest/pubspec.yaml": 3,
            "pubspec.lock": 3,
            "packages/corsair_core/lib/src/game_engine.dart": 3,
            "packages/corsair_core/test/engine_test.dart": 2,
            "packages/corsair_table/lib/src/ui/table_page.dart": 2,
            ".claude/skills/update/SKILL.md": 3,
            "docs/REVIEW_POLICY.md": 3,
            "scripts/changes.py": 3,
            "scripts/pr_gate.py": 3,
            "apps/tavern_server/migrations/0001_menu.sql": 4,
            "apps/tavern_server/lib/src/payments/webhook.dart": 4,
            "packages/realm_crypto/README.md": 4,
            "docs/CONFIG_AND_SECRETS.md": 4,
            "compose.yaml": 4,
            "deploy/tavern/backup.sh": 4,
            "scripts/test_deploy.sh": 3,
            "scripts/test_deploy_corsair.sh": 3,
            "scripts/play_corsair_match.mjs": 3,
            "compose.production.yml": 4,
            "compose.production.env": 4,
            ".claude/agents/security-auditor.md": 4,
        }
        for path, tier in cases.items():
            with self.subTest(path=path):
                self.assertEqual(tier_of(path), tier)


class Sensitive(unittest.TestCase):
    def test_words(self):
        for line in ("final clientSecret = x;", "String accessToken", "privateKey", "CREATE TABLE a"):
            self.assertRegex(line, changes.SENSITIVE_RE)
        for line in ("primaryKey", "a token of thanks", "ValueKey('x')"):
            self.assertNotRegex(line, changes.SENSITIVE_RE)

    def test_file_name_is_not_an_added_line(self):
        path = "packages/x/lib/payment_view.dart"
        for added, hits in (("+final a = 1;", []), ("+final payment = 1;", [path])):
            diff = f"--- a/{path}\n+++ b/{path}\n@@ -1 +1 @@\n{added}\n"
            with mock.patch.object(changes, "git", return_value=diff):
                self.assertEqual(changes.sensitive_files("base", {path: 1}), hits)


class RulesForAgents(unittest.TestCase):
    def test_a_change_is_always_reviewed(self):
        for path in (
            ".github/workflows/check.yml", ".github/actions/setup/action.yml", ".claude/settings.json", ".claude/hooks/session-start.sh",
            ".claude/agents/critic.md", "docs/REVIEW_POLICY.md", "evals/critic/cases.json",
            "scripts/changes.py", "scripts/pr_gate.py", "scripts/ship.py", "scripts/check.sh",
            "scripts/check_hygiene.py", "scripts/run_flows.mjs", "scripts/preview_app.mjs",
            "scripts/run_order_e2e.mjs", "scripts/run_online_e2e.mjs",
            "scripts/evals.py", "scripts/post_edit_format.sh",
        ):
            with self.subTest(path=path):
                self.assertEqual(changes.classify({path: 1}).critic, "sonnet")


class AffectedPackages(unittest.TestCase):
    deps = {
        "packages/core": set(),
        "packages/ui": {"core"},
        "packages/other": set(),
        "apps/web": {"ui"},
    }

    def test_includes_transitive_dependents(self):
        self.assertEqual(
            affected_packages(["packages/core/lib/a.dart"], self.deps),
            ["apps/web", "packages/core", "packages/ui"],
        )

    def test_docs_affect_nothing(self):
        self.assertEqual(affected_packages(["docs/A.md"], self.deps), [])

    def test_lockfile_affects_everything(self):
        self.assertEqual(affected_packages(["pubspec.lock"], self.deps), sorted(self.deps))


class Shard(unittest.TestCase):
    def test_every_package_is_in_exactly_one_share(self):
        packages = changes.test_seconds(changes.workspace_deps())
        seconds = changes.split(packages)
        self.assertEqual({name.partition("#")[0] for name in seconds}, set(packages))
        for count in range(1, 6):
            shares = [changes.shard(seconds, i + 1, count) for i in range(count)]
            self.assertEqual(sorted(sum(shares, [])), sorted(seconds))

    def test_slow_packages_are_spread_out(self):
        seconds = {"a": 5, "b": 20, "c": 5, "d": 400, "e": 20}
        self.assertEqual(changes.shard(seconds, 2, 2), ["d"])
        self.assertEqual(changes.shard(seconds, 1, 2), ["b", "e", "a", "c"])

    def test_the_slow_packages_exist_and_no_share_is_much_longer(self):
        packages = changes.test_seconds(changes.workspace_deps())
        self.assertLessEqual(changes.SLOW_TESTS.keys(), packages.keys())
        self.assertLessEqual(changes.SPLIT_TESTS.keys(), packages.keys())
        seconds = changes.split(packages)
        load = [sum(seconds[p] for p in changes.shard(seconds, i + 1, 4)) for i in range(4)]
        load[0] += changes.STATIC_SECONDS
        self.assertLess(max(load) - min(load), 60)

    def test_every_file_of_a_split_package_is_in_exactly_one_part(self):
        for package, count in changes.SPLIT_TESTS.items():
            parts = [changes.test_files(f"{package}#{i + 1}/{count}") for i in range(count)]
            there = (changes.ROOT / package / "test").rglob("*_test.dart")
            self.assertEqual(
                sorted(sum(parts, [])), sorted(str(p.relative_to(changes.ROOT / package)) for p in there)
            )
            self.assertTrue(all(parts))

    def test_refuses_a_share_that_does_not_exist(self):
        for value in ("0/3", "4/3", "3", "1/0", "", "a/b"):
            with self.subTest(value=value), self.assertRaises(argparse.ArgumentTypeError):
                changes.shard_arg(value)


class TestedTrees(unittest.TestCase):
    """ship.py repeats no tests for files that have passed them, and only for those."""

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = pathlib.Path(folder.name)
        patch = mock.patch.object(changes, "ROOT", self.root)
        patch.start()
        self.addCleanup(patch.stop)
        self.git("init", "-q")
        (self.root / "a").write_text("1")
        self.commit()

    def git(self, *args):
        flags = ("-c", "user.name=a", "-c", "user.email=a@example.com", "-c", "commit.gpgsign=false", "-c", "core.hooksPath=")
        return subprocess.run(["git", *flags, *args], cwd=self.root, check=True, capture_output=True, text=True).stdout.strip()

    def commit(self):
        self.git("add", "-A")
        self.git("commit", "-qm", "a")

    def test_a_commit_of_tested_files_counts_as_tested_and_an_edit_does_not(self):
        (self.root / "a").write_text("2")
        (self.root / "new").write_text("2")
        before = self.git("status", "--porcelain")
        changes.mark_tested(changes.working_tree())
        self.assertEqual(self.git("status", "--porcelain"), before)  # It stages nothing.
        self.commit()
        self.assertTrue(changes.was_tested(self.git("rev-parse", "HEAD^{tree}")))
        (self.root / "new").write_text("3")
        self.commit()
        self.assertFalse(changes.was_tested(self.git("rev-parse", "HEAD^{tree}")))

    def test_nothing_counts_as_tested_at_first(self):
        self.assertFalse(changes.was_tested(changes.working_tree()))


class FlowApps(unittest.TestCase):
    servers = {"guest": "server", "staff": None}

    def test_app_or_its_server_changed(self):
        self.assertEqual(flow_apps([], ["apps/guest"], self.servers), ["guest"])
        self.assertEqual(flow_apps([], ["apps/server"], self.servers), ["guest"])
        self.assertEqual(flow_apps(["docs/A.md"], [], self.servers), [])

    def test_runner_change_affects_every_app(self):
        self.assertEqual(
            flow_apps(["scripts/run_flows.mjs"], [], self.servers), ["guest", "staff"]
        )


class Releases(unittest.TestCase):
    def test_only_what_a_change_can_break(self):
        everything = ["corsair", "grimoire", "tavern"]
        for path, apps in {
            "deploy/install.sh": everything,
            ".github/workflows/release_build.yml": everything,
            ".flutter-version": everything,
            "deploy/grimoire/backup.sh": ["grimoire"],
            "scripts/test_deploy.sh": ["tavern"],
            "deploy/tavern/README.md": [],
            "apps/tavern_server/lib/src/server.dart": [],
        }.items():
            with self.subTest(path=path):
                self.assertEqual(release_apps([path]), apps)

    def test_knows_every_app_and_every_script_that_its_test_runs(self):
        self.assertEqual(sorted(changes.RELEASE_SCRIPTS), release_bundle.apps())
        for app, scripts in changes.RELEASE_SCRIPTS.items():
            with self.subTest(app=app):
                text = (changes.ROOT / scripts[0]).read_text(encoding="utf-8")
                runs = set(re.findall(r"\$root/(scripts/[\w.-]+)", text))
                self.assertEqual(runs, set(scripts[1:]))


class Fingerprint(unittest.TestCase):
    """On a real repository: `develop` moves on while `feature` is in review."""

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = pathlib.Path(folder.name)
        patch = mock.patch.object(changes, "ROOT", self.root)
        patch.start()
        self.addCleanup(patch.stop)
        changes.git("init", "-q", "-b", "develop")
        self.commit("a.py", "".join(f"line {i}\n" for i in range(30)))
        changes.git("checkout", "-q", "-b", "feature")

    def commit(self, path, text):
        (self.root / path).write_text(text, encoding="utf-8")
        changes.git("add", "-A")
        identity = ("-c", "user.name=t", "-c", "user.email=t@example.com")
        changes.git(*identity, "-c", "commit.gpgsign=false", "commit", "-qm", "x")

    def id(self):
        return changes.fingerprint(changes.git("merge-base", "develop", "HEAD").strip())

    def edit_first_line(self, text):
        lines = (self.root / "a.py").read_text(encoding="utf-8").splitlines(keepends=True)
        self.commit("a.py", "".join([text, *lines[1:]]))

    def test_same_after_rebase_and_in_the_merge_commit(self):
        self.edit_first_line("if x: y\n")
        reviewed = self.id()
        changes.git("checkout", "-q", "develop")
        text = (self.root / "a.py").read_text(encoding="utf-8")
        self.commit("a.py", text.replace("line 29", "other work"))
        identity = ("-c", "user.name=t", "-c", "user.email=t@example.com")
        changes.git("checkout", "-q", "-b", "merged")
        changes.git(*identity, "-c", "commit.gpgsign=false", "merge", "-q", "feature")
        self.assertEqual(self.id(), reviewed)
        changes.git("checkout", "-q", "feature")
        changes.git(*identity, "-c", "commit.gpgsign=false", "rebase", "-q", "develop")
        self.assertEqual(self.id(), reviewed)

    def test_takes_the_bytes_as_they_are(self):
        # Text would fail here, and on Windows it would give another id than in CI.
        (self.root / "b.txt").write_bytes(b"caf\xe9\n")
        self.commit("a.py", "x\n")
        self.assertRegex(self.id(), r"\A[0-9a-f]{12}\Z")

    def test_changes_with_indentation(self):
        self.edit_first_line("return x\n")
        before = self.id()
        self.edit_first_line("    return x\n")
        self.assertNotEqual(self.id(), before)

    def test_lockfile_only(self):
        self.commit("pubspec.lock", "packages: {}\n")
        self.assertRegex(self.id(), r"\A[0-9a-f]{12}\Z")


if __name__ == "__main__":
    unittest.main()
