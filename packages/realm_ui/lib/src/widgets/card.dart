import 'package:flutter/widgets.dart';

import '../theme/plates.dart';
import '../theme/realm_theme.dart';
import 'pressable.dart';

/// A sheet that lies on the page and holds what belongs together.
class RealmCard extends StatelessWidget {
  /// Creates a card around [child].
  const RealmCard({
    required this.child,
    super.key,
    this.padding = .zero,
    this.margin = .zero,
    this.color,
    this.onPressed,
    this.selected,
  });

  /// What is on the card.
  final Widget child;

  /// Between the edge and [child].
  final EdgeInsetsGeometry padding;

  /// Around the card.
  final EdgeInsetsGeometry margin;

  /// Behind [child], if it is not the usual surface. The card has no outline
  /// then.
  final Color? color;

  /// What a tap on the card does, if anything.
  final VoidCallback? onPressed;

  /// Whether this card is chosen, or `null` if cards cannot be.
  final bool? selected;

  @override
  Widget build(BuildContext context) {
    final style = RealmStyle.of(context);
    final colors = style.colors;
    final isSelected = selected ?? false;
    final content = Padding(padding: padding, child: child);
    return Padding(
      padding: margin,
      // A page that scrolls would paint all of its cards again in each frame.
      child: RepaintBoundary(
        child: DecoratedBox(
          decoration: style.plate(
            .card,
            color: color ?? (isSelected ? colors.brandSoft : colors.surface),
            under: switch (color) {
              _ when isSelected => colors.splash,
              null => colors.line,
              _ => null,
            },
            reach: isSelected ? 4 : 2,
          ),
          child: DecoratedBox(
            position: .foreground,
            decoration: style.plate(
              .card,
              line: switch (color) {
                // The paper below shows it.
                _ when style.isInk => null,
                _ when isSelected => colors.brand,
                null => colors.line,
                _ => null,
              },
              width: isSelected ? 2 : 1,
            ),
            child: PlateClip(
              shape: style.shapeOf(.card),
              child: onPressed == null
                  ? Semantics(
                      // Heard apart from the card next to it.
                      container: true,
                      selected: selected,
                      child: content,
                    )
                  : RealmPressable(
                      onPressed: onPressed,
                      part: .card,
                      selected: selected,
                      child: content,
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A thin line between two things.
class RealmDivider extends StatelessWidget {
  /// Creates a line from left to right, in the middle of [space].
  const RealmDivider({super.key, this.space = 1}) : _isVertical = false;

  /// Creates a line from top to bottom, in the middle of [space].
  const RealmDivider.vertical({super.key, this.space = 1}) : _isVertical = true;

  /// The room that the line takes, across.
  final double space;

  final bool _isVertical;

  @override
  Widget build(BuildContext context) {
    final line = ColoredBox(color: context.colors.line);
    return _isVertical
        ? SizedBox(
            width: space,
            child: Center(child: SizedBox(width: 1, child: line)),
          )
        : SizedBox(
            height: space,
            child: Center(child: SizedBox(height: 1, child: line)),
          );
  }
}
