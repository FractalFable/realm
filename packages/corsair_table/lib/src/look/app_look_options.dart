import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'player_look.dart';
import 'player_looks.dart';

/// Lets the player choose the colors of the whole app.
class const AppLookOptions({required final PlayerLooks looks, super.key})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: looks,
    builder: (context, _) {
      final look = looks.look;
      return Column(
        crossAxisAlignment: .stretch,
        spacing: 8,
        children: [
          const Text('Light or dark'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (name, label, brightness) in const [
                ('device', 'Like my device', null),
                ('light', 'Light', Brightness.light),
                ('dark', 'Dark', Brightness.dark),
              ])
                _marked(
                  'corsair_look_$name',
                  (key) => RealmChip(
                    key: key,
                    selected: look.brightness == brightness,
                    onSelected: (_) => looks.look = look.copyWith(
                      brightness: () => brightness,
                    ),
                    child: Text(label),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          const Text('Color of buttons and links'),
          LookColors(
            name: 'app',
            chosen: look.appColor,
            hasDefault: true,
            onChosen: (color) =>
                looks.look = look.copyWith(appColor: () => color),
          ),
        ],
      );
    },
  );
}

/// Every [LookColor] to choose from.
class const LookColors({
  /// Part of what tests find the colors by.
  required final String name,
  required final LookColor? chosen,
  required final ValueChanged<LookColor?> onChosen,

  /// Whether there is also `null`, for the color of the operator.
  final bool hasDefault = false,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Wrap(
    children: [
      if (hasDefault)
        _Swatch(
          id: 'corsair_look_${name}_color_default',
          label: 'Standard color',
          color: null,
          isChosen: chosen == null,
          onPressed: () => onChosen(null),
        ),
      for (final color in LookColor.values)
        _Swatch(
          id: 'corsair_look_${name}_color_${color.name}',
          label: color.label,
          color: color.base,
          isChosen: chosen == color,
          onPressed: () => onChosen(color),
        ),
    ],
  );
}

/// Every [ArrowColor] to choose from.
class const ArrowColors({
  /// Part of what tests find the colors by.
  required final String name,

  /// What the color is for.
  required final String label,
  required final ArrowColor chosen,
  required final ValueChanged<ArrowColor> onChosen,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Wrap(
    children: [
      for (final color in ArrowColor.values)
        _Swatch(
          id: 'corsair_look_${name}_color_${color.name}',
          label: '$label: ${color.label}',
          color: color.body,
          isChosen: chosen == color,
          onPressed: () => onChosen(color),
        ),
    ],
  );
}

/// A control that tests find by [id], in Flutter and in a browser.
Widget _marked(String id, Widget Function(Key key) build) =>
    Semantics(identifier: id, child: build(ValueKey(id)));

/// One color to choose. Without a [color], it is that of the operator.
class const _Swatch({
  required final String id,
  required final String label,
  required final Color? color,
  required final bool isChosen,
  required final VoidCallback onPressed,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    // The name belongs to the control.
    return MergeSemantics(
      child: Semantics(
        identifier: id,
        label: label,
        child: RealmTooltip(
          message: label,
          child: RealmPressable(
            key: ValueKey(id),
            onPressed: onPressed,
            selected: isChosen,
            corners: BorderRadius.circular(24),
            child: SizedBox.square(
              dimension: 48,
              child: Center(
                child: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    shape: .circle,
                    color: color ?? colors.sunken,
                    border: Border.all(
                      color: isChosen ? colors.ink : colors.lineStrong,
                      width: isChosen ? 3 : 1,
                    ),
                  ),
                  child: isChosen
                      ? Icon(
                          RealmIcons.check,
                          size: 18,
                          color: switch (color) {
                            null => colors.ink,
                            final color when color.computeLuminance() > 0.3 =>
                              const Color(0xFF14060A),
                            _ => const Color(0xFFFFFFFF),
                          },
                        )
                      : color == null
                      ? Icon(
                          RealmIcons.prohibit,
                          size: 18,
                          color: colors.inkSoft,
                        )
                      : null,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
