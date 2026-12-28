import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'card_tile.dart';
import 'table_effects.dart';

/// How large the words on a card are that is [width] wide.
double _fontSizeFor(double width) => (width * 0.11).clamp(14, 22);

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

  /// Whether each of [labels] gets a button with at most two lines, and enough of
  /// the card stays free. Not if there are none: then nothing on the card would
  /// answer.
  bool fits(List<String> labels) {
    // About as wide as a bold letter is. The card may be rested, and smaller.
    final perLine =
        (_width * 0.85 - 12) / (_fontSizeFor(_width) * 0.56 * _textScale);
    return labels.isNotEmpty &&
        labels.length * 52 * _textScale <= _height * 0.65 &&
        labels.every((label) => label.length <= perLine * 1.7);
  }
}

/// Something that can be done with a card, right on it.
@immutable
class const CardButton({
  /// Its key, and what finds it in the app.
  required final String id,
  required final String label,
  required final VoidCallback onPressed,
});

/// A card in play with [buttons] on it: see-through bands with a word, above the
/// arrow of an attack. The rest of the card can be seen and tapped as always.
class const CardButtons({
  required final List<CardButton> buttons,

  /// Whether the card leans to the side, and the bands with it.
  required final bool rested,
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
            child: CardTilt(
              rested: rested,
              child: LayoutBuilder(
                builder: (context, card) => Align(
                  // On the picture, so that the text below it can be read.
                  alignment: const Alignment(0, -0.5),
                  child: FittedBox(
                    fit: .scaleDown,
                    child: SizedBox(
                      key: const ValueKey('corsair_card_buttons'),
                      width: card.maxWidth,
                      child: Column(
                        mainAxisSize: .min,
                        crossAxisAlignment: .stretch,
                        spacing: 4,
                        children: [
                          for (final button in buttons)
                            _Band(
                              button: button,
                              fontSize: _fontSizeFor(card.maxWidth),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
    ],
  );
}

class const _Band({
  required final CardButton button,
  required final double fontSize,
}) extends StatelessWidget {
  // The same in every theme, because they lie on a picture.
  static const _ink = Color(0xFFFFFFFF);
  static const _ground = Color(0xFF101010);

  @override
  Widget build(BuildContext context) => Semantics(
    identifier: button.id,
    child: RealmPressable.builder(
      key: ValueKey(button.id),
      onPressed: button.onPressed,
      builder: (context, states) {
        final isTouched =
            states.contains(WidgetState.hovered) ||
            states.contains(WidgetState.pressed) ||
            states.contains(WidgetState.focused);
        return AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          constraints: const BoxConstraints(minHeight: 48),
          alignment: .center,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          color: _ground.withValues(alpha: isTouched ? 0.8 : 0.66),
          child: Text(
            button.label,
            textAlign: .center,
            style: context.texts.label.copyWith(
              color: _ink,
              fontSize: fontSize,
              fontWeight: .w800,
              height: 1.1,
              shadows: const [Shadow(color: _ground, blurRadius: 6)],
            ),
          ),
        );
      },
    ),
  );
}
