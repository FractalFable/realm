import 'dart:math';

import 'package:meta/meta.dart';

import 'card_catalog.dart';

part 'ability/bindings.dart';
part 'ability/card_effects.dart';
part 'ability/choice_effects.dart';
part 'ability/conditions.dart';
part 'ability/costs.dart';
part 'ability/effect_step.dart';
part 'ability/rule_effects.dart';

/// Timing window when a [CardAbility] may activate or trigger.
enum AbilityTrigger {
  onPlay,
  whenAttacking,
  onBlock,
  onKO,
  activateMain,
  counter,
  lifeTrigger,
  endOfTurn,

  /// Resolves once, at the start of the controller's turn.
  yourTurnAura,

  /// Never resolves: its effects hold for as long as the card is in play and
  /// the ability's conditions are met. See [CardAbility.trigger].
  continuous,

  /// After the opponent has declared an attack and its own abilities are done.
  onOpponentAttack,

  /// At the same time, if the card is what the opponent attacks.
  onAttacked,
  endOfOpponentTurn,

  /// The card becomes rested, but not if it enters play that way.
  onRested,

  /// An attack of the card has taken Life.
  onAttackDamage,

  /// The card has K.O.'d the one that it battled.
  onBattleKo,

  /// The card battles one that fits [CardAbility.watch], and nobody can block
  /// any more. It may be the attacker or the one under attack.
  onBattle,

  /// That battle is over. The other card may be gone.
  onBattleEnd,

  /// These are about the cards that fit [CardAbility.watch].
  onCharacterKo,

  /// It left play in any way, a K.O. too.
  onCharacterLeft,
  onCharacterPlayed,
  onEventPlayed,
  onLifeLost,

  /// It has blocked an attack.
  onBlockerUsed,

  /// Its life trigger is used, so it is in the trash.
  onLifeTriggerUsed,

  /// Energy of the controller has gone back to the Energy deck, once for each
  /// effect or cost.
  onEnergyReturned,

  /// An effect or its cost has trashed cards from the hand of the controller.
  /// [CardAbility.watch] is about the card with that effect.
  onHandTrashed,

  /// An effect has made the controller draw cards, once for each time.
  onDraw,

  /// The card got Energy attached.
  onEnergyAttached,

  /// Before the first cards are drawn. Only a Leader is there by then.
  onGameStart,

  /// Replaces a K.O.: what the ability costs and does happens instead.
  insteadOfKo,

  /// Replaces any way out of play by a battle or an effect, a K.O. too. Making
  /// room for another card is neither.
  insteadOfLeaving,

  /// The controller has taken damage, once for each. Without Life they lose, so
  /// that does not count. A life trigger comes first.
  onDamage,

  /// Replaces that an effect rests an active card.
  insteadOfRest,

  /// Replaces all damage that one attack or effect would deal to the
  /// controller, also the last one.
  insteadOfDamage;

  /// Whether abilities with this trigger replace what would happen.
  bool get replaces => switch (this) {
    .insteadOfKo ||
    .insteadOfLeaving ||
    .insteadOfRest ||
    .insteadOfDamage => true,
    _ => false,
  };

  /// Whether an ability has to say which cards it is about.
  bool get needsWatch => switch (this) {
    .onBattle ||
    .onBattleEnd ||
    .onCharacterKo ||
    .onCharacterLeft ||
    .onCharacterPlayed ||
    .onEventPlayed ||
    .onLifeLost ||
    .onBlockerUsed ||
    .onLifeTriggerUsed => true,
    _ => false,
  };

  /// Whether an ability can have this and another trigger.
  bool get canBeOneOfTwo =>
      !replaces &&
      switch (this) {
        .activateMain ||
        .counter ||
        .lifeTrigger ||
        .yourTurnAura ||
        .onGameStart ||
        .continuous => false,
        _ => true,
      };

  /// Whether an ability can say which cards it is about. Most are otherwise
  /// about the card that has them.
  bool get canWatch =>
      needsWatch ||
      replaces && this != .insteadOfDamage ||
      switch (this) {
        .whenAttacking ||
        .onOpponentAttack ||
        .onAttacked ||
        .onRested ||
        .onAttackDamage ||
        .onBattleKo ||
        .onEnergyAttached ||
        .onHandTrashed => true,
        _ => false,
      };

