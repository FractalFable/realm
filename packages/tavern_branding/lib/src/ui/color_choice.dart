import 'package:material_ui/material_ui.dart';

import 'branding_strings.dart';

/// Colors to start from. Any other can be typed.
const suggestedColors = [
  0xFF6B2D5C,
  0xFFB3261E,
  0xFFC4500C,
  0xFFB8860B,
  0xFF1B5E20,
  0xFF00695C,
  0xFF1A4F8B,
  0xFF5F6368,
];

/// The suggested colors, to tap on.
class ColorChoice extends StatelessWidget {
  /// Creates a choice where [selected] has a tick, if it is one of them.
  const ColorChoice({
    required this.selected,
    required this.onSelected,
    super.key,
  });

  /// The color now, or `null` if what was typed is none.
  final int? selected;

  /// Called with the color that was tapped. `null` while nothing can change.
  final ValueChanged<int>? onSelected;

  @override
  Widget build(BuildContext context) {
    final names = BrandingStrings.of(context).colors;
    return Wrap(
      spacing: 4,
      runSpacing: 4,
      children: [
        for (final (index, color) in suggestedColors.indexed)
          Semantics(
            identifier: 'tavern_branding_color_$index',
            selected: color == selected,
            child: IconButton(
              key: ValueKey('tavern_branding_color_$index'),
              tooltip: names[index],
              style: IconButton.styleFrom(
                backgroundColor: Color(color),
                foregroundColor: Colors.white,
                disabledBackgroundColor: Color(color),
                disabledForegroundColor: Colors.white,
                side: BorderSide(color: Theme.of(context).colorScheme.outline),
              ),
              onPressed: switch (onSelected) {
                null => null,
                final select => () => select(color),
              },
              icon: Icon(color == selected ? Icons.check : null),
            ),
          ),
      ],
    );
  }
}
