import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_a2ui/src/material_theme.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

void main() {
  final branding = AppBranding(
    name: 'Example Realm',
    primaryColorArgb: 0xFF6B2D5C,
  );

  for (final brightness in Brightness.values) {
    test('gives Material the forest colors, ${brightness.name}', () {
      final style = RealmStyle(branding, brightness: brightness);
      final theme = materialThemeOf(style);

      expect(theme.brightness, brightness);
      expect(theme.colorScheme.brightness, brightness);
      expect(theme.colorScheme.primary, style.colors.brand);
      expect(theme.scaffoldBackgroundColor, style.colors.ground);
    });

    test('text stays readable whatever the brand, ${brightness.name}', () {
      for (final color in const [
        0xFFFFFFFF, 0xFF000000, 0xFF808080, 0xFFFFFF00, 0xFF00FFFF, //
        0xFFFFA500, 0xFFFF0000, 0xFF0000FF, 0xFF6B2D5C,
      ]) {
        final scheme = materialThemeOf(
          RealmStyle(
            branding.copyWith(primaryColorArgb: color),
            brightness: brightness,
          ),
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
            reason: '${color.toRadixString(16)} $index',
          );
        }
      }
    });
  }

  test('outlined buttons show the keyboard focus', () {
    final style = RealmStyle(branding);
    final colors = style.colors;
    final side = materialThemeOf(style).outlinedButtonTheme.style!.side!;
    expect(side.resolve({})!.color, colors.lineStrong);
    expect(side.resolve({WidgetState.disabled})!.color, colors.line);
    final focused = side.resolve({WidgetState.focused})!;
    expect((focused.color, focused.width), (colors.brand, 2));
  });
}
