import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'card_tile.dart';
import 'table_effects.dart';
import 'waiting_ring.dart';

/// How many buttons, and how long ones, fit on a card in play.
@immutable
class const CardButtonsRoom._({
  required final double _width,
  required final double _height,
  required final double _textScale,
}) {
  /// `null` if the card is too small for any.
  static CardButtonsRoom? on(double cardWidth, {required double textScale}) =>
      cardWidth < 110 * textScale
      ? null
      : CardButtonsRoom._(
          width: cardWidth,
          height: BoardCardTile.heightFor(cardWidth),
          textScale: textScale,
        );

  /// Whether each of [labels] gets a button with at most two lines, without
  /// covering more than the card. Not if there are none: then nothing on the
  /// card would answer.
  bool fits(List<String> labels) {
    // About as wide as a letter is, beside the edges of a button.
    final perLine = (_width - 48) / (8.5 * _textScale);
    return labels.isNotEmpty &&
        labels.length * 48 * _textScale + 8 <= _height &&
        labels.every((label) => label.length <= perLine * 1.7);
  }
}

/// A card in play with [buttons] on its lower part, above the arrow of an
/// attack. Its name and most of its picture stay free.
class const CardButtons({
  required final List<Widget> buttons,

  /// Whether the match waits for one of them.
  required final bool isAsking,
  required final Widget child,
  super.key,
}) extends StatelessWidget {
  @override
  // Always the same tree, so that the card goes on turning while they come.
  Widget build(BuildContext context) => Stack(
    children: [
      child,
      if (buttons.isNotEmpty)
        Positioned.fill(
          child: AboveTableEffects(
            child: LayoutBuilder(
              builder: (context, card) => Align(
                alignment: .bottomCenter,
                child: FittedBox(
                  fit: .scaleDown,
                  child: SizedBox(
                    width: card.maxWidth,
                    child: WaitingRing(
                      isOn: isAsking,
                      corners: .circular(10),
                      child: _panel(context),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
    ],
  );

  Widget _panel(BuildContext context) {
    final colors = context.colors;
    return DecoratedBox(
      key: const ValueKey('corsair_card_buttons'),
      decoration: BoxDecoration(
        color: colors.raised,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: colors.ember, width: 1.5),
        boxShadow: [
          BoxShadow(
            color: colors.night.withValues(alpha: 0.35),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .stretch,
          children: buttons,
        ),
      ),
    );
  }
}
