import 'dart:math' as math;

import 'package:corsair_art/corsair_art.dart';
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
  /// Between two of them, if there is room for the light around them.
  static const double gap = 24;

  /// The same on a phone, where the cards need the room.
  static const double _narrowGap = 12;

  /// From here on, a card can be read.
  static const double _narrowest = 200;

  /// Room for a button, and for a card that can still be recognized.
  static const double _narrowestChoice = 100;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final gap = constraints.maxWidth < 600 ? _narrowGap : ArenaGrid.gap;
      final narrowest = isChoice ? _narrowestChoice : _narrowest;
      final columns = math.max(
        2,
        math.min(
          children.length,
          (constraints.maxWidth + gap) ~/ (narrowest + gap),
        ),
      );
      final width = math.min(
        widest,
        (constraints.maxWidth - gap * (columns - 1)) / columns - 0.01,
      );
      // Side by side, their texts would copy as a jumble.
      return SelectionContainer.disabled(
        child: Wrap(
          alignment: children.length <= columns ? .center : .start,
          spacing: gap,
          runSpacing: 24,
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

  /// How special it is, which light around the picture shows.
  final ArenaTier tier = .normal,
  final Widget? button,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: .stretch,
    // Room for the light around the picture. Normal cards have it, too, or the
    // buttons of one offer would not be at the same height.
    spacing: 14,
    children: [
      if (tier == .normal) picture else _TierGlow(tier: tier, child: picture),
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

/// The light around a card of [tier], or `null` for a normal one. The more
/// special the card is, the stronger the light.
///
/// The colors are those that games have for this, the same in both themes: light
/// is no text that has to be read on the page.
Color? tierGlow(ArenaTier tier) => switch (tier) {
  .normal => null,
  .rare => const Color(0xFF3D9BFF),
  .superRare => const Color(0xFFC04DFF),
  .secretRare => const Color(0xFFFFB81F),
};

/// A border that glows around the picture of a card, for its [tier]. It lies
/// outside of the picture, so that it hides nothing of it.
class const _TierGlow({
  required final ArenaTier tier,
  required final Widget child,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final color = tierGlow(tier)!;
    final (line, near, far) = switch (tier) {
      .normal || .rare => (3.0, 12.0, 22.0),
      .superRare => (3.5, 14.0, 28.0),
      .secretRare => (4.0, 18.0, 36.0),
    };
    return Semantics(
      label: tierText(tier),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: .circular(_cardRadius),
          boxShadow: [
            BoxShadow(
              color: color.withValues(alpha: 0.55),
              blurRadius: far,
              spreadRadius: line,
            ),
            BoxShadow(
              color: color.withValues(alpha: 0.8),
              blurRadius: near,
              spreadRadius: line,
            ),
            BoxShadow(color: color, spreadRadius: line),
          ],
        ),
        child: child,
      ),
    );
  }

  /// That of the pictures of the app.
  static const double _cardRadius = 8;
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

/// The deck at a glance: its Leader, how many cards it has of each cost and with
/// each counter, and a small picture of each card.
class const DeckPanel({
  required final CardCatalog catalog,
  required final CardDefinition leader,
  required final Map<String, int> deck,

  /// Cards in a whole deck.
  required final int size,

  /// Draws a small card.
  required final ArenaCardBuilder cardBuilder,
  super.key,
}) extends StatelessWidget {
  static const double _gap = 6;

  /// From here on, a card can be recognized.
  static const double _narrowest = 72;

  @override
  Widget build(BuildContext context) {
    final rows = deckRows(catalog, deck);
    final count = deck.values.fold(0, (sum, count) => sum + count);
    final title = Semantics(
      header: true,
      child: Text('Your deck: $count of $size', style: context.texts.name),
    );
    final costs = rows.isEmpty
        ? Text('The cards that you take go here.', style: context.texts.small)
        : _Costs(rows: rows);
    return DeckHighlighter(
      cards: [for (final (card, _) in rows) card],
      deck: leader.id,
      child: RealmCard(
        key: const ValueKey('corsair_arena_deck_panel'),
        padding: const .all(16),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final room = constraints.maxWidth;
            final columns = math.max(2, (room + _gap) ~/ (_narrowest + _gap));
            // A little less, or rounding puts the last one on the next line.
            final width = (room - _gap * (columns - 1)) / columns - 0.01;
            final leaderCard = SizedBox(
              key: const ValueKey('corsair_arena_panel_leader'),
              width: width,
              child: HighlightedCard(
                card: leader,
                isLeader: true,
                child: SelectionContainer.disabled(child: cardBuilder(leader)),
              ),
            );
            // Large text needs all of the width for the costs.
            final isNarrow =
                room < 280 * MediaQuery.textScalerOf(context).scale(1);
            return Column(
              crossAxisAlignment: .stretch,
              spacing: 12,
              children: [
                Row(
                  crossAxisAlignment: .start,
                  spacing: 12,
                  children: [
                    leaderCard,
                    Expanded(
                      child: isNarrow
                          ? title
                          : Column(
                              crossAxisAlignment: .stretch,
                              spacing: 8,
                              children: [title, costs],
                            ),
                    ),
                  ],
                ),
                if (isNarrow) costs,
                if (rows.isNotEmpty) ...[
                  _Counters(rows: rows, word: catalog.words.counter),
                  // Side by side, their texts would copy as a jumble.
                  SelectionContainer.disabled(
                    child: Wrap(
                      spacing: _gap,
                      runSpacing: _gap,
                      children: [
                        for (final (card, count) in rows)
                          SizedBox(
                            key: ValueKey('corsair_arena_row_${card.id}'),
                            width: width,
                            child: HighlightedCard(
                              card: card,
                              child: _CountedCard(
                                count: count,
                                cost: card.cost,
                                child: cardBuilder(card),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

/// A small card with how many of it there are.
class const _CountedCard({
  required final int count,
  required final int? cost,
  required final Widget child,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Stack(
      children: [
        child,
        Positioned.fill(
          child: IgnorePointer(
            child: Align(
              // Where it hides neither the cost and power nor the name.
              alignment: const Alignment(1, 0.1),
              child: Semantics(
                label: '${counted(count, 'copy', 'copies')}, cost ${cost ?? 0}',
                excludeSemantics: true,
                child: Container(
                  margin: const .all(3),
                  padding: const .symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(
                    color: context.colors.night,
                    borderRadius: .circular(6),
                  ),
                  child: Text(
                    '$count×',
                    style: context.texts.label.copyWith(
                      color: context.colors.onNight,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

/// How many cards a deck has with each counter, also with none.
class const _Counters({
  required final List<(CardDefinition, int)> rows,

  /// What the game calls it.
  required final String word,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    // The usual ones, also if the deck has none of them yet.
    final counts = {0: 0, 1000: 0, 2000: 0};
    for (final (card, count) in rows) {
      counts[card.counter] = (counts[card.counter] ?? 0) + count;
    }
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    return Row(
      spacing: 6,
      children: [
        for (final counter in counts.keys.toList()..sort())
          Expanded(
            child: HighlightSource(
              highlight: CounterHighlight(counter),
              child: Semantics(
                container: true,
                label:
                    '${counted(counts[counter]!, 'card')} with '
                    '${counter == 0 ? 'no $word' : '$word +$counter'}',
                excludeSemantics: true,
                child: Container(
                  key: ValueKey('corsair_arena_counter_$counter'),
                  padding: const .symmetric(horizontal: 4, vertical: 4),
                  decoration: BoxDecoration(
                    color: colors.sunken,
                    borderRadius: .circular(6),
                  ),
                  child: Column(
                    children: [
                      Text('${counts[counter]}', style: texts.label),
                      Text(
                        counter == 0 ? 'No $word' : '$word +$counter',
                        textAlign: .center,
                        style: texts.tiny,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// How many cards a deck has of each cost, as bars.
class const _Costs({required final List<(CardDefinition, int)> rows})
    extends StatelessWidget {
  static const int _last = CostHighlight.last;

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
        children: [
          for (final (cost, count) in counts.indexed)
            Expanded(
              child: HighlightSource(
                highlight: CostHighlight(cost),
                child: Padding(
                  padding: const .symmetric(horizontal: 2),
                  child: Column(
                    children: [
                      Text(
                        count == 0 ? '' : '$count',
                        style: context.texts.tiny,
                      ),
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
