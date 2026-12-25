import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

/// The control called [name].
Finder control(String name) => find.byKey(ValueKey('tavern_trivia_host_$name'));

/// Shows [screen] in the frame of an app.
Future<void> pumpScreen(
  WidgetTester tester,
  Widget screen, {
  Brightness brightness = .light,
  int seed = 0xFF6B2D5C,
  Size size = const Size(390, 844),
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      theme: buildRealmTheme(
        AppBranding(name: 'Example Venue', primaryColorArgb: seed),
        brightness: brightness,
      ),
      home: Scaffold(body: screen),
    ),
  );
}

/// Taps the control called [name], also if it is further down.
Future<void> tap(WidgetTester tester, String name) async {
  await tester.ensureVisible(control(name));
  await tester.pumpAndSettle();
  await tester.tap(control(name));
  await tester.pumpAndSettle();
}

/// Checks contrast, sizes and labels of what is on the screen.
Future<void> expectAccessible(WidgetTester tester) async {
  await expectLater(tester, meetsGuideline(textContrastGuideline));
  await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
  await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
  await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
}

/// Looks and sizes to check.
const looks = [
  (Brightness.light, 0xFF6B2D5C, Size(390, 844)),
  (Brightness.dark, 0xFF1B5E20, Size(1280, 800)),
  (Brightness.dark, 0xFF6B2D5C, Size(320, 568)),
];
