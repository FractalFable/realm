import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:tavern_core/tavern_core.dart';

/// The venue's logo, name and tagline, for an [AppBar].
class VenueTitle extends StatelessWidget {
  /// Creates a title for [branding].
  const VenueTitle({required this.branding, super.key});

  /// Whose name to show.
  final VenueBranding branding;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => Row(
      spacing: 12,
      children: [
        if (branding.logoUrl case final url?)
          // A wide logo must leave room for the name.
          ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: min(96, constraints.maxWidth / 3),
              maxHeight: 36,
            ),
            child: Image.network(
              '$url',
              key: const ValueKey('tavern_venue_logo'),
              fit: .contain,
              // The name is right next to it.
              excludeFromSemantics: true,
              // Shows logos from hosts that do not allow reading them.
              webHtmlElementStrategy: .fallback,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
          ),
        Flexible(
          child: Column(
            crossAxisAlignment: .start,
            mainAxisSize: .min,
            children: [
              Text(branding.name, overflow: .ellipsis),
              if (branding.tagline case final tagline?)
                Text(
                  tagline,
                  overflow: .ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
            ],
          ),
        ),
      ],
    ),
  );
}
