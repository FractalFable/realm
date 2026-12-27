import 'package:corsair_core/corsair_core.dart';
import 'package:realm_client/realm_client.dart';

/// The order in which a player looks at cards. It is only how they are shown:
/// the match goes on with the real order, and nobody else learns of it.
enum CardSort {
  /// As the match has them.
  none,

  /// The cheapest first.
  cost,

  /// The largest counter first.
  counter,

  /// Characters, then events, then stages.
  type;

  /// What was chosen last on this device for the cards called [name].
  static CardSort recall(AppStorage? storage, String name) =>
      values.asNameMap()[storage?.read('sort.$name')] ?? .none;

  /// Keeps this choice for the next match.
  void keep(AppStorage? storage, String name) =>
      storage?.write('sort.$name', this.name);

  /// What the choice is called. [unsorted] names the order of the match.
  String labelIn(GameWords words, {required String unsorted}) => switch (this) {
    .none => unsorted,
    .cost => 'Cost',
    .counter => words.counter,
    .type => 'Type',
  };

  /// [cards] in this order. Those that are alike in it go by cost and name, so
  /// that copies of a card are next to each other.
  ///
  /// [costOf] and [counterOf] give what counts now instead of what is printed.
  List<CardInstance> apply(
    List<CardInstance> cards,
    CardCatalog catalog, {
    int? Function(CardInstance card)? costOf,
    int Function(CardInstance card)? counterOf,
  }) {
    if (this == .none) return cards;
    // Cards without a cost come last.
    int cost(CardInstance card) =>
        (costOf == null ? catalog[card.cardId]?.cost : costOf(card)) ?? 1000;
    int counter(CardInstance card) => counterOf == null
        ? catalog[card.cardId]?.counter ?? 0
        : counterOf(card);
    int type(CardInstance card) => switch (catalog[card.cardId]?.type) {
      .leader => 0,
      .character => 1,
      .event => 2,
      .stage => 3,
      null => 4,
    };
    int compare(CardInstance a, CardInstance b) {
      final first = switch (this) {
        .none || .cost => 0,
        .counter => counter(b).compareTo(counter(a)),
        .type => type(a).compareTo(type(b)),
      };
      if (first != 0) return first;
      final byCost = cost(a).compareTo(cost(b));
      if (byCost != 0) return byCost;
      String name(CardInstance card) =>
          catalog[card.cardId]?.nameWithId ?? card.cardId;
      return name(a).compareTo(name(b));
    }

    // Copies stay in the order of the match, which `sort` does not promise.
    final indexed = cards.indexed.toList()
      ..sort((a, b) {
        final order = compare(a.$2, b.$2);
        return order != 0 ? order : a.$1.compareTo(b.$1);
      });
    return [for (final (_, card) in indexed) card];
  }
}
