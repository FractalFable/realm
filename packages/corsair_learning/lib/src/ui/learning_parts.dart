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
        LearningTitle(icon: icon, title: title),
        ...children,
      ],
    ),
  );
}

/// A heading with an icon.
class LearningTitle extends StatelessWidget {
  /// Creates a [LearningTitle].
  const LearningTitle({required this.icon, required this.title, super.key});

  /// In front of [title].
  final IconData icon;

  /// A few words.
  final String title;

  @override
  Widget build(BuildContext context) => Row(
    spacing: 8,
    children: [
      Icon(icon, size: 20, color: context.colors.brand),
      Expanded(
        child: Semantics(
          header: true,
          child: Text(title, style: context.texts.name),
        ),
      ),
    ],
  );
}

/// The kinds of button that [LearningButton] can be.
typedef LearningButtonKind = RealmButton Function({
  required VoidCallback? onPressed,
  required Widget child,
  Key? key,
  Widget? icon,
});

/// A button whose [name] is its key and its identifier.
class LearningButton extends StatelessWidget {
  /// Creates a [LearningButton].
  const LearningButton({
    required this.name,
    required this.label,
    required this.icon,
    required this.onPressed,
    super.key,
    this.kind = RealmButton.outline,
  });

  /// For tests.
  final String name;

  /// What it does.
  final String label;

  /// In front of [label].
  final IconData icon;

  /// `null` turns it off.
  final VoidCallback? onPressed;

  /// How it looks.
  final LearningButtonKind kind;

  @override
  Widget build(BuildContext context) => Semantics(
    identifier: name,
    child: kind(
      key: ValueKey(name),
      onPressed: onPressed,
      icon: Icon(icon),
      child: Text(label),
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