  /// Whether an ability can ask what caused it.
  bool get canAskCause =>
      replaces ||
      switch (this) {
        .onKO ||
        .onCharacterKo ||
        .onCharacterLeft ||
        .onCharacterPlayed ||
        .onRested ||
        .onLifeLost ||
        .onDamage ||
        .onEnergyReturned ||
        .onEnergyAttached ||
        .onDraw ||
        .onHandTrashed => true,
        _ => false,
      };

  /// Whether it can be about a number of cards at once.
  bool get counts => switch (this) {
    .onEnergyReturned || .onHandTrashed || .onDraw => true,
    _ => false,
  };

  /// Parses an [AbilityTrigger] from its wire [name].
  static AbilityTrigger fromName(String name) {
    for (final value in values) {
      if (value.name == name) {
        return value;
      }
    }
    throw ArgumentError.value(name, 'trigger', 'Unknown AbilityTrigger.');
  }
}

/// What may have caused something that an ability reacts to or replaces.
enum AbilityCause {
  /// An effect of either player, or the cost of one.
  effect,
  ownEffect,
  opponentEffect,

  /// An effect that a Character of the opponent has in play, or has when it
  /// leaves. Its life trigger is none.
  opponentCharacter,

  /// An attack.
  battle,

  /// Any K.O., in battle or by an effect.
  ko;

  /// Parses an [AbilityCause] from its wire [name].
  static AbilityCause fromName(String name) {
    for (final value in values) {
      if (value.name == name) {
        return value;
      }
    }
    throw ArgumentError.value(name, 'by', 'Unknown AbilityCause.');
  }
}

/// Which player owns a candidate target.
enum TargetOwner {
  self,
  opponent,
  any;

  /// Parses a [TargetOwner] from its wire [name].
  static TargetOwner fromName(String name) {
    for (final value in values) {
      if (value.name == name) {
        return value;
      }
    }
    throw ArgumentError.value(name, 'owner', 'Unknown TargetOwner.');
  }
}

/// Which board or game zone a [TargetFilter] inspects.
enum TargetZone {
  leader,
  character,
  leaderOrCharacter,

  /// Leader, Characters, and Stage.
  field,
  hand,
  trash,
  life,
  deckTop;

  /// Parses a [TargetZone] from its wire [name].
  static TargetZone fromName(String name) {
    for (final value in values) {
      if (value.name == name) {
        return value;
      }
    }
    throw ArgumentError.value(name, 'zone', 'Unknown TargetZone.');
  }

  /// Whether cards there are in play.
  bool get isInPlay => switch (this) {
    .leader || .character || .leaderOrCharacter || .field => true,
    .hand || .trash || .life || .deckTop => false,
  };
}

/// Lifetime of a temporary power or cost modifier.
enum ModifierDuration {
  thisBattle,
  thisTurn,
  untilStartOfNextTurn,

  /// Until the opponent's turn ends: the one that comes next, or the one
  /// going on.
  untilEndOfOpponentTurn,

  /// Until the end of the next turn that its player starts.
  untilEndOfNextTurn,

  /// For the effects of [AbilityTrigger.continuous] abilities, and only those.
  continuous;

  static ModifierDuration _of(Map<String, Object?> json) =>
      switch (_optString(json, 'duration')) {
        final String name => fromName(name),
        null => .continuous,
      };

  /// Parses a [ModifierDuration] from its wire [name].
  static ModifierDuration fromName(String name) {
    for (final value in values) {
      if (value.name == name) {
        return value;
      }
    }
    throw ArgumentError.value(name, 'duration', 'Unknown ModifierDuration.');
  }
}

