"""Run with: python3 scripts/test_pr_gate.py"""

import unittest

from changes import classify
from pr_gate import CAUSES, causes, lacks_features, lacks_patch_notes, money_files, needs_evals, problems

ID = "0123456789ab"
OTHER = "ba9876543210"
TIER3 = classify({"scripts/changes.py": 10})


class Problems(unittest.TestCase):
    def check(self, body, *expected, report=TIER3, **extra):
        found = problems(report, ID, body, **extra)
        self.assertEqual(len(found), len(expected), found)
        for text, problem in zip(expected, found):
            self.assertIn(text, problem)

    def test_reviewed(self):
        self.check(f"Text\n\n- Critic: PASS (sonnet, round 1) {ID}\r\n")
        self.check(f"Critic: PASS (opus, round 1) {ID}")

    def test_missing_or_failed_review(self):
        self.check("", "needs a `critic` review")
        self.check(f"Critic: FAIL (sonnet, round 1) {ID}", "needs a `critic` review")
        self.check("critic (sonnet): PASS", "needs a `critic` review")

    def test_weaker_model(self):
        self.check(f"Critic: PASS (haiku, round 1) {ID}", "needs sonnet")
        self.check(f"Sensitive lines: Tier 4\nCritic: PASS (sonnet, round 1) {ID}", "needs opus")

    def test_changed_after_review(self):
        body = f"Critic: PASS (sonnet, round 1) {OTHER}\n"
        self.check(body, "changed since the review")
        self.check(body + "After review: <what changed>", "changed since the review")
        self.check(body + "After review: fixed a typo in a comment")

    def test_failed_first_review_needs_a_lesson(self):
        body = f"Critic: PASS (sonnet, round 2) {ID}\n"
        self.check(body, "Lesson:", "Cause:")
        self.check(body + "Lesson: none, a one-off typo", "Cause:")
        self.check(body + "Lesson: none\nCause: bad luck", "Cause:")
        self.check(body + "Lesson: none\nCause: late-answer, oops", "Cause:")
        self.check(body + "Lesson: none, a one-off typo\n- Cause: `late-answer`, money")

    def test_causes(self):
        self.assertEqual(causes("Cause: money, screen."), ["money", "screen"])
        self.assertEqual(causes("No such line"), [])
        self.assertEqual(causes("Cause: <why>"), [])
        self.assertTrue(all(cause == cause.lower() and "," not in cause for cause in CAUSES))

    def test_money(self):
        server = "apps/tavern_server/lib/src"
        yes = [
            f"{server}/bills/services/bill_service.dart", f"{server}/payments/besteron.dart",
            f"{server}/cash_reports/endpoints/a.dart", "apps/tavern_server/migrations/0099_refunds.sql",
            f"{server}/orders/services/order_service.dart",
            f"{server}/statistics/repositories/statistics_repository.dart",
            "packages/tavern_core/lib/src/money.dart", "packages/tavern_core/lib/src/bill_rules.dart",
        ]
        no = [
            "apps/tavern_server/test/bills_test.dart", f"{server}/menu/services/menu.dart",
            "packages/tavern_bills/lib/src/ui/bill.dart",
        ]
        self.assertEqual(money_files([*yes, *no]), yes)
        body = f"Critic: PASS (sonnet, round 1) {ID}\n"
        self.check(body, "money-change", money=yes)
        self.check(body + "Money cases: Repeat: bills_test.dart", "needs opus", money=yes)
        self.check(body.replace("sonnet", "opus") + "Money cases: Repeat: bills_test.dart", money=yes)
        self.check(body + "Money cases: none, only a note on the order", money=yes)
        self.check(body + "Money cases: None of these can happen", "needs opus", money=yes)

    def test_patch_notes(self):
        folder = "apps/corsair/patch_notes/"
        before = [folder + "2027-01-30_a.txt", folder + "2027-01-31_a.txt"]
        for path in [
            "apps/corsair/lib/main.dart", "apps/corsair/web/index.html", "apps/corsair_server/lib/src/a.dart",
            "packages/corsair_core/lib/src/a.dart", "apps/corsair/windows/runner/main.cpp",
            "packages/corsair_table/sounds/a.mp3",
        ]:
            self.assertTrue(lacks_patch_notes(["docs/a.md", path], before, before), path)
            for name in ["2027-01-31_dice.txt", "2027-02-01_dice.txt"]:
                self.assertFalse(lacks_patch_notes([path], [*before, folder + name], before), path)
        code = ["apps/corsair/lib/main.dart"]
        for name in ["README.md", "2027-01-31_dice.md", "2027-01-31.txt", "2027-01-30_late.txt"]:
            self.assertTrue(lacks_patch_notes(code, [*before, folder + name], before), name)
        self.assertTrue(lacks_patch_notes([*code, before[1]], before[:1], before), "only removes a note")
        self.assertFalse(lacks_patch_notes(code, before[:1], []), "the first")
        self.assertFalse(lacks_patch_notes([
            "packages/corsair_core/test/a_test.dart", "apps/tavern/lib/main.dart", "packages/realm_ui/lib/a.dart",
            "apps/corsair/AGENTS.md", "deploy/corsair/compose.yaml",
        ], before, before))
        body = f"Critic: PASS (sonnet, round 1) {ID}\n"
        self.check(body, "what do players", no_notes=True)
        self.check(body + "Patch notes: none", "what do players", no_notes=True)
        self.check(body + "Patch notes: none, only moves files", no_notes=True)

    def test_features(self):
        code = ["apps/corsair/lib/main.dart"]
        for note in ["New: Dice.\n", "Fixed: A typo.\nBetter: Dice roll.\n"]:
            self.assertTrue(lacks_features(code, ["Fixed: A typo.\n", note]), note)
            self.assertFalse(lacks_features([*code, "docs/apps/corsair/features.md"], [note]), note)
        self.assertFalse(lacks_features(code, []))
        self.assertFalse(lacks_features(code, ["Fixed: New: and Better: are read only at the start.\n"]))
        body = f"Critic: PASS (sonnet, round 1) {ID}\n"
        self.check(body, "what can Corsair do now", no_features=True)
        self.check(body + "Feature list: none", "what can Corsair do now", no_features=True)
        self.check(body + "Feature list: none, it only got faster", no_features=True)

    def test_size(self):
        big = classify({"docs/a.md": 1201})
        self.check("", "split the PR", report=big)
        self.check("Too big because: generated table", report=big)
        self.check("", report=classify({"docs/a.md": 1200}))
        self.check("", report=classify({"docs/a.md": 1, "packages/x/test/a_test.dart": 900}))

    def test_sensitive_lines_and_evals(self):
        body = f"Critic: PASS (sonnet, round 1) {ID}\n"
        self.check(body, "Sensitive lines", sensitive=["a.dart"])
        self.check(body + "Sensitive lines: a label, no key", sensitive=["a.dart"])
        for said in ("Tier 4", "**tier 4**, a payment", "Tier4\nSensitive lines: harmless"):
            self.check(body + f"Sensitive lines: {said}", "needs opus", sensitive=["a.dart"])
        self.check(body, "evals", evals=["critic"])
        self.check(body + "Evals: critic, not run", "evals", evals=["critic"])
        self.check(body + "Evals: critic, 8/8 verdicts", "`new-x`", evals=["critic", "new-x"])
        self.check(body + "- Evals: critic, 8/8 verdicts", evals=["critic"])

    def test_which_files_need_evals(self):
        yes = [".claude/agents/critic.md", ".claude/skills/new-endpoint/SKILL.md"]
        no = [".claude/skills/preview/SKILL.md", ".claude/agents/doc-writer.md", "docs/A.md"]
        self.assertEqual(needs_evals([*yes, *no]), ["critic", "new-endpoint"])
        # Removing the case in the same PR is no way out.
        gone = [".claude/skills/preview/SKILL.md", "evals/skills/preview.json"]
        self.assertEqual(needs_evals(gone), ["preview"])


if __name__ == "__main__":
    unittest.main()
