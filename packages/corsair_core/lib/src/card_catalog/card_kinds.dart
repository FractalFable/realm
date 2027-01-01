part of '../card_catalog.dart';

/// Official six colors of the card game.
enum CardColor {
  red,
  green,
  blue,
  purple,
  black,
  yellow;

  /// Parses a [CardColor] case-insensitively from [name].
  static CardColor fromName(String name) {
    final lower = name.trim().toLowerCase();
    for (final value in values) {
      if (value.name == lower) {
        return value;
      }
    }
    throw ArgumentError.value(name, 'color', 'Unknown CardColor.');
  }
}

/// Structural card categories.
enum CardType {
  leader,
  character,
  event,
  stage;

  /// Parses a [CardType] case-insensitively from [name].
  static CardType fromName(String name) {
    final lower = name.trim().toLowerCase();
    for (final value in values) {
      if (value.name == lower) {
        return value;
      }
    }
    throw ArgumentError.value(name, 'type', 'Unknown CardType.');
  }
}

/// How hard a card is to find in packs, from the most common on. The rules of a
/// match never look at it.
enum CardRarity {
  common,
  uncommon,
  rare,
  superRare,
  secretRare;

  /// Parses a [CardRarity] case-insensitively from [name].
  static CardRarity fromName(String name) {
    final lower = name.trim().toLowerCase();
    for (final value in values) {
      if (value.name.toLowerCase() == lower) {
        return value;
      }
    }
    throw ArgumentError.value(name, 'rarity', 'Unknown CardRarity.');
  }
}

/// Core keyword abilities recognized natively by the combat engine.
enum CardKeyword {
  rush,
  blocker,
  doubleAttack,
  banish,
  evasive,
  steadfast,

  /// Attacks in the turn it is played, but then only Characters.
  rushCharacters,

  /// Attacks active Characters, too.
  attacksActive,

  /// Among its player's cards, only those with this can be attacked.
  drawsAttacks,

  /// Not K.O.'d in battle.
  battleProof,

  /// Does not leave play through effects of the opponent.
  effectProof,

  /// Not K.O.'d by effects of the opponent, but they can remove it otherwise.
  koProof,

  /// Not rested by effects of the opponent.
  restProof,
  cannotAttack,
  cannotBlock,

  /// Cannot become rested, and so cannot attack or block either.
  cannotBeRested,

  /// Does not become active in the next refresh of its player.
  staysRested,

  /// Has none of its printed keywords and abilities.
  silenced,

  /// Has an attribute that is not printed on it. The effect says which one.
  moreAttributes,

  /// On a Leader: its player pays `count` less for the next card that fits
  /// `against`, if they pay for it.
  cheaperNextPlay,

  /// On a Leader: the Characters of its player come into play rested.
  playsRested,

  /// On a Leader: the [AbilityTrigger.onPlay] abilities of its player's
  /// Characters and Stages are off.
  noOnPlay,

  /// On a Leader: gets one of the Energy cards that its player gains in the
  /// Energy phase.
  takesNewEnergy,

  /// On a card in hand: no effect can play it.
  notPlayedByEffects,

  /// Attacks only if its player trashes `count` cards from their hand.
  paysToAttack,

  /// On a Leader: `count` of its player's rested Energy stay so in the next
  /// refresh. Used up by that, whatever its duration.
  energyStaysRested,

  /// On a Leader: its player has one more ability, which the effect names.
  givenAbility;

  /// Whether it is about the player of the Leader that has it.
  bool get isOfLeader => switch (this) {
    .cheaperNextPlay ||
    .playsRested ||
    .noOnPlay ||
    .takesNewEnergy ||
    .energyStaysRested ||
    .givenAbility => true,
    _ => false,
  };

  /// Whether an effect that gives it has to say how much.
  bool get isCounted => switch (this) {
    .cheaperNextPlay || .paysToAttack || .energyStaysRested => true,
    _ => false,
  };

  /// Whether this keyword is bad for the card that has it.
  bool get hinders => switch (this) {
    .cannotAttack ||
    .cannotBlock ||
    .cannotBeRested ||
    .staysRested ||
    .playsRested ||
    .noOnPlay ||
    .paysToAttack ||
    .energyStaysRested ||
    .silenced => true,
    _ => false,
  };

  /// Parses a [CardKeyword] from [name].
  static CardKeyword fromName(String name) {
    final normalized = name.trim();
    for (final value in values) {
      if (value.name.toLowerCase() == normalized.toLowerCase()) {
        return value;
      }
    }
    throw ArgumentError.value(name, 'keyword', 'Unknown CardKeyword.');
  }
}

/// Combat damage attributes printed on Leaders and Characters.
enum CardAttribute {
  strike,
  slash,
  ranged,
  special,
  wisdom;

  /// Parses a [CardAttribute] case-insensitively from [name].
  static CardAttribute fromName(String name) {
    final lower = name.trim().toLowerCase();
    for (final value in values) {
      if (value.name == lower) {
        return value;
      }
    }
    throw ArgumentError.value(name, 'attribute', 'Unknown CardAttribute.');
  }
}