/// Declarative predicate matching cards in a zone for targeting or search.
@immutable
class const TargetFilter({
  required final TargetOwner owner,
  required final TargetZone zone,
  final Set<CardType> cardTypes = const {},
  final int? maxCost,
  final int? maxPower,
  final String? requiredTrait,
  final CardColor? requiredColor,
  final bool mustBeRested = false,
  final bool mustBeActive = false,
  final bool excludeSelf = false,

  /// Only the card that has the ability.
  final bool onlySelf = false,

  /// Only the card that this one battles right now.
  final bool inBattleWithSelf = false,
  final int? minCost,
  final int? minPower,

  /// Any one of these traits is enough.
  final Set<String> anyTraits = const {},

  /// Any one of these card names is enough.
  final Set<String> names = const {},
  final Set<String> excludedNames = const {},
  final CardAttribute? requiredAttribute,
  final CardKeyword? requiredKeyword,

  /// Whether the card must have a life trigger, or must not have one.
  final bool? hasLifeTrigger,

  /// Only cards without rules text of their own.
  final bool withoutEffect = false,

  /// A trait that has this text in it.
  final String? traitContains,

  /// Printed cost and power, whatever effects change.
  final int? minBaseCost,
  final int? maxBaseCost,
  final int? minBasePower,
  final int? maxBasePower,

  /// Only cards with more than one color.
  final bool multicolored = false,

  /// A second zone, such as for "from your hand or trash".
  final TargetZone? orZone,

  /// If not empty, one of these has to fit as well. They look at the same cards
  /// as this filter, whatever their own owner and zone are.
  final List<TargetFilter> anyOf = const [],

  /// A cost no higher than this number, such as how much Life someone has.
  final CountedNumber? maxCostOf,

  /// Only cards with that much Energy attached to them.
  final int minAttachedEnergy = 0,

  /// Only the cards that [WithTargetEffect] or [PlayCardEffect.then] is about.
  /// The engine puts them into [chosenIds] once they are known.
  final bool chosen = false,
  final Set<String>? chosenIds,

  /// Only cards other than those, or only cards that share no color with them.
  /// The engine puts them into [excludedIds] and [withoutColors].
  final bool notChosen = false,
  final Set<String> excludedIds = const {},
  final bool otherColorThanChosen = false,
  final Set<CardColor> withoutColors = const {},

  /// Only the cards that paid the cost of the ability, or only cards with a
  /// name of those. The engine puts them into [chosenIds] and [names].
  final bool paid = false,
  final bool namedAsPaid = false,

  /// Only cards that cost as much as they have Energy attached.
  final bool costIsAttachedEnergy = false,

  /// Only cards that have no Counter printed on them.
  final bool withoutCounter = false,

  /// Only cards that do not have one of these. Triggers, attributes, and traits
  /// are those that are printed.
  final AbilityTrigger? withoutTrigger,
  final CardAttribute? withoutAttribute,
  final CardKeyword? withoutKeyword,
  final String? withoutTraitContains,

  /// Only the card that attacks right now, or only the one under attack.
  final bool attacking = false,
  final bool attacked = false,

  /// Only the card that the ability reacts to, or what would happen to which it
  /// replaces. The engine puts it into [chosenIds].
  final bool triggerCard = false,

  /// What the cards that one choice takes have to be together: no two with the
  /// same name, and no more than this in all.
  final bool differentNames = false,
  final int? maxTotalCost,
  final int? maxTotalPower,

  /// Only these cards, whatever else the filter says. Set by the engine once a
  /// cost is accepted, so that what is paid first cannot change what fits.
  final Set<String>? onlyIds,

  /// Whether the text says which card pays, or the player has chosen it, though
  /// [onlyIds] does not tell. Set by the engine together with them.
  final bool onlyIdsAreNamed = false,
}) {
  /// Decodes a [TargetFilter] from JSON.
  factory TargetFilter.fromJson(Map<String, Object?> json) =>
      TargetFilter._read(
        // The later of the two would say which cards, without the other.
        _notBoth(_notBoth(json, 'paid', 'chosen'), 'namedAsPaid', 'names'),
        owner: TargetOwner.fromName(_reqString(json, 'owner')),
        zone: TargetZone.fromName(_reqString(json, 'zone')),
      );

  factory TargetFilter._read(
    Map<String, Object?> json, {
    required TargetOwner owner,
    required TargetZone zone,
  }) => TargetFilter(
    owner: owner,
    zone: zone,
    cardTypes: {
      for (final raw in _optStringList(json, 'cardTypes'))
        CardType.fromName(raw),
    },
    maxCost: _optInt(json, 'maxCost'),
    maxPower: _optInt(json, 'maxPower'),
    requiredTrait: _optString(json, 'requiredTrait'),
    requiredColor: switch (_optString(json, 'requiredColor')) {
      final String color => CardColor.fromName(color),
      null => null,
    },
    mustBeRested: _optBool(json, 'mustBeRested'),
    mustBeActive: _optBool(json, 'mustBeActive'),
    excludeSelf: _optBool(json, 'excludeSelf'),
    onlySelf: _optBool(json, 'onlySelf'),
    inBattleWithSelf: _optBool(json, 'inBattleWithSelf'),
    minCost: _optInt(json, 'minCost'),
    minPower: _optInt(json, 'minPower'),
    anyTraits: _optStringList(json, 'anyTraits').toSet(),
    names: _optStringList(json, 'names').toSet(),
    excludedNames: _optStringList(json, 'excludedNames').toSet(),
    requiredAttribute: switch (_optString(json, 'requiredAttribute')) {
      final String attribute => CardAttribute.fromName(attribute),
      null => null,
    },
    requiredKeyword: switch (_optString(json, 'requiredKeyword')) {
      final String keyword => CardKeyword.fromName(keyword),
      null => null,
    },
    hasLifeTrigger: json['hasLifeTrigger'] == null
        ? null
        : _optBool(json, 'hasLifeTrigger'),
    withoutEffect: _optBool(json, 'withoutEffect'),
    traitContains: _optString(json, 'traitContains'),
    minBaseCost: _optInt(json, 'minBaseCost'),
    maxBaseCost: _optInt(json, 'maxBaseCost'),
    minBasePower: _optInt(json, 'minBasePower'),
    maxBasePower: _optInt(json, 'maxBasePower'),
    multicolored: _optBool(json, 'multicolored'),
    orZone: switch (_optString(json, 'orZone')) {
      final String zone => TargetZone.fromName(zone),
      null => null,
    },
    anyOf: [
      for (final raw in _optList(json, 'anyOf'))
        _alternative(_asMap(raw, 'anyOf'), owner, zone),
    ],
    maxCostOf: switch (json['maxCostOf']) {
      null => null,
      final number => CountedNumber.fromJson(_asMap(number, 'maxCostOf')),
    },
    withoutCounter: _optBool(json, 'withoutCounter'),
    withoutTrigger: switch (_optString(json, 'withoutTrigger')) {
      final String trigger => AbilityTrigger.fromName(trigger),
      null => null,
    },
    withoutAttribute: switch (_optString(json, 'withoutAttribute')) {
      final String attribute => CardAttribute.fromName(attribute),
      null => null,
    },
    withoutKeyword: switch (_optString(json, 'withoutKeyword')) {
      final String keyword => CardKeyword.fromName(keyword),
      null => null,
    },
    withoutTraitContains: _optString(json, 'withoutTraitContains'),
    attacking: _optBool(json, 'attacking'),
    attacked: _optBool(json, 'attacked'),
    triggerCard: _optBool(json, 'triggerCard'),
    differentNames: _optBool(json, 'differentNames'),
    maxTotalCost: _optInt(json, 'maxTotalCost'),
    maxTotalPower: _optInt(json, 'maxTotalPower'),
    chosen: _optBool(json, 'chosen'),
    chosenIds: json['chosenIds'] == null
        ? null
        : _optStringList(json, 'chosenIds').toSet(),
    notChosen: _optBool(json, 'notChosen'),
    excludedIds: _optStringList(json, 'excludedIds').toSet(),
    otherColorThanChosen: _optBool(json, 'otherColorThanChosen'),
    withoutColors: {
      for (final color in _optStringList(json, 'withoutColors'))
        CardColor.fromName(color),
    },
    paid: _optBool(json, 'paid'),
    namedAsPaid: _optBool(json, 'namedAsPaid'),
    costIsAttachedEnergy: _optBool(json, 'costIsAttachedEnergy'),
    minAttachedEnergy: switch (_optInt(json, 'minAttachedEnergy')) {
      null => 0,
      _ when !zone.isInPlay && json['orZone'] == null =>
        throw ArgumentError.value(
          zone.name,
          'minAttachedEnergy',
          'Only cards in play have Energy.',
        ),
      final count => count,
    },
  );

  /// Whether it says nothing about the cards but whose and where they are.
  bool get isWithoutLimits => toJson().keys.every(
    const {'owner', 'zone', 'cardTypes', 'onlySelf'}.contains,
  );

  static TargetFilter _alternative(
    Map<String, Object?> json,
    TargetOwner owner,
    TargetZone zone,
  ) {
    for (final key in const ['owner', 'zone', 'orZone']) {
      if (json.containsKey(key)) {
        throw ArgumentError.value(
          json[key],
          key,
          'A filter within "anyOf" looks where the outer one does.',
        );
      }
    }
    return TargetFilter._read(json, owner: owner, zone: zone);
  }

  /// Whether the cards that one choice takes have to fit together.
  bool get isAboutAll =>
      differentNames || maxTotalCost != null || maxTotalPower != null;

  /// Whether it asks for the power that a card has at the moment.
  bool get asksForPower =>
      minPower != null ||
      maxPower != null ||
      anyOf.any((filter) => filter.asksForPower);

  /// Whether the text says which card it is, such as "this Character", "your
  /// Leader", or one that was chosen before, so that nobody chooses it.
  bool get isNamed =>
      onlySelf ||
      inBattleWithSelf ||
      attacking ||
      attacked ||
      chosenIds != null ||
      onlyIdsAreNamed ||
      zone == .leader && orZone == null;

  /// All zones in which this filter looks.
  List<TargetZone> get zones => [zone, ?orZone];

  /// Encodes this filter to JSON.
  Map<String, Object?> toJson() => {
    'owner': owner.name,
    'zone': zone.name,
    if (cardTypes.isNotEmpty) 'cardTypes': [for (final t in cardTypes) t.name],
    if (maxCost != null) 'maxCost': maxCost,
    if (maxPower != null) 'maxPower': maxPower,
    if (requiredTrait != null) 'requiredTrait': requiredTrait,
    if (requiredColor != null) 'requiredColor': requiredColor!.name,
    if (mustBeRested) 'mustBeRested': true,
    if (mustBeActive) 'mustBeActive': true,
    if (excludeSelf) 'excludeSelf': true,
    if (onlySelf) 'onlySelf': true,
    if (inBattleWithSelf) 'inBattleWithSelf': true,
    if (minCost != null) 'minCost': minCost,
    if (minPower != null) 'minPower': minPower,
    if (anyTraits.isNotEmpty) 'anyTraits': anyTraits.toList(),
    if (names.isNotEmpty) 'names': names.toList(),
    if (excludedNames.isNotEmpty) 'excludedNames': excludedNames.toList(),
    if (requiredAttribute != null) 'requiredAttribute': requiredAttribute!.name,
    if (requiredKeyword != null) 'requiredKeyword': requiredKeyword!.name,
    if (hasLifeTrigger != null) 'hasLifeTrigger': hasLifeTrigger,
    if (withoutEffect) 'withoutEffect': true,
    if (traitContains != null) 'traitContains': traitContains,
    if (minBaseCost != null) 'minBaseCost': minBaseCost,
    if (maxBaseCost != null) 'maxBaseCost': maxBaseCost,
    if (minBasePower != null) 'minBasePower': minBasePower,
    if (maxBasePower != null) 'maxBasePower': maxBasePower,
    if (multicolored) 'multicolored': true,
    if (orZone != null) 'orZone': orZone!.name,
    if (anyOf.isNotEmpty)
      'anyOf': [
        for (final filter in anyOf)
          filter.toJson()
            ..remove('owner')
            ..remove('zone'),
      ],
    if (maxCostOf != null) 'maxCostOf': maxCostOf!.toJson(),
    if (minAttachedEnergy > 0) 'minAttachedEnergy': minAttachedEnergy,
    if (withoutCounter) 'withoutCounter': true,
    'withoutTrigger': ?withoutTrigger?.name,
    'withoutAttribute': ?withoutAttribute?.name,
    'withoutKeyword': ?withoutKeyword?.name,
    'withoutTraitContains': ?withoutTraitContains,
    if (attacking) 'attacking': true,
    if (attacked) 'attacked': true,
    if (triggerCard) 'triggerCard': true,
    if (differentNames) 'differentNames': true,
    if (maxTotalCost != null) 'maxTotalCost': maxTotalCost,
    if (maxTotalPower != null) 'maxTotalPower': maxTotalPower,
    if (chosen) 'chosen': true,
    if (chosenIds != null) 'chosenIds': chosenIds!.toList(),
    if (notChosen) 'notChosen': true,
    if (excludedIds.isNotEmpty) 'excludedIds': excludedIds.toList(),
    if (otherColorThanChosen) 'otherColorThanChosen': true,
    if (withoutColors.isNotEmpty)
      'withoutColors': [for (final color in withoutColors) color.name],
    if (paid) 'paid': true,
    if (namedAsPaid) 'namedAsPaid': true,
    if (costIsAttachedEnergy) 'costIsAttachedEnergy': true,
  };
}

