"""Run with: python3 scripts/test_check_hygiene.py"""

import pathlib
import tempfile
import unittest
from collections import Counter
from contextlib import contextmanager
from unittest import mock

import check_hygiene
from check_hygiene import (
    ELAPSED_LIMIT_RE,
    PACKAGE_IMPORT_RE,
    WORD_RE,
    _check_forbidden_edge,
    unchosen_twins,
    unused_names,
    unused_problems,
)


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


class WebTwins(unittest.TestCase):
    def test_only_the_one_that_does_not_choose(self):
        with tempfile.TemporaryDirectory() as folder:
            lib = pathlib.Path(folder) / "harbor" / "lib"
            lib.mkdir(parents=True)
            for name, text in {
                "store.dart": "",
                "store_web.dart": "import 'other.dart';",
                "other.dart": "",
                "chooses.dart": "export 'store.dart'\n    if (dart.library.js_interop) 'store_web.dart';",
                "type.dart": "export 'store.dart' show Store;",
                "types.dart": "export 'store.dart'\n    show\n        Store,\n        StoreFile;",
                "other_package.dart": "import 'package:lantern/store.dart';",
                "own_package.dart": "import 'package:harbor/store.dart';",
                "barrel.dart": "export 'other.dart';\nexport 'store.dart';",
            }.items():
                (lib / name).write_text(text)
            self.assertEqual(
                unchosen_twins(lib),
                [(lib / "barrel.dart", "store.dart"), (lib / "own_package.dart", "package:harbor/store.dart")],
            )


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


class UnusedNames(unittest.TestCase):
    def names(self, text, elsewhere=""):
        return [name for _, name in unused_names(text, Counter(WORD_RE.findall(text + elsewhere)))]

    def test_finds_every_kind(self):
        for text, name in (
            ("class Lantern(final int light);", "Lantern"),
            ("final class const Lantern({super.key}) extends Widget {", "Lantern"),
            ("enum Harbor { north }", "Harbor"),
            ("typedef Lighter = void Function();", "Lighter"),
            ("const double beamWidth = 3;", "beamWidth"),
            ("Set<String> shipsOf(Harbor harbor) {", "shipsOf"),
            ("  Map<String, List<int>> get cargo => _cargo;", "cargo"),
            ("  final int? depth;", "depth"),
            ("  static T firstOf<T>(List<T> all) => all.first;", "firstOf"),
            ("  Lantern.blank({required int light})", "blank"),
            ("  Future<void> sail() async {", "sail"),
            ("  final void Function(int seconds)? onTick;", "onTick"),
            ("  Iterable<int> get waves sync* {", "waves"),
            ("  static T latest<T extends Comparable<T>>(List<T> all) => all.last;", "latest"),
            ("class const Lantern._(final int light);", "Lantern"),
            ("class const Beam(final int light, {final int? width});", "light"),
            ("class const Beam(final int light, {final int? width});", "width"),
            ("class const Beam({\n  required final Map<String, int> width,\n});", "width"),
            ("class const Beam({\n  final double width = 3,\n});", "width"),
            ("Future<(Map<String, int>, List<int>)>\nshipsOf(int harbor) async {", "shipsOf"),
            ("  static Future<Map<String, int>>\n  shipsOf(int harbor) async {", "shipsOf"),
        ):
            self.assertIn(name, self.names(text), text)
            self.assertNotIn(name, self.names(text, f" {name}"), text)

    def test_leaves_out_what_is_no_declaration(self):
        for text in (
            "    return Lantern(3);",
            "  return Lantern(3);",
            "    final light = beam();",
            "class A extends Lantern {",
            "  int get a => lights();",
            "// class Lantern {",
            "import 'package:a/lantern.dart' show Lantern;",
            "extension LanternLight on int {",
            "  int get _depth => 3;",
            "  int get a => 3; // milliseconds",
            "/* The class Lantern;\nint depth;\n*/",
            "const a = '''\nINSERT INTO ships VALUES (1)\nON CONFLICT DO NOTHING\n''';",
            "  int get a => b('it // is a Lantern');",
            "void a() {\n  lights(3);\n}",
            "  final void Function(int seconds) a;",
            "  final void Function(int seconds, void Function(int depth) next) a;",
            "class const A({required final bool Function(Card card, Zone zone) a});",
            "enum a {\n  north,\n  south;\n}",
        ):
            unused = set(self.names(text)) - {"A", "a"}
            self.assertFalse(unused, text)

    def test_what_may_stay(self):
        for above in ("  @override", "  @visibleForTesting", "  // realm-allow-unused: a tool uses it.",
                      "  @pragma('vm:entry-point')", "  @Preview(\n    name: 'Depth',\n    size: Size(3, 4),\n  )"):
            self.assertFalse(self.names(f"{above}\n  int depth() => 3;"), above)
        self.assertTrue(self.names("  @override\n  int width(\n    int a,\n  )\n  int depth() => 3;"))
        self.assertFalse(self.names("  @override\n  // Said again.\n  int depth() => 3;"))
        self.assertTrue(self.names("  // realm-allow-unused:\n  int depth() => 3;"))
        self.assertTrue(self.names("  @override\n  int width() => 3;\n  int depth() => 3;"))
        fake = "final class FakeHarbor implements Harbor {\n  void emitShip() {}\n}\nint depth() => 3;"
        self.assertNotIn("emitShip", self.names(fake))

    def test_reads_the_right_folders(self):
        files = {
            "packages/corsair_a/lib/src/a.dart": "class Lantern;\nclass Harbor;\nclass Beam;\nclass Keel;\nclass Mast;",
            "packages/corsair_a/lib/testing.dart": "class FogHorn;",
            "packages/corsair_a/test/a_test.dart": "final a = Lantern();",
            "packages/corsair_a/lib/src/b.dart": "// A Harbor.\nfinal _b = 1; // Of a Beam.",
            "packages/tavern_a/lib/a.dart": "class Anchor;\nfinal _c = '${Keel()}';",
            "apps/corsair/bin/a.dart": "void main() => Mast();",
        }
        with repository(files):
            errors = []
            check_hygiene.check_unused_names(errors)
        self.assertEqual([error.split("'")[1] for error in errors], ["Lantern", "Harbor", "Beam"])

    def test_a_file_waits_until_all_of_it_is_used(self):
        text = "// realm-allow-unused-file: the screens come next.\nint depth() => 3;\nint width() => 3;"
        problems = lambda text, elsewhere: unused_problems(text, Counter(WORD_RE.findall(text + elsewhere)))
        self.assertEqual(problems(text, ""), [])
        self.assertEqual(problems(text, " depth"), [])
        self.assertIn("all of it is used now", problems(text, " depth width")[0])
        self.assertIn(":2: nothing", problems(text.replace(": the screens come next.", ":"), " width")[0])


