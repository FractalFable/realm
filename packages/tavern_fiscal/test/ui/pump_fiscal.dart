import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

const phone = Size(390, 844);
const desktop = Size(1280, 800);

Finder key(String name) => find.byKey(ValueKey('tavern_fiscal_$name'));

/// Shows [child] in the app's theme.
Future<void> pumpFiscal(
  WidgetTester tester,
  Widget child, {
  Brightness brightness = .light,
  int seed = 0xFF6B2D5C,
  Size size = phone,
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      key: UniqueKey(),
      theme: buildRealmTheme(
        VenueBranding(name: 'Example Venue', primaryColorArgb: seed),
        brightness: brightness,
      ),
      home: Scaffold(body: child),
    ),
  );
  await tester.pumpAndSettle();
}

/// Scrolls to the control and taps on it.
Future<void> tap(WidgetTester tester, String name) async {
  if (key(name).evaluate().isEmpty) {
    // The list only builds what is near, so look from the top.
    tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position
        .jumpTo(0);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(key(name), 200);
  }
  await tester.ensureVisible(key(name));
  await tester.pumpAndSettle();
  await tester.tap(key(name));
  await tester.pumpAndSettle();
}

/// Shows what [build] makes in light and dark, with two brands, on a phone and
/// a desktop, runs [check], and checks the accessibility guidelines each time.
Future<void> checkEverywhere(
  WidgetTester tester,
  Widget Function() build, [
  Future<void> Function()? check,
]) async {
  final semantics = tester.ensureSemantics();
  for (final size in [phone, desktop]) {
    for (final brightness in Brightness.values) {
      for (final seed in [0xFF6B2D5C, 0xFF00695C]) {
        await pumpFiscal(
          tester,
          build(),
          brightness: brightness,
          seed: seed,
          size: size,
        );
        await check?.call();
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      }
    }
  }
  semantics.dispose();
}