/// How much of something a player has at the moment.
@immutable
class const CountedNumber({
  required final Countable of,
  final TargetOwner owner = .self,
}) {
  /// Decodes a [CountedNumber] from JSON.
  factory CountedNumber.fromJson(Map<String, Object?> json) => CountedNumber(
    of: Countable.fromName(_reqString(json, 'of')),
    owner: switch (_optString(json, 'owner')) {
      final String owner => TargetOwner.fromName(owner),
      null => .self,
    },
  );

  /// Encodes this number to JSON.
  Map<String, Object?> toJson() => {'of': of.name, 'owner': owner.name};
}

/// The order in which continuous abilities are added up. Each step sees what the
/// ones before it have changed, and nothing of its own, so no two abilities can
/// go on changing each other.
enum ContinuousStep {
  /// Who is silenced, because the abilities of those do not count.
  silencing,

  /// The costs of cards in play. An ability that changes something else as well
  /// does that in one of the later steps.
  costs,

  /// Base power.
  basePower,

  /// Base power that is the same as that of another card.
  sameBasePower,

  /// Power on top of that.
  power,

  /// Changes of either that ask how much power a card has.
  powerByPower,

  /// All others, such as keywords.
  others,
}

/// Structured, serializable ability attached to a [CardDefinition].
///
/// The effects of an [AbilityTrigger.continuous] ability can only change power
/// or cost, or give keywords, and reach every card that matches.
@immutable
class const CardAbility({
  required final String id,
  required final AbilityTrigger trigger,
  required final List<EffectStep> effects,
  final int energyRequired = 0,
  final bool oncePerTurn = false,
  final List<AbilityCost> costs = const [],
  final List<AbilityCondition> conditions = const [],

  /// Whether its player is asked before it resolves by itself.
  final bool optional = false,

  /// The cards that a reaction or a replacement is about. It sees them as they
  /// were just before, or after for one that has come into play.
  final TargetFilter? watch,

  /// If not empty, one of these has to be the cause.
  final Set<AbilityCause> by = const {},

  /// Where the card of [AbilityTrigger.onCharacterPlayed] has to come from.
  final TargetZone? from,

  /// For [AbilityTrigger.onLifeLost]: whether it is only about a card that
  /// has come to its player's hand.
  final bool toHand = false,

  /// How many cards it takes at once, for a trigger that [AbilityTrigger.counts].
  final int min = 1,

  /// Something else that starts this ability, too.
  final AbilityTrigger? orTrigger,

  /// The cards that [orTrigger] is about, as [watch] is for [trigger].
  final TargetFilter? orWatch,

  /// What has to be the cause for [orTrigger], if that is not the same as [by].
  /// Then it can also be the [trigger] itself.
  final Set<AbilityCause> orBy = const {},
}) {
  /// Decodes a [CardAbility] from JSON.
  factory CardAbility.fromJson(Map<String, Object?> json) => CardAbility(
    id: _reqString(json, 'id'),
    trigger: AbilityTrigger.fromName(_reqString(json, 'trigger')),
    effects: [
      for (final raw in _reqList(json, 'effects'))
        EffectStep.fromJson(_asMap(raw, 'effects')),
    ],
    energyRequired:
        _optInt(json, 'energyRequired') ?? _optInt(json, 'donRequired') ?? 0,
    oncePerTurn: _optBool(json, 'oncePerTurn'),
    costs: [
      for (final raw in _optList(json, 'costs'))
        AbilityCost.fromJson(_asMap(raw, 'costs')),
    ],
    conditions: [
      for (final raw in _optList(json, 'conditions'))
        AbilityCondition.fromJson(_asMap(raw, 'conditions')),
    ],
    optional: _optBool(json, 'optional'),
    watch: switch (json['watch']) {
      null => null,
      final filter => TargetFilter.fromJson(_asMap(filter, 'watch')),
    },
    by: _causes(json, 'by'),
    from: switch (_optString(json, 'from')) {
      final String zone => TargetZone.fromName(zone),
      null => null,
    },
    toHand: switch (_optString(json, 'to')) {
      null => false,
      'hand' => true,
      final other => throw ArgumentError.value(other, 'to', 'Must be "hand".'),
    },
    min: _optInt(json, 'min') ?? 1,
    orTrigger: switch (_optString(json, 'orTrigger')) {
      final String trigger => AbilityTrigger.fromName(trigger),
      null => null,
    },
    orWatch: switch (json['orWatch']) {
      null => null,
      final filter => TargetFilter.fromJson(_asMap(filter, 'orWatch')),
    },
    orBy: _causes(json, 'orBy'),
  );

  static Set<AbilityCause> _causes(Map<String, Object?> json, String key) =>
      switch (json[key]) {
        final String cause => {AbilityCause.fromName(cause)},
        _ => {
          for (final cause in _optStringList(json, key))
            AbilityCause.fromName(cause),
        },
      };

  // The same few abilities are asked for all the time.
  static final _isAboutTriggerCard = Expando<bool>();

  /// This ability once it is known that it is about the cards [ids]. See
  /// [TargetFilter.triggerCard].
  CardAbility about(Set<String> ids) {
    if (!(_isAboutTriggerCard[this] ??= mentionsTriggerCard(toJson()))) {
      return this;
    }
    final json = toJson();
    final bound = _bound(
      json,
      (json) => json['triggerCard'] == true
          ? ({...json, 'chosenIds': ids.toList()}..remove('triggerCard'))
          : json,
    );
    return CardAbility.fromJson(bound! as Map<String, Object?>);
  }

  /// This ability as the card [cardId] gives it to another. The new [id] keeps
  /// it apart from what that one has itself.
  CardAbility givenBy(String cardId) =>
      CardAbility.fromJson({...toJson(), 'id': '$cardId $id'});

  /// This ability as [orTrigger] starts it.
  CardAbility? get other => switch (orTrigger) {
    null => null,
    final trigger => CardAbility(
      id: id,
      trigger: trigger,
      effects: effects,
      energyRequired: energyRequired,
      oncePerTurn: oncePerTurn,
      costs: costs,
      conditions: conditions,
      optional: optional,
      watch: orWatch,
      by: orBy.isEmpty ? by : orBy,
    ),
  };

  /// The [id] that no card can use, because it stands for the rules themselves.
  static const idOfRules = 'phase';

  /// Encodes this ability to JSON.
  Map<String, Object?> toJson() => {
    'id': id,
    'trigger': trigger.name,
    'effects': [for (final e in effects) e.toJson()],
    if (energyRequired > 0) 'energyRequired': energyRequired,
    if (oncePerTurn) 'oncePerTurn': true,
    if (costs.isNotEmpty) 'costs': [for (final c in costs) c.toJson()],
    if (conditions.isNotEmpty)
      'conditions': [for (final c in conditions) c.toJson()],
    if (optional) 'optional': true,
    if (watch != null) 'watch': watch!.toJson(),
    if (by.isNotEmpty) 'by': [for (final cause in by) cause.name],
    if (from != null) 'from': from!.name,
    if (toHand) 'to': 'hand',
    if (min > 1) 'min': min,
    if (orTrigger != null) 'orTrigger': orTrigger!.name,
    if (orWatch != null) 'orWatch': orWatch!.toJson(),
    if (orBy.isNotEmpty) 'orBy': [for (final cause in orBy) cause.name],
  };
}

