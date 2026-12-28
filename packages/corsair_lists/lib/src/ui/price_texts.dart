import 'package:corsair_core/corsair_core.dart';

/// What [copies], by card ID, cost together, such as "about €12.30", with a
/// hint if some have no price.
String priceTotalText(CardPrices prices, Map<String, int> copies) {
  final (:cents, :unpriced) = prices.totalOf(copies);
  if (cents == 0) {
    return 'no price known';
  }
  final amount = 'about ${prices.format(cents)}';
  return switch (unpriced) {
    0 => amount,
    1 => '$amount, without 1 copy that has no price',
    _ => '$amount, without $unpriced copies that have no price',
  };
}
