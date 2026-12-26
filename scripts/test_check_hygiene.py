"""Run with: python3 scripts/test_check_hygiene.py"""

import unittest

from check_hygiene import ELAPSED_LIMIT_RE, PACKAGE_IMPORT_RE, _check_forbidden_edge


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


class OwnLook(unittest.TestCase):
    def errors(self, package, target):
        errors = []
        _check_forbidden_edge("packages", package, target, "here", errors)
        return errors

    def test_only_a2ui_has_material(self):
        for package in ("realm_ui", "tavern_menu", "corsair_board", "tavern_staff"):
            self.assertTrue(self.errors(package, "material_ui"))
            self.assertTrue(self.errors(package, "cupertino_ui"))
            self.assertFalse(self.errors(package, "realm_ui"))
        self.assertFalse(self.errors("realm_a2ui", "material_ui"))

    def test_flutters_own_material(self):
        for library, refused in (
            ("flutter/material.dart", True),
            ("flutter/cupertino.dart", True),
            ("flutter/widgets.dart", False),
            ("material_ui/material_ui.dart", True),
        ):
            target = PACKAGE_IMPORT_RE.search(f"import 'package:{library}';")[1]
            self.assertEqual(bool(self.errors("tavern_menu", target)), refused, library)


if __name__ == "__main__":
    unittest.main()