String _reqString(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is String && value.isNotEmpty) {
    return value;
  }
  throw ArgumentError.value(value, key, 'Expected non-empty String.');
}

String? _optString(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value == null) {
    return null;
  }
  if (value is String) {
    return value;
  }
  throw ArgumentError.value(value, key, 'Expected String or null.');
}

int _reqInt(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is int) {
    return value;
  }
  throw ArgumentError.value(value, key, 'Expected int.');
}

int? _optInt(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value == null) {
    return null;
  }
  if (value is int) {
    return value;
  }
  throw ArgumentError.value(value, key, 'Expected int or null.');
}

/// The number at [key], which only may be missing if there is one at [other].
int? _optIntWith(
  Map<String, Object?> json,
  String key, {
  required String other,
}) {
  final value = _optInt(json, key);
  if (value == null && json[other] == null) {
    throw ArgumentError.value(value, key, 'Expected "$key" or "$other".');
  }
  return value;
}

/// [json], in which only one of [first] and [second] can stand.
Map<String, Object?> _notBoth(
  Map<String, Object?> json,
  String first,
  String second,
) => json[first] == null || json[second] == null
    ? json
    : throw ArgumentError.value(
        json[first],
        first,
        'Cannot stand beside "$second".',
      );

/// Whether the opponent makes the choice, from "chosenBy".
/// Whether nobody chooses. A player who takes a card from the other one's hand
/// sees only backs, so that is the same.
bool _byChance(Map<String, Object?> json) => switch (json) {
  {'chosenBy': 'chance'} => true,
  {'chosenBy': 'opponent', 'target': {'zone': 'hand', 'owner': 'self'}} => true,
  _ => false,
};

