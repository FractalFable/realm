import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

/// [copies] of cards, by card ID, one card in each line, such as
/// "2 Captain Lyra EX01-001".
///
/// Cardmarket reads this in a wants list, and then takes any version of the
/// card. It wants no brackets around the ID.
String cardsAsText(CardCatalog catalog, Map<String, int> copies) => [
  for (final MapEntry(key: cardId, value: count) in copies.entries)
    [count, ?catalog[cardId]?.name, cardId].join(' '),
].join('\n');

/// Copies [cardsAsText], and then says [done].
Future<void> copyCards(
  BuildContext context,
  CardCatalog catalog,
  Map<String, int> copies, {
  required String done,
}) async {
  final toasts = RealmToasts.of(context);
  try {
    await Clipboard.setData(ClipboardData(text: cardsAsText(catalog, copies)));
    toasts.show(done);
  } on PlatformException {
    toasts.show('This device did not allow copying.');
  }
}

/// What to do after copying cards to buy.
const String pasteIntoCardmarket =
    'Copied. Paste it into a wants list on Cardmarket.';
