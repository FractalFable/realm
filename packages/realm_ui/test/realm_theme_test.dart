import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

void main() {
  final branding = AppBranding(
    name: 'Example Realm',
    primaryColorArgb: 0xFF6B2D5C,
  );

  for (final brightness in Brightness.values) {
    test('gives Material the forest colors, ${brightness.name}', () {
      final theme = buildRealmTheme(branding, brightness: brightness);
      final style = RealmStyle(branding, brightness: brightness);

      expect(theme.brightness, brightness);
      expect(theme.colorScheme.brightness, brightness);
      expect(theme.colorScheme.primary, style.colors.brand);
      expect(theme.scaffoldBackgroundColor, style.colors.ground);
      expect(theme.extension<RealmStyle>(), style);
    });
  }

  test('is light unless asked otherwise', () {
    expect(buildRealmTheme(branding).brightness, Brightness.light);
  });

  test('outlined buttons show the keyboard focus', () {
    final colors = RealmStyle(branding).colors;
    final side = buildRealmTheme(branding).outlinedButtonTheme.style!.side!;
    expect(side.resolve({})!.color, colors.lineStrong);
    expect(side.resolve({WidgetState.disabled})!.color, colors.line);
    final focused = side.resolve({WidgetState.focused})!;
    expect((focused.color, focused.width), (colors.brand, 2));
  });

  test('keeps the exact color of the operator where it can be read', () {
    const color = Color(0xFF6B2D5C);
    expect(RealmColors.of(color, .light).brand, color);
    expect(RealmColors.of(color, .dark).brand, isNot(color));
  });

  test('distinct primaryColorArgb values produce distinct theme primaries', () {
    final altBranding = branding.copyWith(primaryColorArgb: 0xFF1B5E20);

    final firstTheme = buildRealmTheme(branding);
    final secondTheme = buildRealmTheme(altBranding);

    expect(
      firstTheme.colorScheme.primary,
      isNot(equals(secondTheme.colorScheme.primary)),
    );
  });

  test('accepts VenueBranding subtype seamlessly', () {
    final venueBranding = VenueBranding(
      name: 'Example Venue',
      primaryColorArgb: 0xFF6B2D5C,
    );

    final theme = buildRealmTheme(venueBranding);
    expect(
      theme.colorScheme.primary,
      buildRealmTheme(branding).colorScheme.primary,
    );
  });

  test('text stays readable whatever color the operator picks', () {
    for (final color in const [
      0xFFFFFFFF, 0xFF000000, 0xFF808080, 0xFFF5F5DC, 0xFFFFFFCC, //
      0xFFFFFF00, 0xFF00FF00, 0xFF00FFFF, 0xFFFF00FF, 0xFFFFA500, //
      0xFFFF0000, 0xFF0000FF, 0xFF6B2D5C, 0xFF1B5E20,
    ]) {
      for (final brightness in Brightness.values) {
        final scheme = buildRealmTheme(
          branding.copyWith(primaryColorArgb: color),
          brightness: brightness,
        ).colorScheme;
        for (final (index, (text, background)) in [
          (scheme.onSurface, scheme.surfaceContainerHighest),
          (scheme.onSurfaceVariant, scheme.surfaceContainerHighest),
          (scheme.primary, scheme.surfaceContainerHighest),
          (scheme.error, scheme.surfaceContainerHigh),
          (scheme.onPrimary, scheme.primary),
          (scheme.onPrimaryContainer, scheme.primaryContainer),
          (scheme.onSecondaryContainer, scheme.secondaryContainer),
          (scheme.onTertiaryContainer, scheme.tertiaryContainer),
          (scheme.onErrorContainer, scheme.errorContainer),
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
