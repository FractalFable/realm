import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

void main() {
  final branding = AppBranding(
    name: 'Example Realm',
    primaryColorArgb: 0xFF6B2D5C,
  );

  test('buildRealmTheme creates a seeded light theme by default', () {
    final theme = buildRealmTheme(branding);
    final expectedScheme = ColorScheme.fromSeed(
      seedColor: Color(branding.primaryColorArgb),
    );

    expect(theme.brightness, Brightness.light);
    expect(theme.colorScheme.brightness, Brightness.light);
    expect(theme.colorScheme.primary, expectedScheme.primary);
  });

  test('buildRealmTheme supports dark brightness via dot shorthand', () {
    final theme = buildRealmTheme(branding, brightness: .dark);
    final expectedScheme = ColorScheme.fromSeed(
      seedColor: Color(branding.primaryColorArgb),
      brightness: Brightness.dark,
    );

    expect(theme.brightness, Brightness.dark);
    expect(theme.colorScheme.brightness, Brightness.dark);
    expect(theme.colorScheme.primary, expectedScheme.primary);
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
    double contrast(Color a, Color b) {
      final (x, y) = (a.computeLuminance(), b.computeLuminance());
      return (max(x, y) + 0.05) / (min(x, y) + 0.05);
    }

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
            contrast(text, background),
            greaterThanOrEqualTo(4.5),
            reason: '${color.toRadixString(16)} ${brightness.name} $index',
          );
        }
      }
    }
  });
}
