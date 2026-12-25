"""Run with: python3 scripts/test_pr_gate.py"""

import unittest

from changes import classify
from pr_gate import needs_evals, problems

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
        self.check(body, "Lesson:")
        self.check(body + "Lesson: none, a one-off typo")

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
