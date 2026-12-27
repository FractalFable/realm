import 'dart:math' as math;

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

/// Builds the picture of a card, which another package draws. A tap on it
/// shows the whole card.
typedef VoyageCardBuilder = Widget Function(CardDefinition card);

/// A part of a page, with a heading.
class VoyageSection extends StatelessWidget {
  /// Creates a [VoyageSection].
  const VoyageSection({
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
        Row(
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
        ),
        ...children,
      ],
    ),
  );
}

/// The kinds of button that [VoyageButton] can be.
typedef VoyageButtonKind = RealmButton Function({
  required VoidCallback? onPressed,
  required Widget child,
  Key? key,
  Widget? icon,
});

/// A button whose [name] is its key and its identifier.
class VoyageButton extends StatelessWidget {
  /// Creates a [VoyageButton].
  const VoyageButton({
    required this.name,
    required this.label,
    required this.onPressed,
    super.key,
    this.icon,
    this.kind = RealmButton.outline,
  });

  /// For tests.
  final String name;

  /// What it does.
  final String label;

  /// In front of [label].
  final IconData? icon;

  /// `null` turns it off.
  final VoidCallback? onPressed;

  /// How it looks.
  final VoyageButtonKind kind;

  @override
  Widget build(BuildContext context) => Semantics(
    identifier: name,
    child: kind(
      key: ValueKey(name),
      onPressed: onPressed,
      icon: icon == null ? null : Icon(icon),
      child: Text(label),
    ),
  );
}

/// How wide pages with cards are, so that the cards can be read.
const double cardPageWidth = 1240;

/// Things of the same width side by side, two or more in a row. A few of them
/// get larger.
class VoyageGrid extends StatelessWidget {
  /// Creates a [VoyageGrid].
  const VoyageGrid({required this.children, super.key});

  /// From left to right.
  final List<Widget> children;

  static const double _gap = 12;

  /// Between these, a card can be read, and fits a screen with its button.
  static const double _narrowest = 220;
  static const double _widest = 300;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final columns = math.max(
        2,
        math.min(
          children.length,
          (constraints.maxWidth + _gap) ~/ (_narrowest + _gap),
        ),
      );
      final width = math.min(
        _widest,
        (constraints.maxWidth - _gap * (columns - 1)) / columns - 0.01,
      );
      // Side by side, their texts would copy as a jumble.
      return SelectionContainer.disabled(
        child: Wrap(
          alignment: children.length <= columns ? .center : .start,
          spacing: _gap,
          runSpacing: 16,
          children: [
            for (final child in children) SizedBox(width: width, child: child),
          ],
        ),
      );
    },
  );
}

/// A card with words and a button below it.
class VoyageCard extends StatelessWidget {
  /// Creates a [VoyageCard].
  const VoyageCard({
    required this.picture,
    super.key,
    this.captions = const [],
    this.button,
  });

  /// The card.
  final Widget picture;

  /// What there is to say about it, one line each.
  final List<String> captions;

  /// What the player can do with it.
  final Widget? button;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: .stretch,
    spacing: 6,
    children: [
      picture,
      for (final caption in captions)
        Center(
          child: Text(
            caption,
            style: context.texts.small.copyWith(color: context.colors.ink),
            textAlign: .center,
          ),
        ),
      ?button,
    ],
  );
}

/// A treasure, with what it does and mostly a button.
class TreasureTile extends StatelessWidget {
  /// Creates a [TreasureTile].
  const TreasureTile({required this.treasure, super.key, this.button});

  /// What to show.
  final Treasure treasure;

  /// What the player can do with it.
  final Widget? button;

  @override
  Widget build(BuildContext context) => Row(
    key: ValueKey('corsair_voyage_treasure_${treasure.id}'),
    crossAxisAlignment: .start,
    spacing: 12,
    children: [
      Padding(
        padding: const .only(top: 2),
        child: Icon(
          treasure.isRare ? RealmIcons.sparkle : RealmIcons.package,
          size: 22,
          color: treasure.isRare ? context.colors.ember : context.colors.brand,
        ),
      ),
      Expanded(
        child: Column(
          crossAxisAlignment: .start,
          spacing: 2,
          children: [
            Text(treasure.name, style: context.texts.label),
            Text(treasure.text, style: context.texts.small),
            if (button != null)
              Padding(padding: const .only(top: 6), child: button),
          ],
        ),
      ),
    ],
  );
}
