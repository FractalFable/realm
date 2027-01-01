import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_art/src/widgets/slanted_bar.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_results/src/ui/results_look.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

void main() {
  RealmColors colorsOf(Brightness brightness, [int brand = 0xFFB71C1C]) =>
      RealmColors.of(Color(brand), brightness, finish: .ink);

  test('is green only if the number shown is more than 50%', () {
    final colors = colorsOf(.dark);
    for (final (wins, matches, color) in [
      (0, 0, colors.inkSoft),
      (0, 5, colors.ember),
      (1, 2, colors.ember),
      // Shown as 50%.
      (502, 1000, colors.ember),
      (51, 100, colors.leaf),
      (1, 1, colors.leaf),
    ]) {
      expect(
        rateColor(colors, WinCount(wins: wins, matches: matches)),
        color,
        reason: '$wins of $matches',
      );
    }
  });

  for (final (matches, isStriped) in [(9, true), (10, false)]) {
    testWidgets('has stripes for $matches matches: $isStriped', (tester) async {
      await tester.pumpWidget(
        RealmApp(
          title: 'Example',
          branding: AppBranding(name: 'Example', primaryColorArgb: 0xFFB71C1C),
          home: RateBar(count: WinCount(wins: 3, matches: matches)),
        ),
      );
      final bar = tester.widget<CustomPaint>(
        find.descendant(
          of: find.byType(RateBar),
          matching: find.byType(CustomPaint),
        ),
      );
      expect((bar.painter! as SlantedBarPainter).isStriped, isStriped);
    });
  }

  test('keeps text readable on the colors of every Leader', () {
    for (final brightness in Brightness.values) {
      for (final brand in [0xFFB71C1C, 0xFF1565C0, 0xFFF9A825, 0xFF777777]) {
        final colors = colorsOf(brightness, brand);
        for (final color in CardColor.values) {
          final paper = tintedSurface(
            colors,
            cardColorAccent(color, brightness),
            0.5,
          );
          expect(paper, isNot(colors.surface), reason: '$color, $brightness');
          for (final ink in [
            colors.ink,
            colors.inkSoft,
            colors.leaf,
            colors.ember,
          ]) {
            expect(
              RealmColors.contrast(ink, paper),
              greaterThanOrEqualTo(4.6),
              reason: '$ink on $color, $brightness',
            );
          }
        }
      }
    }
  });
}
