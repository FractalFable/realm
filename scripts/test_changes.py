"""Run with: python3 scripts/test_changes.py"""

import unittest

from changes import affected_packages, flow_apps, tier_of


class TierOf(unittest.TestCase):
    def test_paths(self):
        cases = {
            "docs/TESTING_AND_DEBUGGING.md": 1,
            "README.md": 1,
            "scripts/check.sh": 1,
            "packages/realm_ui/lib/src/realm_theme.dart": 2,
            "packages/tavern_menu/lib/src/ui/menu_screen.dart": 2,
            "scripts/preview_app.mjs": 2,
            "packages/realm_core/lib/src/app_branding.dart": 3,
            "packages/tavern_protocol/lib/src/menu.dart": 3,
            "packages/tavern_menu/lib/src/cubit/menu_cubit.dart": 3,
            "apps/tavern_server/lib/src/endpoints/menu.dart": 3,
            "apps/tavern_guest/pubspec.yaml": 3,
            "pubspec.lock": 3,
            ".claude/skills/update/SKILL.md": 3,
            "docs/REVIEW_POLICY.md": 3,
            "scripts/changes.py": 3,
            "apps/tavern_server/migrations/0001_menu.sql": 4,
            "apps/tavern_server/lib/src/payments/webhook.dart": 4,
            "packages/realm_crypto/README.md": 4,
            "docs/CONFIG_AND_SECRETS.md": 4,
            "compose.yaml": 4,
            "compose.production.yml": 4,
            "compose.production.env": 4,
            ".claude/agents/security-auditor.md": 4,
        }
        for path, tier in cases.items():
            with self.subTest(path=path):
                self.assertEqual(tier_of(path), tier)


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


if __name__ == "__main__":
    unittest.main()
