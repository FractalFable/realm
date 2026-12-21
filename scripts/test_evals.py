"""Run with: python3 scripts/test_evals.py"""

import re
import unittest

import evals

CASE = {"verdict": "FAIL", "must_find": {"first": "alpha", "second": "beta"}}


class Grade(unittest.TestCase):
    def test_verdict_and_missed_defects(self):
        self.assertEqual(evals.grade_review(CASE, "**FAIL** 1. Alpha"), (True, ["second"]))
        self.assertEqual(evals.grade_review(CASE, "PASS: alpha is handled"), (False, ["first", "second"]))
        self.assertEqual(evals.grade_review({"verdict": "PASS"}, "**PASS**: ok"), (True, []))
        self.assertEqual(evals.grade_review({"verdict": "PASS"}, "no verdict"), (False, []))

    def test_unknown_case(self):
        with self.assertRaisesRegex(SystemExit, "no case typo"):
            evals.critic_cases(["typo"])


class Cases(unittest.TestCase):
    def test_each_case_is_complete_and_its_goal_gives_nothing_away(self):
        for case in evals.critic_cases():
            with self.subTest(case=case["name"]):
                self.assertTrue((evals.ROOT / f"evals/critic/{case['name']}.patch").is_file())
                self.assertEqual(case["verdict"] == "FAIL", "must_find" in case)
                for pattern in case.get("must_find", {}).values():
                    self.assertIsNone(re.search(pattern, case["goal"], re.IGNORECASE))

    def test_each_skill_case_has_a_skill_and_a_check(self):
        for name in (case["name"] for case in evals.skill_cases()):
            self.assertTrue((evals.ROOT / f".claude/skills/{name}/SKILL.md").is_file())
            self.assertTrue((evals.ROOT / f"evals/skills/{name}.sh").is_file())


if __name__ == "__main__":
    unittest.main()
