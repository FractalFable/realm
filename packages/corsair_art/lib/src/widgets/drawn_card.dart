import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import '../card_attributes.dart';
import '../card_colors.dart';
import '../effect_text.dart';

/// A drawn picture in the colors of [card], with a sign for its type.
class const CardFallbackArt({required final CardDefinition card, super.key})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final brightness = RealmStyle.of(context).brightness;
    final accents = [
      for (final color in card.colors) cardColorAccent(color, brightness),
    ];
    final first = accents.firstOrNull ?? colors.leaf;
    final last = accents.lastOrNull ?? colors.leaf;
    return CustomPaint(
      painter: _WavesPainter(
        from: Color.lerp(colors.raised, first, 0.3)!,
        to: Color.lerp(colors.raised, last, 0.62)!,
        line: first.withValues(alpha: 0.4),
        seed:
            card.printedId.codeUnits.fold(7, (hash, unit) => hash * 31 + unit) %
            997,
      ),
      child: Center(
        child: FractionallySizedBox(
          widthFactor: 0.56,
          heightFactor: 0.56,
          child: FittedBox(
            child: Icon(switch (card.type) {
              .leader => RealmIcons.shieldStar,
              .character => RealmIcons.sword,
              .event => RealmIcons.sparkle,
              .stage => RealmIcons.castleTurret,
            }, color: Color.lerp(first, colors.ink, 0.35)),
          ),
        ),
      ),
    );
  }
}

/// A slope of light with rolling lines, a little different for each card.
class const _WavesPainter({
  required final Color from,
  required final Color to,
  required final Color line,
  required final int seed,
}) extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final Size(:width, :height) = size;
    final area = Offset.zero & size;
    canvas
      ..clipRect(area)
      ..drawRect(
        area,
        Paint()
          ..shader = LinearGradient(
            begin: seed.isEven ? .topLeft : .topRight,
            end: seed.isEven ? .bottomRight : .bottomLeft,
            colors: [from, to],
          ).createShader(area),
      );
    final stroke = Paint()
      ..color = line
      ..style = .stroke
      ..strokeWidth = 1.2;
    final swell = height * (0.12 + seed % 5 * 0.03);
    for (var i = 0; i < 5; i++) {
      final y = height * (0.1 + i * 0.24);
      canvas.drawPath(
        Path()
          ..moveTo(0, y)
          ..cubicTo(
            width * (0.2 + seed % 7 * 0.04),
            y - swell,
            width * (0.5 + seed % 3 * 0.08),
            y + swell,
            width,
            y - swell / 2,
          ),
        stroke,
      );
    }
  }

  @override
  bool shouldRepaint(_WavesPainter old) =>
      from != old.from || to != old.to || line != old.line || seed != old.seed;
}

/// What is printed on [card], in the shape of a card. Stands in for a picture
/// where the card is large enough to read.
class CardAsText extends StatelessWidget {
  const CardAsText({
    required this.card,
    required this.words,
    required this.keyPrefix,
    this.isSmall = false,
    this.gap = 0,
    super.key,
  });

  final CardDefinition card;
  final GameWords words;

  /// Free room below the cost and power, for something that lies over the card
  /// there.
  final double gap;

  /// Whether there is only room for the most important text.
  final bool isSmall;

  /// The start of the keys.
  final String keyPrefix;

  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors, :texts, :brightness) = RealmStyle.of(context);
    final accents = [
      for (final color in CardColor.values)
        if (card.colors.contains(color)) cardColorAccent(color, brightness),
    ];
    final effect = card.effectText.trim();
    final trigger = triggerLine(card, words);
    final number = card.cost ?? card.life;
    return ColoredBox(
      color: colors.surface,
      child: Column(
        crossAxisAlignment: .stretch,
        children: [
          SizedBox(
            key: ValueKey('${keyPrefix}_accent_${card.id}'),
            height: 6,
            child: Row(
              crossAxisAlignment: .stretch,
              children: [
                for (final accent in accents)
                  Expanded(child: ColoredBox(color: accent)),
              ],
            ),
          ),
          Expanded(
            child: ClipRect(
              // Large text may need more room than a card has. A tap shows it.
              child: OverflowBox(
                alignment: .topLeft,
                minHeight: 0,
                maxHeight: .infinity,
                child: Padding(
                  padding: const .fromLTRB(8, 4, 8, 8),
                  child: Column(
                    crossAxisAlignment: .stretch,
                    mainAxisSize: .min,
                    spacing: 4,
                    children: [
                      Wrap(
                        alignment: .spaceBetween,
                        crossAxisAlignment: .center,
                        children: [
                          Text(
                            number == null ? '–' : '$number',
                            key: ValueKey('${keyPrefix}_cost_${card.id}'),
                            style: texts.figure,
                          ),
                          if (card.power case final power?)
                            Text(
                              '$power',
                              key: ValueKey('${keyPrefix}_power_${card.id}'),
                              style: texts.label,
                            ),
                        ],
                      ),
                      if (gap > 0) SizedBox(height: gap),
                      Text(
                        card.name,
                        style: isSmall
                            ? texts.small.copyWith(color: colors.ink)
                            : texts.name,
                        maxLines: 3,
                        overflow: .ellipsis,
                      ),
                      Text(
                        isSmall
                            ? card.printedId
                            : [
                                card.printedId,
                                words.cardType(card.type),
                                ...sortedAttributes(card.attributes)
                                    .map(cardAttributeLabel),
                              ].join(' • '),
                        style: texts.tiny,
                      ),
                      if (!isSmall) ...[
                        if (card.counter > 0)
                          Text(
                            '${words.counter} +${card.counter}',
                            style: texts.tiny,
                          ),
                        if (effect.isNotEmpty)
                          EffectText(
                            effect,
                            words: words,
                            style: texts.tiny,
                            maxLines: 5,
                          ),
                        if (trigger.isNotEmpty)
                          EffectText(
                            trigger,
                            words: words,
                            style: texts.tiny,
                            maxLines: 2,
                          ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
