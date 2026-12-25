"""Run with: python3 scripts/test_pr_history.py"""

import unittest
from unittest import mock

import pr_history
from pr_history import by_cause, details, report, slow_jobs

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
        failed = f"Critic: PASS (sonnet, round 2) {ID}\n"
        prs = [
            pr(1, "feat: a", failed + "Cause: late-answer, money"),
            pr(2, "feat: b", "- `critic` (sonnet): FAIL with 1 finding, then PASS"),
            pr(3, "fix: c", ""),
            pr(4, "feat: d", failed + "Cause: money"),
        ]
        run = {"head_branch": "x", "display_title": "feat: a", "html_url": "u"}
        text = report(prs, [run])
        self.assertIn("4 PRs merged, 3 failed their first review, 1 fixed a bug, 1 CI runs", text)
        for part in ("2 money: #1 #4", "1 late-answer: #1", "1 unnamed: #2", "#3 fix: c", "x: feat: a u"):
            self.assertIn(part, text)
        self.assertEqual(next(iter(by_cause(prs))), "money")

    def test_random_and_slow_jobs_are_never_nothing(self):
        self.assertIn("so random:\n  tests (2)", report([], [], reruns=["tests (2)"]))
        self.assertIn("flows: 16 minutes", report([], [], slow=["flows: 16 minutes"]))

    def test_details(self):
        body = f"- Critic: PASS (sonnet, round 2) {ID}\n- Round 1 found a race\n- Lesson: a test\nOther"
        text = details([pr(1, "feat: a", body)])
        for part in ("#1 feat: a", "Round 1 found a race", "Lesson: a test"):
            self.assertIn(part, text)
        self.assertNotIn("Other", text)
        self.assertEqual(details([]), "No PRs.")


class Jobs(unittest.TestCase):
    def test_slow(self):
        job = {"name": "flows", "started_at": "2026-01-01T10:00:00Z", "completed_at": "2026-01-01T10:15:00Z"}
        quick = {**job, "completed_at": "2026-01-01T10:14:00Z"}
        self.assertEqual(slow_jobs([job, quick, {**job, "completed_at": None}]), ["flows: 15 minutes"])

    def test_only_a_job_that_failed_before_counts_as_random(self):
        def job(name, conclusion):
            return {"name": name, "conclusion": conclusion, "html_url": "u"}

        jobs = [job("tests (2)", "failure"), job("flows", "success"), job("gate", "failure"), job("check", "failure")]
        runs = [{"id": 1, "run_attempt": 1, "display_title": "a"}, {"id": 2, "run_attempt": 2, "display_title": "b"}]
        with mock.patch.object(pr_history, "get", return_value={"jobs": jobs}) as get:
            self.assertEqual(pr_history.passed_on_rerun("r", runs), ["tests (2): b u"])
        self.assertEqual(get.call_count, 1)


if __name__ == "__main__":
    unittest.main()
