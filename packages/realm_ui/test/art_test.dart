import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

void main() {
  for (final brightness in Brightness.values) {
    for (final color in const [0xFF6B2D5C, 0xFFFFFF00]) {
      testWidgets('paints the forest and the dragon at any size, '
          '${brightness.name} $color', (tester) async {
        final semantics = tester.ensureSemantics();
        for (final size in const [Size(1, 1), Size(320, 568), Size(2560, 90)]) {
          tester.view
            ..physicalSize = size
            ..devicePixelRatio = 1;
          await tester.pumpWidget(
            RealmTheme(
              style: RealmStyle(
                AppBranding(name: 'Example Venue', primaryColorArgb: color),
                brightness: brightness,
              ),
              child: const Directionality(
                textDirection: .ltr,
                child: ForestScene(
                  child: Center(child: SleepingDragon(width: 100)),
                ),
              ),
            ),
          );
          expect(tester.takeException(), isNull);
        }
        addTearDown(tester.view.reset);
        // Nothing to hear.
        expect(find.semantics.byPredicate((_) => true), findsNothing);
        semantics.dispose();
      });
    }
  }
}
