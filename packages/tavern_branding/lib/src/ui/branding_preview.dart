import 'package:flutter/widgets.dart';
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
                    RealmTheme(
                      style: RealmStyle(branding, brightness: brightness),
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
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.ground,
        borderRadius: Leaf.card,
        border: Border.all(color: colors.line),
      ),
      child: DefaultTextStyle(
        style: texts.body,
        child: Column(
          crossAxisAlignment: .stretch,
          spacing: 12,
          children: [
            DefaultTextStyle(
              style: texts.heading.copyWith(color: colors.ink),
              child: heading,
            ),
            Row(
              spacing: 8,
              children: [
                Expanded(child: Text(strings.sampleItem, style: texts.body)),
                // Looks like a button, but there is nothing to order here.
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.brand,
                    borderRadius: Leaf.control,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 8,
                    ),
                    child: Text(
                      strings.sampleButton,
                      style: texts.label.copyWith(color: colors.onBrand),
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
