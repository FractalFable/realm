import 'localized_text.dart';

/// How many stretches of hours a category can have, such as one for weekdays and
/// one for weekends.
const maxServingHours = 7;

/// The most characters that the name of an item or a category can have, in each
/// language.
const maxMenuNameLength = 120;

/// The most characters that a description can have, in each language.
const maxMenuDescriptionLength = 1000;

/// The highest price, in minor units. It catches typing mistakes, and leaves
/// room for currencies with small units.
const maxPriceMinorUnits = 1000000000;

/// Whether [text] fits on the menu as a name: one line, not too long.
bool isMenuName(LocalizedText text) => text.translations.values.every(
  (value) =>
      value.length <= maxMenuNameLength &&
      value.contains(_visible) &&
      !value.contains(_control),
);

/// Whether [text] fits on the menu as a description, which can have line breaks.
bool isMenuDescription(LocalizedText text) => text.translations.values.every(
  (value) =>
      value.length <= maxMenuDescriptionLength &&
      value.contains(_visible) &&
      !value.replaceAll('\n', ' ').contains(_control),
);

/// Whether [minorUnits] can be the price of an item.
bool isMenuPrice(int minorUnits) =>
    minorUnits >= 0 && minorUnits <= maxPriceMinorUnits;

final _visible = RegExp(r'[\p{L}\p{N}\p{P}\p{S}]', unicode: true);

/// Control characters, and halves of a character. Postgres refuses some of them.
final _control = RegExp(
  r'[\u0000-\u001f\u007f-\u009f\u2028\u2029\ud800-\udfff]',
  unicode: true, // Without it, this would find the halves of an emoji too.
);
