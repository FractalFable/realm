import 'dart:math' as math;

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

/// Builds the picture of a card, which another package draws. A tap on it shows
/// the whole card.
typedef ArenaCardBuilder = Widget Function(CardDefinition card);

/// The kinds of button that [ArenaButton] can be.
typedef ArenaButtonKind = RealmButton Function({
  required VoidCallback? onPressed,
  required Widget child,
  Key? key,
  Widget? icon,
});

/// `2 cards`, or `1 card`.
String counted(int count, String one, [String? many]) =>
    '$count ${count == 1 ? one : many ?? '${one}s'}';

/// The colors of [card], as in `Red / Blue`.
String colorsText(CardDefinition card) => [
  for (final color in CardColor.values)
    if (card.colors.contains(color))
      '${color.name[0].toUpperCase()}${color.name.substring(1)}',
].join(' / ');

/// What a [tier] is called.
String tierText(ArenaTier tier) => switch (tier) {
  .normal => 'Normal',
  .rare => 'Rare',
  .superRare => 'Super Rare',
  .secretRare => 'Secret Rare',
};

/// The cards of [deck] and how many there are of each, the cheapest first.
List<(CardDefinition, int)> deckRows(
  CardCatalog catalog,
  Map<String, int> deck,
) =>
    [
      for (final MapEntry(:key, :value) in deck.entries)
        (catalog.require(key), value),
    ]..sort((a, b) {
      final byCost = (a.$1.cost ?? 0).compareTo(b.$1.cost ?? 0);
      return byCost != 0 ? byCost : a.$1.nameWithId.compareTo(b.$1.nameWithId);
    });

