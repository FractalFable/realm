"""Run with: python3 scripts/test_pr_history.py"""

import unittest

from pr_history import report

ID = "0123456789ab"


def pr(number, title, body):
    return {"number": number, "title": title, "body": body}


class Report(unittest.TestCase):
    def test_nothing_to_learn(self):
        clean = pr(1, "feat: a", f"Critic: PASS (sonnet, round 1) {ID}")
        docs = pr(2, "docs: b", None)
        flows = pr(3, "feat: c", "Broken menu: `FLOWS_FAILED`\n- `critic`: PASS")
        self.assertEqual(report([clean, docs, flows], []), "NOTHING_TO_LEARN: 3 PRs merged")

    def test_failed_reviews_fixes_and_ci(self):
        body = f"- Critic: PASS (sonnet, round 2) {ID}\n- Round 1 found a race\n- Lesson: a test\nOther"
        old = "- `critic` (sonnet): FAIL with 1 finding, then PASS"
        run = {"head_branch": "x", "display_title": "feat: a", "html_url": "u"}
        text = report([pr(1, "feat: a", body), pr(2, "feat: b", old), pr(3, "fix: c", "")], [run])
        self.assertIn("3 PRs merged, 2 failed their first review, 1 fixed a bug, 1 CI runs", text)
        for part in ("Round 1 found a race", "Lesson: a test", "FAIL with 1", "#3 fix: c", "x: feat: a u"):
            self.assertIn(part, text)
        self.assertNotIn("Other", text)


if __name__ == "__main__":
    unittest.main()
