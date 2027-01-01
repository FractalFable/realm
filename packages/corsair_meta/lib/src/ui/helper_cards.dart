import 'dart:math' as math;

import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

/// Draws the picture of a card, or [fallback] if there is none.
typedef HelperCardArt = Widget Function(
  BuildContext context,
  CardDefinition card,
  Widget fallback,
);

/// Cards side by side, as many as fit, all of the same size.
class HelperCardGrid extends StatelessWidget {
  const HelperCardGrid({required this.children, super.key});

  final List<Widget> children;

  static const double _gap = 12;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final scale = MediaQuery.textScalerOf(context).scale(1);
      final columns = math.max(
        2,
        (constraints.maxWidth + _gap) ~/ (132 * scale + _gap),
      );
      final width =
          (constraints.maxWidth - _gap * (columns - 1)) / columns - 0.01;
      return Wrap(
        spacing: _gap,
        runSpacing: 16,
        children: [
          for (final child in children)
            SizedBox(key: child.key, width: width, child: child),
        ],
      );
    },
  );
}

/// One card with its copies, its name and number, and one thing to do with it.
class HelperCard extends StatelessWidget {
  const HelperCard({
    required this.card,
    required this.copies,
    required this.words,
    required this.art,
    required this.onOpen,
    super.key,
    this.action,
    this.isMarked = false,
    this.copiesColor,
  });

  final CardDefinition card;

  /// What the game calls its parts.
  final GameWords words;

  /// What the badge on the picture says, such as `4×` or `+2`.
  final String copies;
  final HelperCardArt art;

  /// Shows the whole card.
  final VoidCallback onOpen;

  /// Below the name.
  final Widget? action;

  /// Whether the card has a frame, because the player wants to keep it.
  final bool isMarked;

  /// Behind [copies], if it is not the usual color.
  final (Color, Color)? copiesColor;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final (ground, ink) = copiesColor ?? (colors.night, colors.onNight);
    return Column(
      crossAxisAlignment: .stretch,
      spacing: 6,
      children: [
        CardMention(
          card: card,
          opens: false,
          child: Semantics(
            button: true,
            label: '$copies ${card.nameWithId}, show the card',
            excludeSemantics: true,
            onTap: onOpen,
            child: RealmPressable(
              onPressed: onOpen,
              corners: .circular(8),
              child: AspectRatio(
                aspectRatio: 480 / 670,
                child: DecoratedBox(
                  position: .foreground,
                  decoration: BoxDecoration(
                    borderRadius: .circular(8),
                    border: Border.all(
                      color: isMarked ? colors.brand : colors.line,
                      width: isMarked ? 4 : 1,
                    ),
                  ),
                  child: ClipRRect(
                    borderRadius: .circular(8),
                    child: Stack(
                      fit: .expand,
                      children: [
                        art(
                          context,
                          card,
                          CardAsText(
                            card: card,
                            words: words,
                            keyPrefix: 'corsair_meta_card',
                            isSmall: true,
                            gap: 32, // For what lies over it below.
                          ),
                        ),
                        Align(
                          // Below the cost and power of most cards.
                          alignment: const Alignment(1, -0.6),
                          child: Container(
                            margin: const .all(8),
                            padding: const .symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: ground,
                              borderRadius: .circular(6),
                            ),
                            child: Text(
                              copies,
                              style: context.texts.name.copyWith(color: ink),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        Text(card.nameWithId, style: context.texts.small),
        ?action,
      ],
    );
  }
}
