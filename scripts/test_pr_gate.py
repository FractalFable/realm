"""Run with: python3 scripts/test_pr_gate.py"""

import unittest

from changes import classify
from pr_gate import problems

ID = "0123456789ab"
OTHER = "ba9876543210"
TIER3 = classify({"scripts/changes.py": 10})


class Problems(unittest.TestCase):
    def check(self, body, *expected, report=TIER3):
        found = problems(report, ID, body)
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
        self.check(f"Critic: PASS (haiku, round 1) {ID}", "needs a sonnet review")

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
        big = classify({"docs/a.md": 501})
        self.check("", "split the PR", report=big)
        self.check("Too big because: generated table", report=big)
        self.check("", report=classify({"docs/a.md": 500}))
        self.check("", report=classify({"docs/a.md": 1, "packages/x/test/a_test.dart": 900}))


if __name__ == "__main__":
    unittest.main()
