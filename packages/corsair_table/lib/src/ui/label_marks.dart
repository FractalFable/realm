import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_looks/corsair_looks.dart';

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
