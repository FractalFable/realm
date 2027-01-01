import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

/// A card that the player looks through, in a deck with all its copies. Of a
/// trash or a search, each copy is one of its own ([rowOf]).
typedef DeckRow = ({CardDefinition card, int copies, int left, int? joined});

/// [card] where each copy is shown.
DeckRow rowOf(CardDefinition card) =>
    (card: card, copies: 1, left: 1, joined: null);

/// Something by which the player can filter cards.
enum DeckTrait {
  cost,
  counter,
  type,
  color,
  attribute,

  /// After which match a card joined the deck.
  joined,

  /// Whether a copy can still be drawn.
  left;

  /// What [row] has of it. Smaller ones come first.
  Iterable<int> of(DeckRow row) => switch (this) {
    .cost => [(row.card.cost ?? 0).clamp(0, CostHighlight.last)],
    .counter => [row.card.counter],
    .type => [row.card.type.index],
    .color => row.card.colors.map((color) => color.index),
    .attribute => row.card.attributes.map((attribute) => attribute.index),
    .joined => [row.joined ?? 0],
    .left => [if (row.left > 0) 0 else 1],
  };

  String titleIn(GameWords words) => switch (this) {
    .cost => 'Cost',
    .counter => words.counter,
    .type => 'Type',
    .color => 'Color',
    .attribute => 'Attribute',
    .joined => 'Joined',
    .left => 'Copies',
  };

  String labelOf(int value, GameWords words) => switch (this) {
    .cost => value == CostHighlight.last ? '$value+' : '$value',
    .counter => value == 0 ? 'None' : '+$value',
    .type => words.cardType(CardType.values[value]),
    .color => _capitalized(CardColor.values[value].name),
    .attribute => cardAttributeLabel(CardAttribute.values[value]),
    .joined => value == 0 ? 'At the start' : 'After match $value',
    .left => value == 0 ? 'Some left' : 'None left',
  };

  static String _capitalized(String text) =>
      '${text[0].toUpperCase()}${text.substring(1)}';
}

/// What the player has chosen of each [DeckTrait]. Nothing chosen means all.
typedef DeckFilter = Map<DeckTrait, Set<int>>;

extension DeckFilterState on DeckFilter {
  /// Whether anything is chosen.
  bool get isOn => values.any((chosen) => chosen.isNotEmpty);
}

/// Whether [row] has one of the chosen values of each trait.
bool passes(DeckFilter filter, DeckRow row) => filter.entries.every(
  (entry) => entry.value.isEmpty || entry.key.of(row).any(entry.value.contains),
);

/// The values of each trait that tell the cards apart. One that is
/// chosen stays, also when the match leaves no card with it.
class const DeckFilters({
  required final List<DeckRow> rows,
  required final GameWords words,
  required final DeckFilter filter,
  required final ValueChanged<DeckFilter> onChanged,

  /// What the identifiers start with.
  final String name = 'corsair_deck',
  super.key,
}) extends StatelessWidget {
  /// Whether there is anything by which [rows] can be filtered.
  static bool tellApart(List<DeckRow> rows) =>
      DeckTrait.values.any((trait) => rows.expand(trait.of).toSet().length > 1);

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 24,
    runSpacing: 8,
    children: [
      for (final trait in DeckTrait.values)
        if (_valuesOf(trait) case final values
            when values.length > 1 || (filter[trait] ?? const {}).isNotEmpty)
          _group(context, trait, values),
    ],
  );

  List<int> _valuesOf(DeckTrait trait) =>
      {...rows.expand(trait.of), ...?filter[trait]}.toList()..sort();

  Widget _group(BuildContext context, DeckTrait trait, List<int> values) {
    final chosen = filter[trait] ?? const {};
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      crossAxisAlignment: .center,
      children: [
        Text(trait.titleIn(words), style: context.texts.small),
        for (final value in values)
          Semantics(
            identifier: '${name}_filter_${trait.name}_$value',
            child: RealmChip(
              key: ValueKey('${name}_filter_${trait.name}_$value'),
              selected: chosen.contains(value),
              onSelected: (isChosen) => onChanged({
                ...filter,
                trait: isChosen
                    ? {...chosen, value}
                    : chosen.difference({value}),
              }),
              child: Text(
                trait.labelOf(value, words),
                // A number alone says nothing to a screen reader.
                semanticsLabel:
                    '${trait.titleIn(words)}: ${trait.labelOf(value, words)}',
              ),
            ),
          ),
      ],
    );
  }
}
