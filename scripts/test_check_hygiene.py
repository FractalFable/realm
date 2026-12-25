"""Run with: python3 scripts/test_check_hygiene.py"""

import unittest

from check_hygiene import ELAPSED_LIMIT_RE


class ElapsedLimit(unittest.TestCase):
    def test_upper_limit(self):
        for text in (
            "expect(watch.elapsed, lessThan(limit));",
            "expect(\n  sw.elapsedMilliseconds,\n  lessThanOrEqualTo(5000),\n);",
            "expect(sw.elapsed.inSeconds, lessThan(3));",
        ):
            self.assertRegex(text, ELAPSED_LIMIT_RE)

    def test_harmless(self):
        for text in (
            "expect(count, lessThan(3));",
            "expect(watch.elapsed, greaterThan(wait));",
            "times.add(watch.elapsed); expect(count, lessThan(3));",
            "expect(ok, isTrue); print(sw.elapsed); expect(count, lessThan(3));",
        ):
            self.assertNotRegex(text, ELAPSED_LIMIT_RE)


if __name__ == "__main__":
    unittest.main()