bool _optChooser(Map<String, Object?> json) =>
    switch (_optString(json, 'chosenBy')) {
      null || 'self' => false,
      'opponent' => true,
      final other => throw ArgumentError.value(
        other,
        'chosenBy',
        'Expected "self" or "opponent".',
      ),
    };

Per? _optPer(Map<String, Object?> json) => switch (json['per']) {
  null => null,
  final per => Per.fromJson(_asMap(per, 'per')),
};

TargetOwner _optOwner(Map<String, Object?> json) =>
    switch (_optString(json, 'owner')) {
      final owner? => TargetOwner.fromName(owner),
      null => .self,
    };

bool _reqBool(Map<String, Object?> json, String key) {
  if (json[key] == null) {
    throw ArgumentError.value(null, key, 'Expected bool.');
  }
  return _optBool(json, key);
}

bool _optBool(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value == null) {
    return false;
  }
  if (value is bool) {
    return value;
  }
  throw ArgumentError.value(value, key, 'Expected bool or null.');
}

List<Object?> _reqList(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is List<Object?>) {
    return value;
  }
  throw ArgumentError.value(value, key, 'Expected List.');
}

List<Object?> _optList(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value == null) {
    return const [];
  }
  if (value is List<Object?>) {
    return value;
  }
  throw ArgumentError.value(value, key, 'Expected List or null.');
}

List<String> _optStringList(Map<String, Object?> json, String key) => [
  for (final item in _optList(json, key))
    if (item is String)
      item
    else
      throw ArgumentError.value(item, key, 'Expected String element.'),
];

Map<String, Object?> _reqMap(Map<String, Object?> json, String key) =>
    _asMap(json[key], key);

Map<String, Object?> _asMap(Object? value, String key) {
  if (value is Map<String, Object?>) {
    return value;
  }
  if (value is Map) {
    final result = <String, Object?>{};
    for (final entry in value.entries) {
      if (entry.key is! String) {
        throw ArgumentError.value(entry.key, key, 'Expected String map key.');
      }
      result[entry.key as String] = entry.value;
    }
    return result;
  }
  throw ArgumentError.value(value, key, 'Expected JSON object.');
}