/// A button whose [name] is its key and its identifier.
class const ArenaButton({
  required final String name,
  required final String label,

  /// `null` turns it off.
  required final VoidCallback? onPressed,
  final IconData? icon,
  final ArenaButtonKind kind = RealmButton.outline,

  /// What it does in full, for a screen reader, if [label] is short.
  final String? semanticsLabel,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Semantics(
    identifier: name,
    child: kind(
      key: ValueKey(name),
      onPressed: onPressed,
      icon: icon == null ? null : Icon(icon),
      child: Text(label, semanticsLabel: semanticsLabel),
    ),
  );
}

/// How wide pages with cards are, so that the cards can be read.
const double cardPageWidth = 1240;

/// Things of the same width side by side, two or more in a row. A few of them
/// get larger.
class const ArenaGrid({
  required final List<Widget> children,

  /// The most that one of them can be wide.
  final double widest = 300,

  /// Whether they are to be compared, so that all of them should be in sight,
  /// even if one has to be tapped to read it.
  final bool isChoice = false,
  super.key,
}) extends StatelessWidget {
  static const double _gap = 12;

  /// From here on, a card can be read.
  static const double _narrowest = 200;

  /// Room for a button, and for a card that can still be recognized.
  static const double _narrowestChoice = 100;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final narrowest = isChoice ? _narrowestChoice : _narrowest;
      final columns = math.max(
        2,
        math.min(
          children.length,
          (constraints.maxWidth + _gap) ~/ (narrowest + _gap),
        ),
      );
      final width = math.min(
        widest,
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
class const ArenaCard({
  required final Widget picture,

  /// What there is to say about it, one line each.
  final List<String> captions = const [],

  /// How special it is. A normal card says nothing.
  final ArenaTier tier = .normal,
  final Widget? button,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: .stretch,
    spacing: 6,
    children: [
      picture,
      if (tier != .normal)
        Center(
          child: Row(
            mainAxisSize: .min,
            spacing: 4,
            children: [
              Icon(RealmIcons.sparkle, size: 18, color: context.colors.rare),
              Flexible(
                child: Text(
                  tierText(tier),
                  style: context.texts.small.copyWith(
                    color: context.colors.rare,
                  ),
                ),
              ),
            ],
          ),
        ),
      for (final caption in captions)
        Text(
          caption,
          style: context.texts.small.copyWith(color: context.colors.ink),
          textAlign: .center,
        ),
      ?button,
    ],
  );
}

/// Lets its [child] appear, and take a tap only after that: the second tap of a
/// double tap would choose something that the player has not seen yet.
///
/// It needs a key that changes with what there is to choose.
class const Appearing({required final Widget child, super.key})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: const Duration(milliseconds: 350),
    curve: Curves.easeOut,
    builder: (context, shown, child) => IgnorePointer(
      ignoring: shown < 1,
      child: Opacity(
        opacity: MediaQuery.disableAnimationsOf(context) ? 1 : shown,
        child: child,
      ),
    ),
    child: child,
  );
}

/// The cards of a deck in words, with how many there are of each cost.
class const DeckPanel({
  required final CardCatalog catalog,
  required final Map<String, int> deck,

  /// Cards in a whole deck.
  required final int size,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final rows = deckRows(catalog, deck);
    final count = deck.values.fold(0, (sum, count) => sum + count);
    return RealmCard(
      key: const ValueKey('corsair_arena_deck_panel'),
      padding: const .all(16),
      child: Column(
        crossAxisAlignment: .stretch,
        spacing: 8,
        children: [
          Semantics(
            header: true,
            child: Text(
              'Your deck: $count of $size',
              style: context.texts.name,
            ),
          ),
          if (rows.isEmpty)
            Text('The cards that you take go here.', style: context.texts.small)
          else ...[
            _Costs(rows: rows),
            for (final (card, count) in rows)
              Text(
                '${count}x ${card.nameWithId}, cost ${card.cost}',
                key: ValueKey('corsair_arena_row_${card.id}'),
                style: context.texts.small.copyWith(color: context.colors.ink),
              ),
          ],
        ],
      ),
    );
  }
}

/// How many cards a deck has of each cost, as bars.
class const _Costs({required final List<(CardDefinition, int)> rows})
    extends StatelessWidget {
  /// Costs from here on share a bar.
  static const int _last = 7;

  @override
  Widget build(BuildContext context) {
    final counts = List.filled(_last + 1, 0);
    for (final (card, count) in rows) {
      counts[math.min(card.cost ?? 0, _last)] += count;
    }
    final most = counts.reduce(math.max);
    String name(int cost) => cost == _last ? '$cost+' : '$cost';
    return Semantics(
      label: [
        for (final (cost, count) in counts.indexed)
          if (count > 0) '${counted(count, 'card')} of cost ${name(cost)}',
      ].join(', '),
      excludeSemantics: true,
      child: Row(
        crossAxisAlignment: .end,
        spacing: 4,
        children: [
          for (final (cost, count) in counts.indexed)
            Expanded(
              child: Column(
                children: [
                  Text(count == 0 ? '' : '$count', style: context.texts.tiny),
                  Container(
                    height: 2 + 46 * count / most,
                    decoration: BoxDecoration(
                      color: count == 0
                          ? context.colors.line
                          : context.colors.brand,
                      borderRadius: const .vertical(top: .circular(3)),
                    ),
                  ),
                  Text(name(cost), style: context.texts.tiny),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// A page on top of the arena, whose [children] scroll.
class const ArenaPage({
  required final String title,

  /// Key and identifier of the button to go back.
  required final String backName,
  required final List<Widget> children,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: .stretch,
    children: [
      RealmTopBar(
        title: Text(title),
        leading: Semantics(
          identifier: backName,
          child: RealmBackButton(key: ValueKey(backName)),
        ),
      ),
      Expanded(
        child: SingleChildScrollView(
          padding: const .all(16),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: cardPageWidth),
              child: Column(
                crossAxisAlignment: .stretch,
                spacing: 16,
                children: children,
              ),
            ),
          ),
        ),
      ),
    ],
  );
}
