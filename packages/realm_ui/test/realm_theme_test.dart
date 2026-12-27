import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

void main() {
  final branding = AppBranding(
    name: 'Example Realm',
    primaryColorArgb: 0xFF6B2D5C,
  );

  test('is light unless asked otherwise', () {
    expect(RealmStyle(branding).brightness, Brightness.light);
    expect(RealmStyle.neutral().brightness, Brightness.light);
  });

  test('keeps the exact color of the operator where it can be read', () {
    const color = Color(0xFF6B2D5C);
    expect(RealmColors.of(color, .light).brand, color);
    expect(RealmColors.of(color, .dark).brand, isNot(color));
  });

  test('another color gives another look, another name does not', () {
    final style = RealmStyle(branding);
    expect(
      style,
      isNot(RealmStyle(branding.copyWith(primaryColorArgb: 0xFF1B5E20))),
    );
    expect(style, isNot(RealmStyle(branding, brightness: .dark)));
    expect(
      style,
      RealmStyle(
        VenueBranding(name: 'Example Venue', primaryColorArgb: 0xFF6B2D5C),
      ),
    );
  });

  testWidgets('comes from the nearest theme, or else is neutral', (
    tester,
  ) async {
    late RealmStyle found;
    final probe = Builder(
      builder: (context) {
        found = RealmStyle.of(context);
        return const SizedBox.shrink();
      },
    );
    await tester.pumpWidget(RealmTheme(style: .new(branding), child: probe));
    expect(found, RealmStyle(branding));

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(platformBrightness: .dark),
        child: probe,
      ),
    );
    expect(found, RealmStyle.neutral(brightness: .dark));
  });

  test('text stays readable whatever color the operator picks', () {
    for (final color in const [
      0xFFFFFFFF, 0xFF000000, 0xFF808080, 0xFFF5F5DC, 0xFFFFFFCC, //
      0xFFFFFF00, 0xFF00FF00, 0xFF00FFFF, 0xFFFF00FF, 0xFFFFA500, //
      0xFFFF0000, 0xFF0000FF, 0xFF6B2D5C, 0xFF1B5E20,
    ]) {
      for (final brightness in Brightness.values) {
        final colors = RealmColors.of(Color(color), brightness);
        final RealmColors(:ground, :surface, :raised, :sunken) = colors;
        final grounds = [ground, surface, raised, sunken];
        final tints = [colors.leafSoft, colors.emberSoft, colors.dangerSoft];
        for (final (index, (text, background)) in [
          for (final ground in grounds) ...[
            (colors.ink, ground),
            (colors.inkSoft, ground),
            (colors.leaf, ground),
            (colors.ember, ground),
            (colors.danger, ground),
            (colors.rare, ground),
          ],
          for (final ground in [...grounds, ...tints]) (colors.brand, ground),
          (colors.onBrand, colors.brand),
          (colors.onBrandSoft, colors.brandSoft),
          (colors.onLeafSoft, colors.leafSoft),
          (colors.onEmberSoft, colors.emberSoft),
          (colors.onDanger, colors.danger),
          (colors.onDangerSoft, colors.dangerSoft),
          (colors.onNight, colors.night),
        ].indexed) {
          expect(
            RealmColors.contrast(text, background),
            greaterThanOrEqualTo(4.5),
            reason: '${color.toRadixString(16)} ${brightness.name} $index',
          );
        }
      }
    }
  });
}
