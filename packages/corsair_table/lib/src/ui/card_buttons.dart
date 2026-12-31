import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import '../table_changes.dart';
import 'card_sparks.dart';
import 'card_tile.dart';
import 'edge_shapes.dart';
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
        (_width * 0.85 - 32) / (_fontSizeFor(_width) * 0.56 * _textScale);
    return labels.isNotEmpty &&
        labels.length * 54 * _textScale <= _height * 0.65 &&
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

  /// Whether it turns down what the card asks. It looks as it does elsewhere,
  /// and all others have the colors of the card.
  final bool isRefusal = false,
});

/// How high the buttons on a small card are, also for a finger: most of the card
/// has to stay free, because a tap there means something else.
const _smallHeight = 32.0;

/// A card in play with [buttons] at its base, in the colors of the card. All
/// that can be done with a card also works on the buttons, apart from a tap: it
/// can be dragged there, and things can be dropped there.
class const CardButtons({
  required final List<CardButton> buttons,

  /// The colors of the card.
  required final Set<CardColor> colors,

  /// Where the card is. Its buttons come when it is there.
  required final TablePlace place,

  /// Whether the match waits for one of the [buttons]. Then they lie above the
  /// arrow of an attack.
  required final bool isAsked,

  /// Whether the player has chosen this card. For that and a question, sparks
  /// rise from the buttons. Otherwise they are only something that is possible:
  /// low, and calm even on many cards.
  required final bool isChosen,

  /// Whether the card leans to the side, and the buttons with it.
  required final bool rested,

  required final Widget child,

  /// Whether the card is as small as on a phone. Then there is one button, whose
  /// words get smaller until they fit into one line.
  final bool isSmall = false,
  super.key,
}) extends StatelessWidget {
  bool get _isLively => isAsked || isChosen;

  @override
  // The child stays in its place, so that the card goes on turning while the
  // buttons come.
  Widget build(BuildContext context) {
    final row = _SeeThrough(
      child: WithArrival(
        place: place,
        isTouchable: false,
        child: CardTilt(
          rested: rested,
          child: LayoutBuilder(builder: _onCard),
        ),
      ),
    );
    return Stack(
      children: [
        child,
        if (buttons.isNotEmpty)
          Positioned.fill(child: isAsked ? AboveTableEffects(child: row) : row),
      ],
    );
  }

  Widget _onCard(BuildContext context, BoxConstraints card) {
    final look = CardButtonLook.of(colors);
    final gap = card.maxWidth * 0.045;
    return Stack(
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: CardSparks(colors: [...colors], isOn: _isLively),
          ),
        ),
        Align(
          alignment: .bottomCenter,
          child: FittedBox(
            fit: .scaleDown,
            child: Container(
              key: const ValueKey('corsair_card_buttons'),
              width: card.maxWidth,
              padding: .fromLTRB(gap, 0, gap, gap),
              child: Column(
                mainAxisSize: .min,
                crossAxisAlignment: .stretch,
                spacing: 6,
                children: [
                  for (final button in buttons)
                    _Button(
                      button: button,
                      look: button.isRefusal ? CardButtonLook.refusal : look,
                      isLively: _isLively,
                      isSmall: isSmall,
                      fontSize: _fontSizeFor(card.maxWidth),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// What is below the [child] is touched as well, such as to drag it. A tap is
/// only for one of them: the [child], because it is touched first.
class const _SeeThrough({required super.child})
    extends SingleChildRenderObjectWidget {
  @override
  RenderObject createRenderObject(BuildContext context) => _SeeThroughBox();
}

class _SeeThroughBox extends RenderProxyBox {
  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    super.hitTest(result, position: position);
    return false;
  }
}

/// The colors of the buttons on a card. They are the same in every theme,
/// because they lie on a picture.
@immutable
class const CardButtonLook._({
  /// From the left to the right of a button.
  required final List<Color> fills,

  /// The words, which can be read on all of the [fills].
  required final Color ink,

  /// The line around a button.
  required final Color edge,

  /// The shine around a button.
  required final List<Color> glows,
}) {
  factory of(Set<CardColor> colors) {
    if (colors.length == 1 && colors.single == .yellow) return _yellow;
    // Yellow is too light for white words. Beside another color it is a dark
    // gold, and bright in the line around a button.
    final fills = [
      for (final color in colors)
        if (color == .yellow) _darkGold else cardColorAccent(color, .light),
    ];
    final glows = [for (final color in colors) cardColorAccent(color, .dark)];
    if (fills.isEmpty) fills.add(cardColorAccent(.black, .light));
    return CardButtonLook._(
      fills: fills.length > 1
          ? fills
          : [fills.first, Color.lerp(fills.first, _black, 0.25)!],
      ink: const Color(0xFFFFFFFF),
      edge: colors.contains(CardColor.yellow) ? _gold : const Color(0xB3FFFFFF),
      glows: glows.isEmpty ? [cardColorAccent(.black, .dark)] : glows,
    );
  }

  /// One that turns something down, whatever the card is.
  static final refusal = CardButtonLook._(
    fills: [InkButtonKind.no.color, InkButtonKind.no.color],
    ink: InkButtonKind.no.text,
    edge: InkButtonKind.no.edge,
    glows: [InkButtonKind.no.edge],
  );

  static final _yellow = CardButtonLook._(
    fills: const [_gold, Color(0xFFF9A825)],
    ink: const Color(0xFF221500),
    edge: const Color(0xFFFFF3C4),
    glows: [cardColorAccent(.yellow, .dark)],
  );

  static const _gold = Color(0xFFFFCA28);
  static const _darkGold = Color(0xFF946200);
  static const _black = Color(0xFF000000);
}

class const _Button({
  required final CardButton button,
  required final CardButtonLook look,
  required final bool isLively,
  required final bool isSmall,
  required final double fontSize,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Semantics(
    identifier: button.id,
    child: RealmPressable.builder(
      key: ValueKey(button.id),
      onPressed: button.onPressed,
      builder: (context, states) {
        final isPressed = states.contains(WidgetState.pressed);
        final isTouched =
            isPressed ||
            states.contains(WidgetState.hovered) ||
            states.contains(WidgetState.focused);
        final words = Text(
          button.label,
          textAlign: .center,
          maxLines: isSmall ? 1 : null,
          style: context.texts.label.copyWith(
            color: look.ink,
            fontSize: fontSize,
            fontWeight: .w800,
            letterSpacing: isSmall ? 0 : 0.4,
            height: 1.1,
          ),
        );
        final face = AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          constraints: BoxConstraints(
            minHeight: isSmall
                ? _smallHeight - 6
                : isLively
                ? 48
                : 34,
            maxHeight: isSmall ? _smallHeight - 6 : .infinity,
          ),
          alignment: .center,
          padding: isSmall
              ? const EdgeInsets.symmetric(horizontal: 3, vertical: 1)
              : const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            borderRadius: .circular(isSmall ? 8 : 14),
            gradient: LinearGradient(colors: look.fills),
            border: Border.all(
              color: isTouched ? const Color(0xFFFFFFFF) : look.edge,
              width: isSmall ? 1.5 : 2,
            ),
            boxShadow: [
              const BoxShadow(
                color: Color(0x99000000),
                blurRadius: 6,
                offset: Offset(0, 2),
              ),
              for (final (index, glow) in look.glows.indexed)
                BoxShadow(
                  color: glow.withValues(
                    alpha: isTouched
                        ? 0.95
                        : isLively
                        ? 0.6
                        : 0.25,
                  ),
                  blurRadius: isPressed ? 8 : 16,
                  // Each color shines on its own side.
                  offset: Offset(look.glows.length < 2 ? 0 : index * 8 - 4, 0),
                ),
            ],
          ),
          child: isSmall ? FittedBox(fit: .scaleDown, child: words) : words,
        );
        // As high for a finger as any other button, however low it looks, if the
        // card has room for that.
        return ConstrainedBox(
          constraints: BoxConstraints(minHeight: isSmall ? _smallHeight : 48),
          child: Align(alignment: .bottomCenter, heightFactor: 1, child: face),
        );
      },
    ),
  );
}
