import 'package:material_ui/material_ui.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_core/tavern_core.dart';

import 'branding_strings.dart';

/// How the apps look with [branding], on a light and on a dark device.
class BrandingPreview extends StatelessWidget {
  /// Creates a preview, in which [heading] draws the name and the logo.
  const BrandingPreview({
    required this.branding,
    required this.heading,
    super.key,
  });

  /// What to show.
  final VenueBranding branding;

  /// Draws the top of the app.
  final Widget Function(VenueBranding branding) heading;

  @override
  Widget build(BuildContext context) {
    final strings = BrandingStrings.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth < 520
            ? constraints.maxWidth
            : (constraints.maxWidth - 16) / 2;
        return Wrap(
          spacing: 16,
          runSpacing: 16,
          children: [
            for (final (brightness, label) in [
              (Brightness.light, strings.light),
              (Brightness.dark, strings.dark),
            ])
              SizedBox(
                width: width,
                child: Column(
                  crossAxisAlignment: .start,
                  spacing: 4,
                  children: [
                    Text(label),
                    Theme(
                      data: buildRealmTheme(branding, brightness: brightness),
                      child: _SmallApp(
                        heading: heading(branding),
                        strings: strings,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

class _SmallApp extends StatelessWidget {
  const _SmallApp({required this.heading, required this.strings});

  final Widget heading;
  final BrandingStrings strings;

  @override
  Widget build(BuildContext context) {
    final ThemeData(:colorScheme, :textTheme) = Theme.of(context);
    return Material(
      color: colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: .circular(12),
        side: BorderSide(color: colorScheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: .stretch,
          spacing: 12,
          children: [
            DefaultTextStyle(
              style: textTheme.titleLarge!.copyWith(
                color: colorScheme.onSurface,
              ),
              child: heading,
            ),
            Row(
              spacing: 8,
              children: [
                Expanded(
                  child: Text(strings.sampleItem, style: textTheme.bodyLarge),
                ),
                // Looks like a button, but there is nothing to order here.
                DecoratedBox(
                  decoration: ShapeDecoration(
                    color: colorScheme.primary,
                    shape: const StadiumBorder(),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 8,
                    ),
                    child: Text(
                      strings.sampleButton,
                      style: textTheme.labelLarge!.copyWith(
                        color: colorScheme.onPrimary,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
