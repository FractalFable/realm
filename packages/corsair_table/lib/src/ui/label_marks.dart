import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_looks/corsair_looks.dart';

/// Short human-readable label for a [CardKeyword].
String cardKeywordLabel(CardKeyword keyword, GameWords words) =>
    keyword == .doubleAttack && !words.keywordNames.containsKey(keyword)
    ? '2x Attack'
    : words.keyword(keyword);

/// What [keyword] does, if its label alone does not say it. Right for both
/// players, and for several cards that have it.
String? cardKeywordMeaning(CardKeyword keyword, GameWords words) =>
    switch (keyword) {
      .drawsAttacks =>
        "On this card's side, only cards with ${words.keyword(keyword)} can be "
            'attacked.',
      _ => null,
    };

/// The drawing for a [keyword] on a label.
LabelMark labelMarkOf(CardKeyword keyword) => switch (keyword) {
  .blocker => .shield,
  .rush || .rushCharacters => .speed,
  .doubleAttack || .attacksActive => .slashes,
  .banish => .flame,
  .evasive => .brokenShield,
  .drawsAttacks => .anger,
  .steadfast || .battleProof || .effectProof || .koProof || .restProof => .gem,
  .moreAttributes ||
  .cheaperNextPlay ||
  .takesNewEnergy ||
  .givenAbility => .spark,
  .cannotAttack ||
  .cannotBlock ||
  .cannotBeRested ||
  .staysRested ||
  .silenced ||
  .playsRested ||
  .noOnPlay ||
  .notPlayedByEffects ||
  .paysToAttack ||
  .energyStaysRested => .stop,
};
