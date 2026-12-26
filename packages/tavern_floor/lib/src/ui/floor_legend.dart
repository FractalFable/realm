import 'package:material_ui/material_ui.dart';

import 'floor_strings.dart';
import 'table_look.dart';

/// Says what the colors and icons of the tables mean.
class FloorLegend extends StatelessWidget {
  /// Creates the legend.
  const FloorLegend({super.key, this.hasReservations = false});

  /// Whether guests can reserve tables here.
  final bool hasReservations;

  @override
  Widget build(BuildContext context) {
    final strings = FloorStrings.of(context);
    final ThemeData(:colorScheme, :textTheme) = Theme.of(context);
    return Wrap(
      spacing: 16,
      runSpacing: 8,
      crossAxisAlignment: .center,
      children: [
        for (final look in TableLook.values)
          if (look != .reserved || hasReservations)
            Row(
              mainAxisSize: .min,
              spacing: 6,
              children: [
                Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: look.colors(colorScheme).$1,
                    border: .all(color: colorScheme.outline),
                    borderRadius: .circular(6),
                  ),
                  child: look.icon == null
                      ? null
                      : Icon(
                          look.icon,
                          size: 16,
                          color: look.colors(colorScheme).$2,
                        ),
                ),
                Flexible(
                  child: Text(switch (look) {
                    .calling => strings.calling,
                    .hasBill => strings.hasBill,
                    .reserved => strings.reserved,
                    .free => strings.free,
                  }, style: textTheme.bodySmall),
                ),
              ],
            ),
        Text(strings.hint, style: textTheme.bodySmall),
      ],
    );
  }
}
