import 'package:meta/meta.dart';

import 'json_fields.dart';

/// What some copies of cards cost together, in `cents`. The `unpriced` copies
/// have no known price and are not in there.
typedef PriceTotal = ({int cents, int unpriced});

/// What the cards of a pack are worth on a market, which a card pack can bring.
///
/// These are estimates for players who collect the cards. Nobody pays with
/// them, and the rules never look at them.
@immutable
class CardPrices {
  const CardPrices._(this.source, this.currency, this._cents);

  /// Reads the prices of a pack, and refuses what makes no sense.
  factory CardPrices.fromJson(Object? json) {
    final fields = JsonFields(json, 'the prices');
    final source = fields.text('source');
    final currency = fields.text('currency');
    final cards = fields.object('cards');
    final cents = {for (final id in cards.names) id: cards.number(id, min: 1)};
    fields.done();
    return CardPrices._(source, currency, Map.unmodifiable(cents));
  }

  /// Where the prices come from, and from when, in words for players.
  final String source;

  /// The sign in front of an amount, such as "€".
  final String currency;

  final Map<String, int> _cents;

  /// What one copy of [cardId] costs in cents, or `null` if nobody knows. Other
  /// artwork of a card has a price of its own, so it never gets this one.
  int? centsOf(String cardId) => _cents[cardId];

  /// What all [copies], by card ID, cost together.
  PriceTotal totalOf(Map<String, int> copies) {
    var cents = 0;
    var unpriced = 0;
    for (final MapEntry(key: cardId, value: count) in copies.entries) {
      if (centsOf(cardId) case final price?) {
        cents += price * count;
      } else {
        unpriced += count;
      }
    }
    return (cents: cents, unpriced: unpriced);
  }

  /// [cents] in words for players, such as "€1,234.50".
  String format(int cents) {
    final whole = '${cents ~/ 100}'.replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+$)'),
      (_) => ',',
    );
    return '$currency$whole.${'${cents % 100}'.padLeft(2, '0')}';
  }

  /// Encodes these prices to JSON.
  Map<String, Object?> toJson() => {
    'source': source,
    'currency': currency,
    'cards': _cents,
  };
}
