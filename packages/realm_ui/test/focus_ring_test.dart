import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

void main() {
  final ring = find.byKey(const ValueKey('realm_focus_ring'));

  Future<void> pump(
    WidgetTester tester, {
    int color = 0xFF6B2D5C,
    Brightness brightness = .light,
  }) => tester.pumpWidget(
    MaterialApp(
      key: UniqueKey(),
      theme: buildRealmTheme(
        AppBranding(name: 'Example Realm', primaryColorArgb: color),
        brightness: brightness,
      ),
      builder: (_, child) => FocusRing(child: child!),
      home: Scaffold(
        appBar: AppBar(title: const Text('Example')),
        body: ListView(
          children: [
            FilledButton(onPressed: () {}, child: const Text('One')),
            const TextField(),
            FilledButton(onPressed: () {}, child: const Text('Two')),
            const SizedBox(height: 2000),
          ],
        ),
      ),
    ),
  );

  PaintPattern around(WidgetTester tester, String text) {
    final button = find.widgetWithText(FilledButton, text);
    final material = find.descendant(
      of: button,
      matching: find.byType(Material),
    );
    final rrect = RRect.fromRectAndRadius(
      tester.getRect(material).inflate(2),
      const Radius.circular(10),
    );
    return paints
      ..rrect(rrect: rrect)
      ..rrect(rrect: rrect);
  }

  Future<void> tab(WidgetTester tester) async {
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
  }

  testWidgets('follows the keyboard, but leaves text fields alone', (
    tester,
  ) async {
    for (final (color, brightness) in const [
      (0xFF6B2D5C, Brightness.light),
      (0xFFFFFF00, Brightness.dark),
    ]) {
      await pump(tester, color: color, brightness: brightness);
      expect(ring, paintsNothing);
      await tab(tester);
      expect(ring, around(tester, 'One'));
      await tab(tester);
      expect(ring, paintsNothing);
      await tab(tester);
      expect(ring, around(tester, 'Two'));
    }
  });

  testWidgets('goes away with a tap, and comes back with the keyboard', (
    tester,
  ) async {
    await pump(tester);
    await tab(tester);
    await tester.tap(find.text('Example'));
    await tester.pumpAndSettle();
    expect(ring, paintsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    expect(ring, around(tester, 'One'));
  });

  testWidgets('moves with the page, and does not stay behind', (tester) async {
    await pump(tester);
    await tab(tester);
    final list = tester.state<ScrollableState>(
      find
          .byWidgetPredicate(
            (widget) => widget is Scrollable && widget.axis == .vertical,
          )
          .first,
    );
    list.position.jumpTo(20);
    await tester.pumpAndSettle();
    expect(ring, around(tester, 'One'));
    list.position.jumpTo(500);
    await tester.pumpAndSettle();
    expect(ring, paintsNothing);
  });
}
