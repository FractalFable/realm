import 'dart:math' as math;

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'color_wheel.dart';
import 'effect_text.dart';

const _dark = Color(0xFF101010);
const _light = Color(0xFFFFFFFF);

/// The words of a card on a picture that has none of its own, or those of
/// another card, in the places where printed cards have them: the Counter at the
/// left edge, what the card does on a light ground that the picture shines
/// through, and a strip in the color of the card with its type, name, traits, and
/// number.
///
/// It has the same colors in light and dark, like the printed cards around it.
/// The cost and the power are in the signs above it.
class const PrintedFace({
  required final CardDefinition definition,
  required final GameWords words,

  /// How wide the card is inside its frame. All of it grows with that.
  required final double width,
  required final double height,

  /// How much of its edge is below the frame.
  required final double overlap,

  /// Whether the picture has the words of another card, which nothing may shine
  /// through.
  required final bool hidesPicture,
  super.key,
}) extends StatelessWidget {
  /// Where the text of a printed card begins.
  static const _textFrom = 0.6;

  @override
  Widget build(BuildContext context) {
    final hasCounter = !hidesPicture && definition.counter > 0;
    // The sizes are parts of the card, which has grown with the size of text.
    return MediaQuery.withNoTextScaling(
      child: Stack(
        fit: .expand,
        children: [
          if (hasCounter)
            Positioned(
              left: 0,
              top: height * 0.31,
              width: overlap + width * 0.065,
              height: height * 0.27,
              child: _Counter(
                card: definition,
                words: words,
                width: width,
                overlap: overlap,
              ),
            ),
          Align(
            alignment: .bottomCenter,
            child: Container(
              key: const ValueKey('corsair_tile_true_text'),
              color: hidesPicture ? _light : null,
              constraints: BoxConstraints(
                minHeight: hidesPicture ? height * (1 - _textFrom) : 0,
              ),
              child: Column(
                mainAxisSize: .min,
                mainAxisAlignment: .spaceBetween,
                crossAxisAlignment: .stretch,
                children: [
                  _Text(
                    card: definition,
                    words: words,
                    width: width - overlap * 2,
                    height: height * 0.4,
                    overlap: overlap,
                  ),
                  _Strip(
                    card: definition,
                    words: words,
                    width: width,
                    overlap: overlap,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The colors of a card as the ground for words.
class _Ground {
  _Ground(Set<CardColor> colors)
    : _colors = [
        // In the order of the wheel.
        for (final color in CardColor.values)
          if (colors.contains(color)) _of(color, isAlone: colors.length == 1),
      ],
      ink = colors.length == 1 && colors.single == .yellow ? _dark : _light;

  final List<Color> _colors;

  /// The color of words on all of them.
  final Color ink;

  static Color _of(CardColor color, {required bool isAlone}) => switch (color) {
    .red => const Color(0xFFB9152B),
    .green => const Color(0xFF0B7550),
    .blue => const Color(0xFF1268A6),
    .purple => const Color(0xFF7D3A88),
    .black => const Color(0xFF2B2A2E),
    // Beside another color, white words have to be read on it.
    .yellow => isAlone ? const Color(0xFFF2DC1E) : const Color(0xFF806400),
  };

  BoxDecoration get decoration => switch (_colors) {
    [] => const BoxDecoration(color: Color(0xFF2B2A2E)),
    [final color] => BoxDecoration(color: color),
    _ => BoxDecoration(gradient: LinearGradient(colors: _colors)),
  };
}

/// What a card adds as a Counter, from the bottom to the top. As on a printed
/// card, it stays when something changes that in a match, which a sign says.
class const _Counter({
  required final CardDefinition card,
  required final GameWords words,
  required final double width,
  required final double overlap,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ground = _Ground(card.colors);
    return Container(
      key: const ValueKey('corsair_tile_printed_counter'),
      padding: EdgeInsets.fromLTRB(overlap, 2, 0, 2),
      decoration: ground.decoration.copyWith(
        borderRadius: BorderRadius.horizontal(right: .circular(width * 0.02)),
      ),
      child: RotatedBox(
        quarterTurns: 3,
        child: FittedBox(
          fit: .scaleDown,
          child: Text(
            '${words.counter.toUpperCase()} +${card.counter}',
            style: context.texts.tiny.copyWith(
              color: ground.ink,
              fontSize: width * 0.05,
              fontWeight: .w700,
              height: 1,
            ),
          ),
        ),
      ),
    );
  }
}

/// What a card does, as large as there is room for.
class const _Text({
  required final CardDefinition card,
  required final GameWords words,
  required final double width,

  /// The most that it may take.
  required final double height,
  required final double overlap,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final CardDefinition(:effectText, :triggerText) = card;
    if (effectText.isEmpty && triggerText.isEmpty) {
      return const SizedBox.shrink();
    }
    // Short texts are larger than on printed cards, for small screens.
    final length = effectText.length + triggerText.length;
    final size =
        width *
        (length <= 90
            ? 0.056
            : length <= 180
            ? 0.047
            : 0.037);
    final style = context.texts.tiny.copyWith(
      color: _dark,
      fontSize: size,
      fontWeight: .w500,
      height: 1.25,
    );
    final pad = EdgeInsets.symmetric(
      horizontal: width * 0.03,
      vertical: width * 0.02,
    );
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: height),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          overlap + width * 0.03,
          0,
          overlap + width * 0.03,
          width * 0.02,
        ),
        child: FittedBox(
          fit: .scaleDown,
          alignment: .bottomCenter,
          child: SizedBox(
            width: width * 0.94,
            child: Column(
              mainAxisSize: .min,
              crossAxisAlignment: .stretch,
              children: [
                if (effectText.isNotEmpty)
                  Container(
                    key: const ValueKey('corsair_tile_effect_text'),
                    padding: pad,
                    decoration: BoxDecoration(
                      color: _light.withValues(alpha: 0.72),
                      borderRadius: BorderRadius.circular(width * 0.015),
                    ),
                    child: EffectText(effectText, words: words, style: style),
                  ),
                if (triggerText.isNotEmpty)
                  Container(
                    key: const ValueKey('corsair_tile_trigger_text'),
                    padding: pad,
                    color: _dark,
                    child: EffectText(
                      triggerText.startsWith('[')
                          ? triggerText
                          : '[${words.trigger}] $triggerText',
                      words: words,
                      style: style.copyWith(color: _light),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// What a card is.
class const _Strip({
  required final CardDefinition card,
  required final GameWords words,
  required final double width,
  required final double overlap,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ground = _Ground(card.colors);
    final style = context.texts.tiny.copyWith(
      color: ground.ink,
      height: 1.15,
      fontWeight: .w700,
    );
    // On small cards, the words are larger than printed ones.
    double size(double part, double least) => math.max(width * part, least);
    Widget line(String text, TextStyle style, {Key? key}) => FittedBox(
      fit: .scaleDown,
      child: Text(text, key: key, maxLines: 1, style: style),
    );
    final wheel = math.max<double>(9, width * 0.1);
    final side = overlap + width * 0.02;
    return Container(
      decoration: ground.decoration,
      padding: EdgeInsets.fromLTRB(
        side,
        width * 0.008,
        side,
        overlap + width * 0.012,
      ),
      child: Column(
        mainAxisSize: .min,
        children: [
          line(
            key: const ValueKey('corsair_tile_type'),
            words.cardType(card.type).toUpperCase(),
            style.copyWith(
              fontSize: size(0.046, 5.5),
              letterSpacing: width * 0.006,
            ),
          ),
          line(
            key: const ValueKey('corsair_tile_name'),
            card.name,
            style.copyWith(fontSize: size(0.075, 7.5)),
          ),
          SizedBox(height: width * 0.008),
          Row(
            spacing: width * 0.015,
            children: [
              ColorWheel(
                key: const ValueKey('corsair_tile_colors'),
                colors: card.colors,
                size: wheel,
              ),
              Expanded(
                child: card.traits.isEmpty
                    ? const SizedBox.shrink()
                    : Center(
                        child: Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: width * 0.025,
                            vertical: width * 0.004,
                          ),
                          decoration: BoxDecoration(
                            color: ground.ink.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(width * 0.02),
                          ),
                          child: line(
                            key: const ValueKey('corsair_tile_traits'),
                            card.traits.join(' / '),
                            style.copyWith(
                              fontSize: size(0.042, 5),
                              fontWeight: .w500,
                            ),
                          ),
                        ),
                      ),
              ),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: width * 0.3),
                child: line(
                  key: const ValueKey('corsair_tile_number'),
                  card.printedId,
                  style.copyWith(fontSize: size(0.034, 4)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
