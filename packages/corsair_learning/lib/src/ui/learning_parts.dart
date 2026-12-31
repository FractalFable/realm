import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

/// Builds the picture of a card, which another package draws.
typedef LearningCardBuilder = Widget Function(CardDefinition card);

/// A part of the learning screen, with a heading.
class LearningSection extends StatelessWidget {
  /// Creates a [LearningSection].
  const LearningSection({
    required this.icon,
    required this.title,
    required this.children,
    super.key,
  });

  /// In front of [title].
  final IconData icon;

  /// A few words.
  final String title;

  /// From the top to the bottom.
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => RealmCard(
    padding: const .all(16),
    child: Column(
      crossAxisAlignment: .stretch,
      spacing: 12,
      children: [
        IconHeading(icon: icon, title: title),
        ...children,
      ],
    ),
  );
}

/// Cards side by side, two or more in a row, with a line below each.
class LearningCards extends StatelessWidget {
  /// Creates a [LearningCards].
  const LearningCards({
    required this.cards,
    required this.cardBuilder,
    required this.captionOf,
    super.key,
  });

  /// What to show.
  final List<CardDefinition> cards;

  /// Draws each of [cards].
  final LearningCardBuilder cardBuilder;

  /// What stands below a card.
  final String Function(CardDefinition card) captionOf;

  static const double _gap = 12;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final columns = (constraints.maxWidth / 190).floor().clamp(2, 4);
      final width =
          (constraints.maxWidth - _gap * (columns - 1)) / columns - 0.01;
      // Side by side, their texts would copy as a jumble.
      return SelectionContainer.disabled(
        child: Wrap(
          spacing: _gap,
          runSpacing: _gap,
          children: [
            for (final card in cards)
              SizedBox(
                key: ValueKey('corsair_learning_card_${card.id}'),
                width: width,
                child: Column(
                  crossAxisAlignment: .stretch,
                  spacing: 4,
                  children: [
                    cardBuilder(card),
                    Text(captionOf(card), style: context.texts.small),
                  ],
                ),
              ),
          ],
        ),
      );
    },
  );
}
