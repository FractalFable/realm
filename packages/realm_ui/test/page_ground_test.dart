import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_ui/realm_ui.dart';

void main() {
  Color groundOf(Brightness brightness) =>
      RealmStyle.neutral(brightness: brightness).colors.ground;

  String css(Color color) =>
      '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

  test('each web app starts on a page in the ground of the app', () {
    final pages = [
      for (final app in Directory('../../apps').listSync())
        if (File('${app.path}/web/index.html') case final page
            when page.existsSync() &&
                // Has a ground of its own, and compares it itself.
                !File('${app.path}/test/page_color_test.dart').existsSync())
          page,
    ];

    expect(pages, isNotEmpty);
    for (final page in pages) {
      final html = page.readAsStringSync();
      expect(
        html,
        contains(
          'html, body { background: ${css(groundOf(Brightness.light))}; }',
        ),
        reason: page.path,
      );
      expect(
        html,
        contains(
          '@media (prefers-color-scheme: dark) { '
          'html, body { background: ${css(groundOf(Brightness.dark))}; } }',
        ),
        reason: page.path,
      );
    }
  });

  for (final brightness in Brightness.values) {
    testWidgets('bars above the app have its ground in $brightness', (
      tester,
    ) async {
      await tester.pumpWidget(
        RealmApp(
          title: 'Example',
          brightness: brightness,
          home: const SizedBox.shrink(),
        ),
      );

      expect(
        tester.widget<Title>(find.byType(Title)).color,
        groundOf(brightness),
      );
    });
  }
}
