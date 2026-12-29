import 'dart:math' as math;

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'card_tile.dart';
import 'table_effects.dart';
import 'waiting_ring.dart';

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
});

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
            child: WaitingPulse(
              isOn: _isLively,
              builder: (context, pulse) => pulse == null
                  ? const SizedBox.shrink()
                  : CustomPaint(
                      key: const ValueKey('corsair_card_sparks'),
                      painter: _SparksPainter(pulse: pulse, look: look),
                    ),
            ),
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
                      look: look,
                      isLively: _isLively,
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

  /// The sparks and the shine around a button.
  required final List<Color> glows,
}) {
  factory of(Set<CardColor> colors) {
    // Yellow is too light for white words. Beside another color it is the line
    // around a button, as gold is.
    final fills = [
      for (final color in colors)
        if (color != .yellow) cardColorAccent(color, .light),
    ];
    final glows = [for (final color in colors) cardColorAccent(color, .dark)];
    if (fills.isEmpty && glows.isNotEmpty) {
      return CardButtonLook._(
        fills: const [_gold, Color(0xFFF9A825)],
        ink: const Color(0xFF221500),
        edge: const Color(0xFFFFF3C4),
        glows: glows,
      );
    }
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

  static const _gold = Color(0xFFFFCA28);
  static const _black = Color(0xFF000000);
}

class const _Button({
  required final CardButton button,
  required final CardButtonLook look,
  required final bool isLively,
  required final double fontSize,
}) extends StatelessWidget {
  static const _corners = BorderRadius.all(.circular(14));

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
        final face = AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          constraints: BoxConstraints(minHeight: isLively ? 48 : 34),
          alignment: .center,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            borderRadius: _corners,
            gradient: LinearGradient(colors: look.fills),
            border: Border.all(
              color: isTouched ? const Color(0xFFFFFFFF) : look.edge,
              width: 2,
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
          child: Text(
            button.label,
            textAlign: .center,
            style: context.texts.label.copyWith(
              color: look.ink,
              fontSize: fontSize,
              fontWeight: .w800,
              letterSpacing: 0.4,
              height: 1.1,
            ),
          ),
        );
        // As high for a finger as any other button, however low it looks.
        return ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Align(alignment: .bottomCenter, heightFactor: 1, child: face),
        );
      },
    ),
  );
}

/// Sparks that rise from the buttons with every beat and go out over the card.
class _SparksPainter({
  required final Animation<double> pulse,
  required final CardButtonLook look,
}) extends CustomPainter {
  this : super(repaint: pulse);

  static const _count = 26;

  /// The same number from 0 to 1 every time, so that a spark keeps its way.
  static double _any(int spark, int what) {
    final value = math.sin(spark * 12.9898 + what * 78.233) * 43758.5453;
    return value - value.floorToDouble();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final unit = size.width / 200;
    for (var spark = 0; spark < _count; spark++) {
      // All of them are out before the beat ends.
      final start = _any(spark, 1) * 0.4;
      final age = (pulse.value - start) / (0.45 + _any(spark, 2) * 0.15);
      if (age <= 0 || age >= 1) continue;
      final across = 0.06 + 0.88 * _any(spark, 3);
      final rise = Curves.easeOut.transform(age);
      final at = Offset(
        size.width * across + math.sin(age * 5 + spark) * 7 * unit,
        size.height * (0.86 - (0.15 + 0.4 * _any(spark, 4)) * rise),
      );
      final glow = look.glows[(across * look.glows.length).floor()];
      final strength = math.sin(math.pi * age);
      final radius = (1.2 + 1.8 * _any(spark, 5)) * unit;
      canvas
        ..drawCircle(
          at,
          radius * 3,
          Paint()
            ..color = glow.withValues(alpha: 0.7 * strength)
            ..maskFilter = .blur(.normal, radius * 1.5),
        )
        ..drawCircle(
          at,
          radius,
          Paint()
            ..color = Color.lerp(
              glow,
              const Color(0xFFFFFFFF),
              0.7,
            )!.withValues(alpha: strength),
        );
    }
  }

  @override
  bool shouldRepaint(_SparksPainter old) =>
      old.pulse != pulse || old.look != look;
}