class CorsairSizes(unittest.TestCase):
    long = "packages/corsair_a/lib/long.dart"

    def errors(self, files, long_files=None):
        errors = []
        with repository(files), mock.patch.object(check_hygiene, "LONG_FILES", long_files or {}):
            check_hygiene.check_corsair_sizes(errors)
        return errors

    def test_files(self):
        self.assertFalse(self.errors({self.long: "\n" * 1500}))
        self.assertIn("1501 lines", self.errors({self.long: "\n" * 1501})[0])
        self.assertFalse(self.errors({"packages/tavern_a/lib/long.dart": "\n" * 1501}))
        self.assertFalse(self.errors({"packages/corsair_a/test/long.dart": "\n" * 1501}))

    def test_long_files(self):
        self.assertFalse(self.errors({self.long: "\n" * 1600}, {self.long: 1600}))
        self.assertIn("limit of 1600", self.errors({self.long: "\n" * 1601}, {self.long: 1600})[0])
        for files in ({self.long: "\n" * 1500}, {}):
            self.assertIn("take it out", self.errors(files, {self.long: 1600})[0])

    def test_notes(self):
        for path, limit in (("docs/apps/corsair/a.md", 30_000), ("docs/apps/CORSAIR.md", 15_000)):
            self.assertFalse(self.errors({path: "a" * limit}))
            self.assertIn(f"limit of {limit}", self.errors({path: "a" * (limit + 1)})[0])


@contextmanager
def repository(files):
    with tempfile.TemporaryDirectory() as folder:
        root = pathlib.Path(folder)
        for path, text in files.items():
            (root / path).parent.mkdir(parents=True, exist_ok=True)
            (root / path).write_text(text, encoding="utf-8")
        with mock.patch.object(check_hygiene, "ROOT", root):
            yield


if __name__ == "__main__":
    unittest.main()
