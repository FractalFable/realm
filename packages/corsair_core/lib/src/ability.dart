import 'dart:math';

import 'package:meta/meta.dart';

import 'card_catalog.dart';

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

/// Cost paid to activate or trigger a [CardAbility].
@immutable
sealed class AbilityCost {
  const AbilityCost();

  /// Decodes an [AbilityCost] from JSON.
  factory AbilityCost.fromJson(Map<String, Object?> json) => switch (_reqString(
    json,
    'kind',
  )) {
    'restEnergy' || 'restDon' => RestEnergyCost(
      _reqInt(json, 'amount'),
      orMore: _optBool(json, 'orMore'),
    ),
    'restSelf' => const RestSelfCost(),
    'trashFromHand' => TrashFromHandCost(
      _reqInt(json, 'count'),
      filter: switch (json['filter']) {
        null => null,
        final filter => TargetFilter.fromJson(_asMap(filter, 'filter')),
      },
      orMore: _optBool(json, 'orMore'),
    ),
    'returnEnergy' || 'donMinus' => ReturnEnergyCost(
      _reqInt(json, 'amount'),
      choice: _optBool(json, 'choice'),
      activeOnly: _optBool(json, 'activeOnly'),
      orMore: _optBool(json, 'orMore'),
    ),
    'detachEnergy' => ReturnEnergyCost(_reqInt(json, 'amount'), detaches: true),
    'moveCards' || 'restCards' || 'koCards' => CardsCost(
      kind: CardsCostKind.fromName(_reqString(json, 'kind')),
      target: TargetFilter.fromJson(_reqMap(json, 'target')),
      count: _reqInt(json, 'count'),
      to: switch (_optString(json, 'to')) {
        final String to => CardDestination.fromName(to),
        null => null,
      },
      orEnergy: _optBool(json, 'orEnergy'),
      orMore: _optBool(json, 'orMore'),
      faceUp: _optBool(json, 'faceUp'),
    ),
    'revealFromHand' => CardsCost(
      kind: .revealFromHand,
      target: TargetFilter.fromJson(_reqMap(json, 'filter')),
      count: _reqInt(json, 'count'),
      orMore: _optBool(json, 'orMore'),
    ),
    'modifyPower' => CardsCost(
      kind: .modifyPower,
      target: TargetFilter.fromJson(_reqMap(json, 'target')),
      count: _optInt(json, 'count') ?? 1,
      delta: _reqInt(json, 'delta'),
      duration: ModifierDuration.fromName(_reqString(json, 'duration')),
    ),
    'trashSelf' => const TrashSelfCost(),
    'takeLife' => TakeLifeCost(
      _optIntWith(json, 'count', other: 'all') ?? 1,
      all: _optBool(json, 'all'),
      orBottom: _optBool(json, 'orBottom'),
    ),
    'trashLife' => TrashLifeCost(
      _optIntWith(json, 'count', other: 'all') ?? 1,
      all: _optBool(json, 'all'),
      orBottom: _optBool(json, 'orBottom'),
    ),
    'turnLife' => TurnLifeCost(
      _reqInt(json, 'count'),
      faceUp: _reqBool(json, 'faceUp'),
      orBottom: _optBool(json, 'orBottom'),
    ),
    'attachEnergy' => AttachEnergyCost(
      AttachEnergyEffect._read(json, minTargets: 1),
    ),
    final other => throw ArgumentError.value(
      other,
      'kind',
      'Unknown AbilityCost kind.',
    ),
  };

  /// Encodes this cost to JSON.
  Map<String, Object?> toJson();
}

/// Rests [amount] active Energy cards in the Cost Area.
@immutable
final class const RestEnergyCost(
  final int amount, {

  /// Whether the player may rest more.
  final bool orMore = false,
}) extends AbilityCost {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'restEnergy',
    'amount': amount,
    if (orMore) 'orMore': true,
  };
}

/// Rests the card that owns this ability.
@immutable
final class const RestSelfCost() extends AbilityCost {
  @override
  Map<String, Object?> toJson() => {'kind': 'restSelf'};
}

/// Trashes [count] cards from the activating player's hand, which they choose
/// among those that match [filter], if there is one.
@immutable
final class const TrashFromHandCost(
  final int count, {
  final TargetFilter? filter,

  /// Whether the player may trash more.
  final bool orMore = false,
}) extends AbilityCost {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'trashFromHand',
    'count': count,
    if (filter != null) 'filter': filter!.toJson(),
    if (orMore) 'orMore': true,
  };
}

/// Returns [amount] Energy cards to the Energy Deck.
@immutable
final class const ReturnEnergyCost(
  final int amount, {

  /// Whether the player chooses which, also among those attached to cards. If
  /// not, rested ones go first, and attached ones stay.
  final bool choice = false,

  /// Whether only active ones that are not attached can pay. They are all the
  /// same, so there is no choice.
  final bool activeOnly = false,

  /// Whether the player may return more, and then also chooses which.
  final bool orMore = false,

  /// Whether it is Energy of cards that goes back beside them, rested, and not
  /// to the Energy Deck. The player chooses which.
  final bool detaches = false,
}) extends AbilityCost {
  /// Whether paying this is a choice.
  bool get isChosen => orMore || detaches || choice && !activeOnly;

  @override
  Map<String, Object?> toJson() => {
    'kind': detaches ? 'detachEnergy' : 'returnEnergy',
    'amount': amount,
    if (choice) 'choice': true,
    if (activeOnly) 'activeOnly': true,
    if (orMore) 'orMore': true,
  };
}

/// What a [CardsCost] does with the cards.
enum CardsCostKind {
  moveCards,
  restCards,
  koCards,
  revealFromHand,
  modifyPower;

  /// Parses a [CardsCostKind] from its wire [name].
  static CardsCostKind fromName(String name) => values.byName(name);
}

/// Does something with [count] cards that match [target], which the player
/// chooses.
@immutable
final class const CardsCost({
  required final CardsCostKind kind,
  required final TargetFilter target,
  required final int count,

  /// Where [CardsCostKind.moveCards] puts them.
  final CardDestination? to,

  /// What the kind `modifyPower` adds to the power of each.
  final int delta = 0,
  final ModifierDuration duration = .thisTurn,

  /// Whether active Energy counts as a card that the kind `restCards` rests.
  final bool orEnergy = false,

  /// Whether the player may choose more than [count].
  final bool orMore = false,

  /// Whether both players see the cards that go to Life.
  final bool faceUp = false,
}) extends AbilityCost {
  /// This cost for the cards that match [target].
  CardsCost on(TargetFilter target) => CardsCost(
    kind: kind,
    target: target,
    count: count,
    to: to,
    delta: delta,
    duration: duration,
    orMore: orMore,
    faceUp: faceUp,
  );

  /// This cost once the cards [ids] are chosen to pay it.
  TargetedEffect paidWith(List<String> ids) =>
      CardsCost(
        kind: kind,
        target: target,
        count: ids.length,
        to: to,
        delta: delta,
        duration: duration,
        faceUp: faceUp,
      ).stepOn(
        TargetFilter(
          owner: target.owner,
          zone: target.zone,
          orZone: target.orZone,
          onlyIds: ids.toSet(),
          onlyIdsAreNamed: true,
        ),
      );

  /// The same as an effect, with a choice that has to be made.
  TargetedEffect get step => stepOn(target);

  /// [step] with another [target].
  TargetedEffect stepOn(TargetFilter target) => switch (kind) {
    .moveCards => MoveCardsEffect(
      target: target,
      to: to ?? .trash,
      minTargets: count,
      maxTargets: count,
      faceUp: faceUp,
    ),
    .restCards => RestTargetEffect(
      target: target,
      minTargets: count,
      maxTargets: count,
      orEnergy: orEnergy,
    ),
    .koCards => KoTargetEffect(
      target: target,
      minTargets: count,
      maxTargets: count,
    ),
    .revealFromHand => RevealFromHandEffect(
      target: target,
      minTargets: count,
      maxTargets: count,
    ),
    .modifyPower => ModifyPowerEffect(
      target: target,
      delta: delta,
      duration: duration,
      minTargets: count,
      maxTargets: count,
    ),
  };

  @override
  Map<String, Object?> toJson() => {
    'kind': kind.name,
    kind == .revealFromHand ? 'filter' : 'target': target.toJson(),
    'count': count,
    if (to != null) 'to': to!.name,
    if (orEnergy) 'orEnergy': true,
    if (orMore) 'orMore': true,
    if (faceUp) 'faceUp': true,
    if (kind == .modifyPower) ...{'delta': delta, 'duration': duration.name},
  };
}

/// Trashes the source card as part of the cost.
@immutable
final class const TrashSelfCost() extends AbilityCost {
  @override
  Map<String, Object?> toJson() => {'kind': 'trashSelf'};
}

/// Adds [count] cards from the top of the activating player's Life to hand.
@immutable
final class const TakeLifeCost(
  final int count, {

  /// Whether it is all of them, one at least, whatever [count] says.
  final bool all = false,

  /// Whether the player may take them from the bottom instead.
  final bool orBottom = false,
}) extends AbilityCost {
  /// How many cards that are for someone with [life] of them.
  int countWith(int life) => all ? max(1, life) : count;

  @override
  Map<String, Object?> toJson() => {
    'kind': 'takeLife',
    if (all) 'all': true else 'count': count,
    if (orBottom) 'orBottom': true,
  };
}

/// Trashes [count] of the player's own Life cards from the top.
@immutable
final class const TrashLifeCost(
  final int count, {

  /// Whether it is all of them, one at least, whatever [count] says.
  final bool all = false,

  /// Whether the player may trash them from the bottom instead.
  final bool orBottom = false,
}) extends AbilityCost {
  /// How many cards that are for someone with [life] of them.
  int countWith(int life) => all ? max(1, life) : count;

  @override
  Map<String, Object?> toJson() => {
    'kind': 'trashLife',
    if (all) 'all': true else 'count': count,
    if (orBottom) 'orBottom': true,
  };
}

/// Attaches Energy, all of it, to a card that the player chooses.
@immutable
final class const AttachEnergyCost(final AttachEnergyEffect step)
    extends AbilityCost {
  @override
  Map<String, Object?> toJson() => step.toJson()..remove('minTargets');
}

/// Turns the top [count] of the player's own Life cards, which all have to lie
/// the other way.
@immutable
final class const TurnLifeCost(
  final int count, {
  required final bool faceUp,

  /// Whether the player may turn those at the bottom instead.
  final bool orBottom = false,
}) extends AbilityCost {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'turnLife',
    'count': count,
    'faceUp': faceUp,
    if (orBottom) 'orBottom': true,
  };
}

/// Atomic effect step executed in sequence when an ability resolves.
@immutable
sealed class EffectStep {
  const EffectStep();

  /// Decodes an [EffectStep] from JSON.
  factory EffectStep.fromJson(Map<String, Object?> json) =>
      switch (_reqString(json, 'kind')) {
        'draw' => DrawCardsEffect(
          json['upToHand'] != null
              ? 1
              : _optIntWith(json, 'count', other: 'perTriggerCard') ?? 1,
          perTriggerCard: _optBool(json, 'perTriggerCard'),
          upToHand: _optInt(json, 'upToHand'),
          owner: _optOwner(json),
          per: _optPer(json),
          upTo: _optBool(json, 'upTo'),
        ),
        'setPower' => ModifyPowerEffect(
          target: TargetFilter.fromJson(_reqMap(json, 'target')),
          delta: 0,
          value: _reqInt(json, 'power'),
          duration: ModifierDuration._of(json),
          maxTargets: _optInt(json, 'maxTargets') ?? 1,
          minTargets: _optInt(json, 'minTargets') ?? 0,
          allTargets: _optBool(json, 'allTargets'),
        ),
        'setCost' => ModifyCostEffect(
          target: TargetFilter.fromJson(_reqMap(json, 'target')),
          delta: 0,
          value: _reqInt(json, 'cost'),
          duration: ModifierDuration._of(json),
          maxTargets: _optInt(json, 'maxTargets') ?? 1,
          minTargets: _optInt(json, 'minTargets') ?? 0,
          allTargets: _optBool(json, 'allTargets'),
        ),
        'modifyPower' => ModifyPowerEffect(
          target: TargetFilter.fromJson(_reqMap(json, 'target')),
          delta: _reqInt(json, 'delta'),
          duration: ModifierDuration._of(json),
          maxTargets: _optInt(json, 'maxTargets') ?? 1,
          minTargets: _optInt(json, 'minTargets') ?? 0,
          allTargets: _optBool(json, 'allTargets'),
          per: switch (json['per']) {
            null => null,
            final per => Per.fromJson(_asMap(per, 'per')),
          },
        ),
        'setBasePower' => SetBasePowerEffect(
          target: TargetFilter.fromJson(_reqMap(json, 'target')),
          power: switch (_notBoth(json, 'sameAs', 'sameBaseAs')['sameAs'] ??
              json['sameBaseAs']) {
            null => _reqInt(json, 'power'),
            _ => 0,
          },
          sameAs: switch (json['sameAs'] ?? json['sameBaseAs']) {
            null => null,
            final filter => TargetFilter.fromJson(_asMap(filter, 'sameAs')),
          },
          ofBase: json['sameBaseAs'] != null,
          duration: ModifierDuration._of(json),
          maxTargets: _optInt(json, 'maxTargets') ?? 1,
          minTargets: _optInt(json, 'minTargets') ?? 0,
          allTargets: _optBool(json, 'allTargets'),
        ),
        'forbidPlay' => ForbidEffect(
          .play,
          filter: TargetFilter.fromJson(_reqMap(json, 'filter')),
          duration: ModifierDuration.fromName(_reqString(json, 'duration')),
          fromHand: _optBool(json, 'fromHand'),
        ),
        'forbidBlock' => ForbidEffect(
          .block,
          filter: TargetFilter.fromJson(_reqMap(json, 'filter')),
          duration: ModifierDuration.fromName(_reqString(json, 'duration')),
        ),
        'forbidEffect' => switch (Forbidden.values.asNameMap()[_reqString(
          json,
          'what',
        )]) {
          final what? when what.isOfEffects => ForbidEffect(
            what,
            duration: ModifierDuration.fromName(_reqString(json, 'duration')),
            cardTypes: {
              for (final raw in _optStringList(json, 'cardTypes'))
                CardType.fromName(raw),
            },
          ),
          _ => throw ArgumentError.value(
            json['what'],
            'what',
            'Must be "draw", "lifeToHand", or "setEnergyActive".',
          ),
        },
        'guessTopDeck' => GuessTopDeckEffect(
          owner: TargetOwner.fromName(
            _optString(json, 'owner') ?? TargetOwner.opponent.name,
          ),
          effects: [
            for (final raw in _reqList(json, 'effects'))
              EffectStep.fromJson(_asMap(raw, 'effects')),
          ],
          cost: _optInt(json, 'cost'),
        ),
        'modifyCounter' => ModifyCounterEffect(
          target: TargetFilter.fromJson(_reqMap(json, 'target')),
          delta: _optInt(json, 'delta') ?? 0,
          value: _optInt(json, 'value'),
        ),
        'alsoNamed' => AlsoNamedEffect(_optStringList(json, 'names')),
        'anyNumberInDeck' => const AnyNumberInDeckEffect(),
        'deckLimit' => DeckLimitEffect(
          TargetFilter.fromJson(_reqMap(json, 'filter')),
          without: _optBool(json, 'without'),
        ),
        'energyDeck' => EnergyDeckEffect(_reqInt(json, 'size')),
        'emptyDeck' => EmptyDeckEffect(
          EmptyDeck.fromName(_reqString(json, 'rule')),
        ),
        'faceUpLife' => FaceUpLifeEffect(
          CardDestination.fromName(_reqString(json, 'to')),
        ),
        'dealDamage' => DealDamageEffect(
          owner: _optOwner(json),
          count: _optInt(json, 'count') ?? 1,
          isCertain: _optBool(json, 'isCertain'),
        ),
        'revealHand' => RevealHandEffect(
          owner: _optOwner(json),
          count: _optInt(json, 'count'),
          filter: switch (json['filter']) {
            null => null,
            final filter => TargetFilter.fromJson(_asMap(filter, 'filter')),
          },
          effects: [
            for (final raw in _optList(json, 'effects'))
              EffectStep.fromJson(_asMap(raw, 'effects')),
          ],
        ),
        'swapBasePower' => switch (_reqList(json, 'targets')) {
          [final first, final second] => SwapBasePowerEffect(
            first: TargetFilter.fromJson(_asMap(first, 'targets')),
            second: TargetFilter.fromJson(_asMap(second, 'targets')),
            duration: ModifierDuration._of(json),
            firstId: _optString(json, 'firstId'),
          ),
          final other => throw ArgumentError.value(
            other,
            'targets',
            'Needs one filter for each of the two cards.',
          ),
        },
        'extraTurn' => const ExtraTurnEffect(),
        'winMatch' => const WinMatchEffect(),
        'atEndOfTurn' || 'atEndOfBattle' || 'atOpponentsMain' => PutOffEffect(
          at: .fromName(_reqString(json, 'kind')),
          [
            for (final raw in _reqList(json, 'effects'))
              EffectStep.fromJson(_asMap(raw, 'effects')),
          ],
        ),
        'opponentDoes' => OpponentDoesEffect([
          for (final raw in _reqList(json, 'effects'))
            EffectStep.fromJson(_asMap(raw, 'effects')),
        ]),
        'useLifeTrigger' => UseLifeTriggerEffect(
          target: TargetFilter.fromJson(_reqMap(json, 'target')),
          minTargets: _optInt(json, 'minTargets') ?? 0,
        ),
        'modifyCost' => ModifyCostEffect(
          target: TargetFilter.fromJson(_reqMap(json, 'target')),
          delta: _reqInt(json, 'delta'),
          duration: ModifierDuration._of(json),
          maxTargets: _optInt(json, 'maxTargets') ?? 1,
          minTargets: _optInt(json, 'minTargets') ?? 0,
          allTargets: _optBool(json, 'allTargets'),
          per: switch (json['per']) {
            null => null,
            final per => Per.fromJson(_asMap(per, 'per')),
          },
        ),
        'koTarget' => KoTargetEffect(
          target: TargetFilter.fromJson(_reqMap(json, 'target')),
          maxTargets: _optInt(json, 'maxTargets') ?? 1,
          minTargets: _optInt(json, 'minTargets') ?? 0,
        ),
        'bounceToHand' => BounceToHandEffect(
          target: TargetFilter.fromJson(_reqMap(json, 'target')),
          maxTargets: _optInt(json, 'maxTargets') ?? 1,
          minTargets: _optInt(json, 'minTargets') ?? 0,
        ),
        'bottomDeck' => BottomDeckEffect(
          target: TargetFilter.fromJson(_reqMap(json, 'target')),
          maxTargets: _optInt(json, 'maxTargets') ?? 1,
          minTargets: _optInt(json, 'minTargets') ?? 0,
        ),
        'restTarget' => RestTargetEffect(
          target: TargetFilter.fromJson(_reqMap(json, 'target')),
          maxTargets: _optInt(json, 'maxTargets') ?? 1,
          minTargets: _optInt(json, 'minTargets') ?? 0,
          allTargets: _optBool(json, 'allTargets'),
          orEnergy: _optBool(json, 'orEnergy'),
        ),
        'restEnergyCards' => RestEnergyCardsEffect(
          count: _reqInt(json, 'count'),
          owner: TargetOwner.fromName(_reqString(json, 'owner')),
          orMore: _optBool(json, 'orMore'),
          upTo: _optBool(json, 'upTo'),
        ),
        'setActive' => SetActiveEffect(
          target: TargetFilter.fromJson(_reqMap(json, 'target')),
          maxTargets: _optInt(json, 'maxTargets') ?? 1,
          minTargets: _optInt(json, 'minTargets') ?? 0,
          allTargets: _optBool(json, 'allTargets'),
        ),
        'addEnergy' || 'addDon' => AddEnergyEffect(
          count: _reqInt(json, 'count'),
          owner: _optOwner(json),
          active: _optBool(json, 'active'),
          upTo: _optBool(json, 'upTo'),
        ),
        'attachRestedEnergy' || 'attachRestedDon' => AttachRestedEnergyEffect(
          target: TargetFilter.fromJson(_reqMap(json, 'target')),
          count: _reqInt(json, 'count'),
          maxTargets: _optInt(json, 'maxTargets') ?? 1,
          allTargets: _optBool(json, 'allTargets'),
          upTo: _optBool(json, 'upTo'),
        ),
        'attachEnergy' => AttachEnergyEffect._read(
          json,
          minTargets: _optInt(json, 'minTargets') ?? 0,
          upTo: _optBool(json, 'upTo'),
        ),
        'redirectAttack' => RedirectAttackEffect(
          target: TargetFilter.fromJson(_reqMap(json, 'target')),
          minTargets: _optInt(json, 'minTargets') ?? 0,
        ),
        'activateEvent' => ActivateEventEffect(
          target: TargetFilter.fromJson(_reqMap(json, 'target')),
          minTargets: _optInt(json, 'minTargets') ?? 0,
        ),
        'searchDeck' || 'searchTopDeck' => SearchTopDeckEffect(
          lookCount: json['kind'] == 'searchDeck'
              ? null
              : _reqInt(json, 'lookCount'),
          filter: TargetFilter.fromJson(_reqMap(json, 'filter')),
          maxPicks: _optInt(json, 'maxPicks') ?? 1,
          play: json['to'] == 'play',
          to: switch (_optString(json, 'to')) {
            null || 'play' => .hand,
            final to => CardDestination.fromName(to),
          },
          faceUp: _optBool(json, 'faceUp'),
          rest: CardDestination.fromName(
            _optString(json, 'rest') ?? CardDestination.deckBottom.name,
          ),
          rested: _optBool(json, 'rested'),
          reveal: _optBool(json, 'reveal'),
          orTrash: _optBool(json, 'orTrash'),
        ),
        'revealTopLife' => RevealTopDeckEffect(
          life: true,
          filter: TargetFilter.fromJson(_reqMap(json, 'filter')),
          effects: [
            for (final raw in _reqList(json, 'effects'))
              EffectStep.fromJson(_asMap(raw, 'effects')),
          ],
        ),
        'revealTopDeck' => RevealTopDeckEffect(
          filter: TargetFilter.fromJson(_reqMap(json, 'filter')),
          effects: [
            for (final raw in _optList(json, 'effects'))
              EffectStep.fromJson(_asMap(raw, 'effects')),
          ],
          to: switch (_optString(json, 'to')) {
            final to? => CardDestination.fromName(to),
            null => null,
          },
        ),
        'arrangeTopDeck' => ArrangeCardsEffect(
          count: _reqInt(json, 'count'),
          atBottom: _optBool(json, 'atBottom'),
          owner: _optOwner(json),
          staysOnTop: switch (_optString(json, 'to')) {
            null => false,
            'deckTop' => true,
            final to => throw ArgumentError.value(
              to,
              'to',
              'Can only be "deckTop".',
            ),
          },
        ),
        'arrangeTopLife' => ArrangeCardsEffect(
          count: _reqInt(json, 'count'),
          life: true,
          owner: _optOwner(json),
        ),
        'arrangeLife' => ArrangeCardsEffect(
          life: true,
          owner: _optOwner(json),
          firstToDeck: _optBool(json, 'firstToDeck'),
        ),
        'trashFaceUpLife' => const TrashFaceUpLifeEffect(),
        'revealFromHand' => RevealFromHandEffect(
          target: TargetFilter.fromJson(_reqMap(json, 'target')),
          maxTargets: _optInt(json, 'maxTargets') ?? 1,
          minTargets: _optInt(json, 'minTargets') ?? 0,
        ),
        'returnEnergy' => ReturnEnergyEffect(
          _optIntWith(json, 'amount', other: 'downTo') ?? 0,
          downToOpponent: switch (_optString(json, 'downTo')) {
            null => false,
            'opponent' => true,
            final other => throw ArgumentError.value(
              other,
              'downTo',
              'Can only be "opponent".',
            ),
          },
          owner: _optOwner(json),
          activeOnly: _optBool(json, 'activeOnly'),
          orMore: _optBool(json, 'orMore'),
        ),
        'detachEnergy' => ReturnEnergyEffect(
          _reqInt(json, 'amount'),
          detaches: true,
        ),
        'trashTopLife' => TrashTopLifeEffect(
          targetOwner: TargetOwner.fromName(_reqString(json, 'targetOwner')),
          count: _reqInt(json, 'count'),
          upTo: _optBool(json, 'upTo'),
        ),
        'trashLifeDownTo' || 'discardDownTo' => TrashDownToEffect(
          _reqInt(json, 'count'),
          life: json['kind'] == 'trashLifeDownTo',
          owner: _optOwner(json),
        ),
        'recoverLife' => RecoverLifeFromDeckEffect(
          _reqInt(json, 'count'),
          upTo: _optBool(json, 'upTo'),
        ),
        'koAll' => KoAllEffect(
          target: TargetFilter.fromJson(_reqMap(json, 'target')),
        ),
        'grantKeyword' => GrantKeywordEffect(
          target: TargetFilter.fromJson(_reqMap(json, 'target')),
          keyword: CardKeyword.fromName(_reqString(json, 'keyword')),
          duration: ModifierDuration._of(json),
          maxTargets: _optInt(json, 'maxTargets') ?? 1,
          minTargets: _optInt(json, 'minTargets') ?? 0,
          allTargets: _optBool(json, 'allTargets'),
          against: switch (json['against']) {
            null => null,
            final filter => TargetFilter.fromJson(_asMap(filter, 'against')),
          },
          attribute: switch (_optString(json, 'attribute')) {
            final String attribute => CardAttribute.fromName(attribute),
            null => null,
          },
          count: _optInt(json, 'count'),
          ability: switch (json['ability']) {
            null => null,
            final ability => CardAbility.fromJson(_asMap(ability, 'ability')),
          },
          orEnergy: _optBool(json, 'orEnergy'),
        ),
        'returnFromTrash' => ReturnFromTrashEffect(
          target: TargetFilter.fromJson(_reqMap(json, 'target')),
          maxTargets: _optInt(json, 'maxTargets') ?? 1,
          minTargets: _optInt(json, 'minTargets') ?? 0,
        ),
        'playFromTrash' => PlayFromTrashEffect(
          maxCost: _reqInt(json, 'maxCost'),
          requiredTrait: _optString(json, 'requiredTrait'),
          requiredColor: switch (_optString(json, 'requiredColor')) {
            final String color => CardColor.fromName(color),
            null => null,
          },
        ),
        'drawThenTrash' => DrawThenTrashEffect(
          drawCount: _reqInt(json, 'drawCount'),
          trashCount: _reqInt(json, 'trashCount'),
          per: _optPer(json),
        ),
        'moveCards' => MoveCardsEffect(
          target: TargetFilter.fromJson(_reqMap(json, 'target')),
          to: CardDestination.fromName(_reqString(json, 'to')),
          maxTargets: _optInt(json, 'maxTargets') ?? 1,
          minTargets: _optInt(json, 'minTargets') ?? 0,
          allTargets: _optBool(json, 'allTargets'),
          faceUp: _optBool(json, 'faceUp'),
          orBottom: _optBool(json, 'orBottom'),
          fromBottom: _optBool(json, 'fromBottom'),
          byChance: _byChance(json),
          byOpponent: !_byChance(json) && _optChooser(json),
          chosenId: _optString(json, 'chosenId'),
        ),
        'turnLife' => TurnLifeEffect(
          all: _optBool(json, 'all'),
          count: _optInt(json, 'count') ?? 1,
          faceUp: _reqBool(json, 'faceUp'),
          orBottom: _optBool(json, 'orBottom'),
          fromBottom: _optBool(json, 'fromBottom'),
        ),
        'chooseOne' => ChooseOneEffect(
          options: [
            for (final raw in _reqList(json, 'options'))
              EffectOption.fromJson(_asMap(raw, 'options')),
          ],
          byOpponent: _optChooser(json),
        ),
        'mayDo' => MayDoEffect(
          effects: [
            for (final raw in _reqList(json, 'effects'))
              EffectStep.fromJson(_asMap(raw, 'effects')),
          ],
          ifDone: [
            for (final raw in _optList(json, 'ifDone'))
              EffectStep.fromJson(_asMap(raw, 'ifDone')),
          ],
          otherwise: [
            for (final raw in _optList(json, 'otherwise'))
              EffectStep.fromJson(_asMap(raw, 'otherwise')),
          ],
          byOpponent: _optChooser(json),
        ),
        'playCard' => PlayCardEffect(
          target: TargetFilter.fromJson(_reqMap(json, 'target')),
          rested: _optBool(json, 'rested'),
          maxTargets: _optInt(json, 'maxTargets') ?? 1,
          minTargets: _optInt(json, 'minTargets') ?? 0,
          chosenId: _optString(json, 'chosenId'),
          then: [
            for (final raw in _optList(json, 'then'))
              EffectStep.fromJson(_asMap(raw, 'then')),
          ],
        ),
        'withTarget' => WithTargetEffect(
          target: TargetFilter.fromJson(_reqMap(json, 'target')),
          maxTargets: _optInt(json, 'maxTargets') ?? 1,
          minTargets: _optInt(json, 'minTargets') ?? 0,
          allTargets: _optBool(json, 'allTargets'),
          effects: [
            for (final raw in _reqList(json, 'effects'))
              EffectStep.fromJson(_asMap(raw, 'effects')),
          ],
        ),
        'payOrMore' => PayOrMoreEffect(switch (AbilityCost.fromJson(
          _reqMap(json, 'cost'),
        )) {
          final CardsCost cost => cost,
          _ => throw ArgumentError.value(json, 'cost', 'Must be of cards.'),
        }, maxTargets: _reqInt(json, 'maxTargets')),
        'setEnergyActive' => SetEnergyActiveEffect(
          _reqInt(json, 'count'),
          upTo: _optBool(json, 'upTo'),
        ),
        'conditional' => ConditionalEffect(
          conditions: [
            for (final raw in _reqList(json, 'conditions'))
              AbilityCondition.fromJson(_asMap(raw, 'conditions')),
          ],
          effects: [
            for (final raw in _reqList(json, 'effects'))
              EffectStep.fromJson(_asMap(raw, 'effects')),
          ],
          otherwise: [
            for (final raw in _optList(json, 'otherwise'))
              EffectStep.fromJson(_asMap(raw, 'otherwise')),
          ],
        ),
        'useAbility' => UseAbilityEffect(
          AbilityTrigger.fromName(_reqString(json, 'trigger')),
        ),
        final other => throw ArgumentError.value(
          other,
          'kind',
          'Unknown EffectStep kind.',
        ),
      };

  /// Encodes this effect step to JSON.
  Map<String, Object?> toJson();
}

/// An effect on cards that match [target].
///
/// The player chooses from [minTargets] to [maxTargets] of them, or fewer if
/// there are not enough. With [allTargets], it reaches every one.
@immutable
sealed class TargetedEffect extends EffectStep {
  const TargetedEffect();

  TargetFilter get target;
  int get maxTargets;
  int get minTargets;
  bool get allTargets => false;

  Map<String, Object?> get _reach => {
    'maxTargets': maxTargets,
    if (minTargets > 0) 'minTargets': minTargets,
    if (allTargets) 'allTargets': true,
  };
}

/// An effect that does something [count] times or to [count] things.
///
/// With [upTo], the player says how many when it is reached, from none to
/// [count] or what there is. Without it, it does as much as it can.
@immutable
sealed class CountedEffect extends EffectStep {
  const CountedEffect();

  int get count;
  bool get upTo;

  /// This effect once the player has chosen [count].
  CountedEffect exactly(int count);
}

/// Where [MoveCardsEffect] puts cards. Each goes to its owner's zone.
enum CardDestination {
  hand,
  trash,
  deckTop,
  deckBottom,
  lifeTop,
  lifeBottom,

  /// The player who moves the card chooses one of the two ends for each.
  lifeTopOrBottom,
  deckTopOrBottom,

  /// Anywhere in the deck, which is shuffled then.
  deckShuffled;

  /// The two ends to choose from, or `null` if there is no choice.
  (CardDestination, CardDestination)? get ends => switch (this) {
    .lifeTopOrBottom => const (.lifeTop, .lifeBottom),
    .deckTopOrBottom => const (.deckTop, .deckBottom),
    _ => null,
  };

  /// Whether cards end among the Life cards.
  bool get isLife =>
      this == .lifeTop || this == .lifeBottom || this == .lifeTopOrBottom;

  /// Parses a [CardDestination] from its wire [name].
  static CardDestination fromName(String name) =>
      values.asNameMap()[name] ??
      (throw ArgumentError.value(name, 'to', 'Unknown CardDestination.'));
}

/// Moves cards that match [target] to another zone. Not a K.O.
@immutable
final class const MoveCardsEffect({
  @override required final TargetFilter target,
  required final CardDestination to,
  @override final int maxTargets = 1,
  @override final int minTargets = 0,
  @override final bool allTargets = false,

  /// Whether both players see the cards among the Life cards.
  final bool faceUp = false,

  /// For cards on a pile (see [fromPile]): whether the player may take them
  /// from the bottom instead of the top.
  final bool orBottom = false,

  /// Whether the opponent of the controller chooses the cards.
  final bool byOpponent = false,

  /// Whether nobody chooses: it takes [maxTargets] cards at random.
  final bool byChance = false,

  /// The one card to move, once it is chosen but not where it goes.
  final String? chosenId,

  /// Set by the engine once the bottom of a pile is chosen.
  final bool fromBottom = false,
}) extends TargetedEffect {
  /// Whether it takes the next cards of a pile that nobody looks at. Then
  /// [target] can only say whose pile it is.
  bool get fromPile => target.zone == .life || target.zone == .deckTop;

  /// This step for each of [ids], which are chosen.
  List<MoveCardsEffect> eachOf(List<String> ids) => [
    for (final id in ids) _with(chosenId: id),
  ];

  /// This step with a place for the cards.
  MoveCardsEffect placedAt(CardDestination to) => _with(to: to);

  /// This step once the player has said yes to it.
  MoveCardsEffect get agreed => _with(minTargets: maxTargets);

  /// This step from one end of its pile, without any choice left.
  MoveCardsEffect takenFrom({required bool bottom}) =>
      _with(fromBottom: bottom, minTargets: maxTargets, orBottom: false);

  MoveCardsEffect _with({
    CardDestination? to,
    int? minTargets,
    bool? orBottom,
    String? chosenId,
    bool? fromBottom,
  }) => MoveCardsEffect(
    target: target,
    to: to ?? this.to,
    maxTargets: maxTargets,
    minTargets: minTargets ?? this.minTargets,
    allTargets: allTargets,
    faceUp: faceUp,
    orBottom: orBottom ?? this.orBottom,
    byOpponent: byOpponent,
    byChance: byChance,
    chosenId: chosenId ?? this.chosenId,
    fromBottom: fromBottom ?? this.fromBottom,
  );

  @override
  Map<String, Object?> toJson() => {
    'kind': 'moveCards',
    'target': target.toJson(),
    'to': to.name,
    ..._reach,
    if (faceUp) 'faceUp': true,
    if (orBottom) 'orBottom': true,
    if (byOpponent) 'chosenBy': 'opponent',
    if (byChance) 'chosenBy': 'chance',
    if (fromBottom) 'fromBottom': true,
    if (chosenId != null) 'chosenId': chosenId,
  };
}

/// Turns the controller's top [count] Life cards, or [all] of them.
@immutable
final class const TurnLifeEffect({
  required final bool faceUp,
  final int count = 1,
  final bool all = false,

  /// Whether the player may turn those at the bottom instead.
  final bool orBottom = false,

  /// Set by the engine once the bottom is chosen.
  final bool fromBottom = false,
}) extends EffectStep {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'turnLife',
    if (all) 'all': true else 'count': count,
    'faceUp': faceUp,
    if (orBottom) 'orBottom': true,
    if (fromBottom) 'fromBottom': true,
  };
}

/// One of the choices of a [ChooseOneEffect].
@immutable
class const EffectOption({
  required final String label,
  required final List<EffectStep> effects,
}) {
  /// Decodes an [EffectOption] from JSON.
  factory EffectOption.fromJson(Map<String, Object?> json) => EffectOption(
    label: _reqString(json, 'label'),
    effects: [
      for (final raw in _reqList(json, 'effects'))
        EffectStep.fromJson(_asMap(raw, 'effects')),
    ],
  );

  /// Encodes this option to JSON.
  Map<String, Object?> toJson() => {
    'label': label,
    'effects': [for (final e in effects) e.toJson()],
  };
}

/// A player picks one of [options], and the controller does its effects.
@immutable
final class const ChooseOneEffect({
  required final List<EffectOption> options,

  /// Whether the opponent of the controller picks.
  final bool byOpponent = false,
}) extends EffectStep {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'chooseOne',
    'options': [for (final option in options) option.toJson()],
    if (byOpponent) 'chosenBy': 'opponent',
  };
}

/// Asks the controller whether to do [effects]. If they do, [ifDone] follows.
///
/// With [ifDone] or [otherwise], they are only asked if all of [effects] can be
/// done.
@immutable
final class const MayDoEffect({
  required final List<EffectStep> effects,
  final List<EffectStep> ifDone = const [],

  /// What follows if [effects] are not done.
  final List<EffectStep> otherwise = const [],

  /// Whether the opponent of the controller decides. The controller still does
  /// the effects, so who is meant by "self" stays the same.
  final bool byOpponent = false,
}) extends EffectStep {
  /// Whether it matters if all of [effects] can be done.
  bool get isStrict => ifDone.isNotEmpty || otherwise.isNotEmpty;

  @override
  Map<String, Object?> toJson() => {
    'kind': 'mayDo',
    'effects': [for (final e in effects) e.toJson()],
    if (ifDone.isNotEmpty) 'ifDone': [for (final e in ifDone) e.toJson()],
    if (otherwise.isNotEmpty)
      'otherwise': [for (final e in otherwise) e.toJson()],
    if (byOpponent) 'chosenBy': 'opponent',
  };
}

/// Plays cards that match [target] from hand or trash without paying for them.
@immutable
final class const PlayCardEffect({
  @override required final TargetFilter target,
  final bool rested = false,
  @override final int maxTargets = 1,
  @override final int minTargets = 0,

  /// Set by the engine once the card is chosen. The player may still have to
  /// choose which of their Characters makes room for it.
  final String? chosenId,

  /// What happens to each card once it is in play: filters in it can say
  /// [TargetFilter.chosen].
  final List<EffectStep> then = const [],
}) extends TargetedEffect {
  /// This effect, one time for each of the cards that were chosen.
  List<EffectStep> eachOf(
    List<String> ids, {
    required List<EffectStep> Function(List<EffectStep> steps, List<String> ids)
    bind,
  }) => [
    for (final id in ids) ...[
      PlayCardEffect(target: target, rested: rested, chosenId: id),
      ...bind(then, [id]),
    ],
  ];

  @override
  Map<String, Object?> toJson() => {
    'kind': 'playCard',
    'target': target.toJson(),
    if (rested) 'rested': true,
    ..._reach,
    if (chosenId != null) 'chosenId': chosenId,
    if (then.isNotEmpty) 'then': [for (final e in then) e.toJson()],
  };
}

/// Lets the player choose cards once, and does all [effects] with them: their
/// filters can say [TargetFilter.chosen].
@immutable
final class const WithTargetEffect({
  @override required final TargetFilter target,
  required final List<EffectStep> effects,
  @override final int maxTargets = 1,
  @override final int minTargets = 0,
  @override final bool allTargets = false,
}) extends TargetedEffect {
  /// About the same, as effects that each have their own target.
  List<EffectStep> get unfolded => [
    for (final step in effects)
      _rewritten(
        step,
        (json) => json['chosen'] == true ? target.toJson() : json,
        isInner: _choosesAgain,
      ),
  ];

  @override
  Map<String, Object?> toJson() => {
    'kind': 'withTarget',
    'target': target.toJson(),
    ..._reach,
    'effects': [for (final e in effects) e.toJson()],
  };
}

/// Lets the player choose with how many cards to pay [cost]. Made by the
/// engine.
@immutable
final class const PayOrMoreEffect(
  final CardsCost cost, {
  @override required final int maxTargets,
}) extends TargetedEffect {
  @override
  TargetFilter get target => cost.target;
  @override
  int get minTargets => cost.count;

  @override
  Map<String, Object?> toJson() => {
    'kind': 'payOrMore',
    'cost': cost.toJson(),
    'maxTargets': maxTargets,
  };
}

/// What is wrong with [json], an ability, in what it says about cards that
/// were chosen or paid before.
String? bindingProblem(Map<String, Object?> json) {
  final paying = [
    for (final cost in (json['costs'] as List<Object?>?) ?? const [])
      if ((cost! as Map<String, Object?>)['orMore'] == true)
        (cost as Map<String, Object?>)['kind'],
  ];
  final counts = _mentions(json, .paid);
  if (paying.length > 1 ||
      counts && (paying.isEmpty || paying.single == 'returnEnergy')) {
    return 'needs one cost with "orMore" that "paid" can count, and no other.';
  }
  final costs = [
    for (final cost in (json['costs'] as List<Object?>?) ?? const [])
      cost! as Map<String, Object?>,
  ];
  if (_mentionsPaidCards(costs) ||
      _mentionsPaidCards(json['conditions']) ||
      _mentionsPaidCards(json['effects']) && !_hasOneCostOfCards(costs)) {
    return 'can say "paid" and "namedAsPaid" only in its effects, and needs '
        'one cost of cards for that, which is also what "per" counts.';
  }
  if (_countsMovedTooEarly(json)) {
    return 'has no step before that could have "moved" cards.';
  }
  for (final (zone, kind) in const [
    ('life', 'revealTopLife'),
    ('deckTop', 'revealTopDeck'),
  ]) {
    if (_playsUnseen(json, zone, kind)) {
      return 'can play a card from "$zone" only right within "$kind", '
          'with "chosen".';
    }
  }
  return mentionsChosen(json)
      ? 'says "chosen" outside of "withTarget", "then", "revealTopLife", and '
            '"revealTopDeck".'
      : null;
}

/// Whether the player pays one of [costs] with cards, and chooses neither
/// cards nor how much for any other one: the engine binds the effects to the
/// first such choice.
bool _hasOneCostOfCards(List<Map<String, Object?>> costs) {
  final chosen = costs
      .where(
        (c) => _paysWithCards(c) || _choosesCards(c) || c['orMore'] == true,
      )
      .toList();
  return chosen.length == 1 && _paysWithCards(chosen.single);
}

/// Whether the player chooses cards for [cost] with which nothing is paid that
/// an effect could be about.
bool _choosesCards(Map<String, Object?> cost) =>
    cost['kind'] == 'modifyPower' || cost['orEnergy'] == true;

bool _paysWithCards(Map<String, Object?> cost) =>
    const {
      'trashFromHand', 'revealFromHand', 'moveCards', 'restCards', 'koCards', //
    }.contains(cost['kind']) &&
    cost['orEnergy'] != true &&
    switch (cost['target']) {
      {'zone': 'life' || 'deckTop'} => false,
      _ => true,
    };

/// Whether [json] has a filter with [TargetFilter.paid] or
/// [TargetFilter.namedAsPaid].
bool _mentionsPaidCards(Object? json) => switch (json) {
  final Map<String, Object?> map =>
    map['paid'] == true ||
        map['namedAsPaid'] == true ||
        map.values.any(_mentionsPaidCards),
  final List<Object?> list => list.any(_mentionsPaidCards),
  _ => false,
};

/// Whether [steps] are about the cards with which a cost was paid.
bool areAboutPaidCards(List<EffectStep> steps) =>
    steps.any((step) => _mentionsPaidCards(step.toJson()));

/// Whether [ability] asks for what was moved before anything can have been.
bool _countsMovedTooEarly(Map<String, Object?> ability) {
  var hasMoved = false;
  var damages = 0;
  bool isEarly(Object? json) {
    if (json is List<Object?>) {
      return json.any(isEarly);
    }
    if (json is! Map<String, Object?>) {
      return false;
    }
    // What comes at the end of the turn is a new ability.
    final isLater = LaterMoment.values.any((at) => at.name == json['kind']);
    // So is what the opponent does, and what follows that.
    final isOfOther = json['kind'] == 'opponentDoes';
    final before = hasMoved && isLater;
    final damagesBefore = damages;
    hasMoved &= !before && !isOfOther;
    if (json['of'] == Known.moved.name && !hasMoved ||
        json.values.any(isEarly)) {
      return true;
    }
    // The answer to a life trigger comes before what follows damage, also if
    // only one of several ways leads there.
    final isForked =
        json['kind'] == 'chooseOne' || json.containsKey('otherwise');
    damages += json['kind'] == 'dealDamage' ? 1 : 0;
    hasMoved =
        json['kind'] != 'dealDamage' &&
        !isOfOther &&
        !(isForked && damages > damagesBefore) &&
        (hasMoved || before);
    hasMoved |= const {
      'koTarget', 'koAll', 'bounceToHand', 'bottomDeck', 'moveCards', //
      'returnFromTrash', 'draw', 'drawThenTrash', 'trashTopLife',
      'trashLifeDownTo', 'discardDownTo',
    }.contains(json['kind']);
    return false;
  }

  return isEarly(ability['effects']) ||
      _mentions(ability['costs'], .moved) ||
      _mentions(ability['conditions'], .moved);
}

/// Whether [json] plays a card of the pile [zone] other than the one that a
/// step of [kind] shows.
bool _playsUnseen(
  Object? json,
  String zone,
  String kind, {
  bool isShown = false,
}) => switch (json) {
  final Map<String, Object?> map =>
    map['kind'] == 'playCard' &&
            (map['target'] as Map<String, Object?>?)?['zone'] == zone &&
            !isShown ||
        map.entries.any(
          (e) => _playsUnseen(
            e.value,
            zone,
            kind,
            isShown: _choosesAgain(map, e.key) ? map['kind'] == kind : isShown,
          ),
        ),
  final List<Object?> list => list.any(
    (item) => _playsUnseen(item, zone, kind, isShown: isShown),
  ),
  _ => false,
};

/// What is wrong with [json], an ability, in what it says about cards that fit
/// together. See [TargetFilter.isAboutAll].
String? togetherProblem(Map<String, Object?> json) =>
    _isAboutAllElsewhere(json, isOneChoice: json['trigger'] != 'continuous')
    ? 'can only say "differentNames", "maxTotalCost", or "maxTotalPower" of '
          'the cards that one choice of an effect takes, with "minTargets" 0 '
          'or 1. "matching" and "per" can count "differentNames", and a search '
          'that plays its cards can ask for them.'
    : null;

const _together = ['differentNames', 'maxTotalCost', 'maxTotalPower'];

bool _isAboutAllElsewhere(Object? json, {required bool isOneChoice}) {
  bool elsewhere(Object? value) =>
      _isAboutAllElsewhere(value, isOneChoice: isOneChoice);
  bool within(Object? filter) =>
      (filter! as Map<String, Object?>).values.any(elsewhere);
  return switch (json) {
    {'kind': 'matching', 'filter': final Map<String, Object?> filter} =>
      _together.skip(1).any(filter.containsKey) || within(filter),
    {'per': {'filter': final Map<String, Object?> filter}}
        when filter.containsKey('differentNames') =>
      _together.skip(1).any(filter.containsKey) ||
          within(filter) ||
          json.entries.any((e) => e.key != 'per' && elsewhere(e.value)),
    {
      'kind': 'searchDeck' || 'searchTopDeck',
      'to': 'play',
      'filter': final Map<String, Object?> filter,
    }
        when filter.containsKey('differentNames') =>
      _together.skip(1).any(filter.containsKey) ||
          within(filter) ||
          json.entries.any((e) => e.key != 'filter' && elsewhere(e.value)),
    {'kind': final String kind, 'target': final Object target}
        when isOneChoice &&
            json['duration'] != 'continuous' &&
            const {
              'koTarget', 'bounceToHand', 'bottomDeck', 'moveCards', //
              'playCard', 'restTarget', 'setActive', 'modifyPower',
              'modifyCost', 'grantKeyword', 'withTarget',
            }.contains(kind) &&
            json['allTargets'] != true &&
            json['orEnergy'] != true &&
            json['chosenBy'] == null &&
            (json['minTargets'] as int? ?? 0) <= 1 =>
      within(target) ||
          json.entries.any((e) => e.key != 'target' && elsewhere(e.value)),
    final Map<String, Object?> map =>
      _together.any(map.containsKey) ||
          map.entries.any(
            (e) => _isAboutAllElsewhere(
              e.value,
              isOneChoice: isOneChoice && e.key != 'costs',
            ),
          ),
    final List<Object?> list => list.any(elsewhere),
    _ => false,
  };
}

/// Whether [json], a step, has a filter with [TargetFilter.chosen].
bool mentionsChosen(Object? json) => switch (json) {
  final Map<String, Object?> map =>
    map['chosen'] == true ||
        map['notChosen'] == true ||
        map['otherColorThanChosen'] == true ||
        map['of'] == Known.chosenCost.name ||
        map.entries.any(
          (e) => !_choosesAgain(map, e.key) && mentionsChosen(e.value),
        ),
  final List<Object?> list => list.any(mentionsChosen),
  _ => false,
};

/// [steps] with the cards [ids] wherever a filter says [TargetFilter.chosen] or
/// the opposite, and what they [cost] together or which [colors] they have where
/// that counts.
List<EffectStep> withChosen(
  List<EffectStep> steps,
  List<String> ids, {
  required int cost,
  required Set<CardColor> colors,
}) {
  if (ids.isEmpty) {
    return const [];
  }
  Map<String, Object?> bound(Map<String, Object?> json) => {
    for (final MapEntry(:key, :value) in json.entries)
      if (value != true)
        key: value
      else
        ...switch (key) {
          'chosen' => {'chosenIds': ids},
          'notChosen' => {'excludedIds': ids},
          'otherColorThanChosen' => {
            'withoutColors': [for (final color in colors) color.name],
          },
          _ => {key: value},
        },
  };
  return [
    for (final step in steps)
      _rewritten(
        step,
        (json) => json['of'] == Known.chosenCost.name
            ? _times(json, cost)
            : bound(json),
        isInner: _choosesAgain,
      ),
  ];
}

/// [steps] without the card [id], which is no longer the one that was chosen.
List<EffectStep> withoutChosen(List<EffectStep> steps, String id) => [
  for (final step in steps)
    if (_hasChosen(step.toJson(), id))
      _rewritten(
        step,
        (json) => switch (json['chosenIds']) {
          final List<Object?> ids => {
            ...json,
            'chosenIds': [
              for (final other in ids)
                if (other != id) other,
            ],
          },
          _ => json,
        },
      )
    else
      step,
];

bool _hasChosen(Object? json, String id) => switch (json) {
  final Map<String, Object?> map =>
    ((map['chosenIds'] as List<Object?>?)?.contains(id) ?? false) ||
        map.values.any((value) => _hasChosen(value, id)),
  final List<Object?> list => list.any((item) => _hasChosen(item, id)),
  _ => false,
};

/// [steps] once a cost was paid with [count] cards: those with [ids] and
/// [names], if they are cards at all.
List<EffectStep> withPaid(
  List<EffectStep> steps,
  int count, {
  List<String> ids = const [],
  Iterable<String> names = const [],
}) => [
  for (final step in steps)
    // The engine's own steps have parts that are not in their JSON.
    if (_mentions(step.toJson(), .paid) || _mentionsPaidCards(step.toJson()))
      _rewritten(
        step,
        (json) => json['of'] == Known.paid.name
            ? _times(json, count)
            : {
                for (final MapEntry(:key, :value) in json.entries)
                  if (key == 'paid' && value == true)
                    'chosenIds': ids
                  else if (key == 'namedAsPaid' && value == true)
                    // Without names, any name would fit.
                    ...names.isEmpty
                        ? {'chosenIds': const <String>[]}
                        : {'names': names.toList()}
                  else
                    key: value,
              },
      )
    else
      step,
];

/// [per], the JSON of a [Per], once it is known that there are [count].
Map<String, Object?> _times(Map<String, Object?> per, int count) => {
  'times': count ~/ ((per['every'] as int?) ?? 1),
};

bool _mentions(Object? json, Known known) => switch (json) {
  final Map<String, Object?> map =>
    map['of'] == known.name ||
        map.values.any((value) => _mentions(value, known)),
  final List<Object?> list => list.any((item) => _mentions(item, known)),
  _ => false,
};

/// Whether [json], an ability, has a filter with [TargetFilter.triggerCard].
bool mentionsTriggerCard(Object? json) => switch (json) {
  final Map<String, Object?> map =>
    map['triggerCard'] == true || map.values.any(mentionsTriggerCard),
  final List<Object?> list => list.any(mentionsTriggerCard),
  _ => false,
};

/// Whether what is under [key] of a step is about other cards than the step.
bool _choosesAgain(Map<String, Object?> step, String key) =>
    const {
          'withTarget', 'revealTopLife', 'revealTopDeck', //
        }.contains(step['kind']) &&
        key == 'effects' ||
    step['kind'] == 'playCard' && key == 'then';

EffectStep _rewritten(
  EffectStep step,
  Map<String, Object?> Function(Map<String, Object?> json) change, {
  bool Function(Map<String, Object?> step, String key)? isInner,
}) => switch (_bound(step.toJson(), change, isInner: isInner)) {
  final Map<String, Object?> json => EffectStep.fromJson(json),
  _ => step,
};

/// [json] with [change] made to every object in it.
Object? _bound(
  Object? json,
  Map<String, Object?> Function(Map<String, Object?> json) change, {
  bool Function(Map<String, Object?> step, String key)? isInner,
}) => switch (json) {
  final Map<String, Object?> map => change({
    for (final MapEntry(:key, :value) in map.entries)
      key: isInner?.call(map, key) ?? false
          ? value
          : _bound(value, change, isInner: isInner),
  }),
  final List<Object?> list => [
    for (final item in list) _bound(item, change, isInner: isInner),
  ],
  _ => json,
};

/// Turns [count] rested Energy active.
@immutable
final class const SetEnergyActiveEffect(
  @override final int count, {
  @override final bool upTo = false,
}) extends CountedEffect {
  @override
  SetEnergyActiveEffect exactly(int count) => SetEnergyActiveEffect(count);

  @override
  Map<String, Object?> toJson() => {
    'kind': 'setEnergyActive',
    'count': count,
    if (upTo) 'upTo': true,
  };
}

/// Does [effects] if all [conditions] hold at that point, and [otherwise] if
/// not.
@immutable
final class const ConditionalEffect({
  required final List<AbilityCondition> conditions,
  required final List<EffectStep> effects,
  final List<EffectStep> otherwise = const [],
}) extends EffectStep {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'conditional',
    'conditions': [for (final c in conditions) c.toJson()],
    'effects': [for (final e in effects) e.toJson()],
    if (otherwise.isNotEmpty)
      'otherwise': [for (final e in otherwise) e.toJson()],
  };
}

/// Uses the abilities with [trigger] of the same card once this one is done,
/// such as the main effect of an Event whose life trigger says so.
@immutable
final class const UseAbilityEffect(final AbilityTrigger trigger)
    extends EffectStep {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'useAbility',
    'trigger': trigger.name,
  };
}

/// Draws [count] cards from the controller's deck.
@immutable
final class const DrawCardsEffect(
  @override final int count, {

  /// Draws that many for each card that the ability reacts to.
  final bool perTriggerCard = false,

  /// Draws until there are that many cards in hand, whatever [count] says.
  final int? upToHand,

  /// Who draws.
  final TargetOwner owner = .self,

  /// How often [count] counts, if not once.
  final Per? per,
  @override final bool upTo = false,
}) extends CountedEffect {
  @override
  DrawCardsEffect exactly(int count) => DrawCardsEffect(count, owner: owner);

  /// This effect with [times] times [count].
  DrawCardsEffect counted(int times) =>
      DrawCardsEffect(count * times, owner: owner);

  /// How many cards that are for someone with [hand] cards.
  int countWith(int hand) => switch (upToHand) {
    final wanted? => max(0, wanted - hand),
    null => count,
  };

  @override
  Map<String, Object?> toJson() => {
    'kind': 'draw',
    if (upToHand == null) 'count': count,
    if (perTriggerCard) 'perTriggerCard': true,
    if (upToHand != null) 'upToHand': upToHand,
    if (owner != .self) 'owner': owner.name,
    'per': ?per?.toJson(),
    if (upTo) 'upTo': true,
  };
}

/// How often an amount counts: once for every [every] of something.
@immutable
class const Per({
  /// What is counted, unless there is a [filter].
  final Countable? of,

  /// Whose, for [of].
  final TargetOwner owner = .self,

  /// Counts the cards that match.
  final TargetFilter? filter,
  final int every = 1,

  /// What is counted if only the engine knows it, while the ability goes on.
  final Known? known,

  /// How often, once that is known.
  final int? times,
}) {
  /// Decodes a [Per] from JSON.
  factory Per.fromJson(Map<String, Object?> json) {
    if (_optInt(json, 'times') case final times?) {
      return Per(times: times);
    }
    if (Known.values.asNameMap()[json['of']] case final known?) {
      if (json['filter'] != null || json['owner'] != null) {
        throw ArgumentError.value(json, 'per', 'Only takes "every" as well.');
      }
      return Per(known: known, every: _optInt(json, 'every') ?? 1);
    }
    final of = switch (_optString(json, 'of')) {
      final of? => Countable.fromName(of),
      null => null,
    };
    final filter = switch (json['filter']) {
      null => null,
      final filter => TargetFilter.fromJson(_asMap(filter, 'filter')),
    };
    if ((of == null) == (filter == null) ||
        filter != null && json['owner'] != null) {
      throw ArgumentError.value(
        json,
        'per',
        'Needs "of", with an "owner"?, or a "filter".',
      );
    }
    return Per(
      of: of,
      owner: _optOwner(json),
      filter: filter,
      every: _optInt(json, 'every') ?? 1,
    );
  }

  /// Encodes this to JSON.
  Map<String, Object?> toJson() => {
    if (of != null) 'of': of!.name,
    'of': ?known?.name,
    if (times != null) 'times': times,
    if (owner != .self) 'owner': owner.name,
    if (filter != null) 'filter': filter!.toJson(),
    if (every != 1) 'every': every,
  };
}

/// Numbers that come up while an ability goes on.
enum Known {
  /// With how many cards its cost with `orMore` was paid.
  paid,

  /// What the cards cost that [TargetFilter.chosen] is about.
  chosenCost,

  /// How many cards the step before has moved, K.O.'d, or drawn.
  moved,

  /// How much Energy is attached to the card that an effect changes. Each card
  /// has its own number.
  attachedToTarget,
}

/// Gives up to [maxTargets] cards matching [target] another printed power.
/// If several do that to a card, the highest one counts.
@immutable
final class const SetBasePowerEffect({
  @override required final TargetFilter target,
  required final int power,
  required final ModifierDuration duration,
  @override final int maxTargets = 1,
  @override final int minTargets = 0,
  @override final bool allTargets = false,

  /// If there is one, [power] is what the card that fits has at that moment,
  /// or the strongest of those that fit.
  final TargetFilter? sameAs,

  /// Whether that is its base power, before anything adds to it.
  final bool ofBase = false,
}) extends TargetedEffect {
  /// This effect with that [power].
  SetBasePowerEffect at(int power) => SetBasePowerEffect(
    target: target,
    power: power,
    duration: duration,
    maxTargets: maxTargets,
    minTargets: minTargets,
    allTargets: allTargets,
  );

  @override
  Map<String, Object?> toJson() => {
    'kind': 'setBasePower',
    'target': target.toJson(),
    if (sameAs == null) 'power': power,
    'duration': duration.name,
    ..._reach,
    if (sameAs != null) ofBase ? 'sameBaseAs' : 'sameAs': sameAs!.toJson(),
  };
}

/// What an empty deck means for its player.
enum EmptyDeck {
  /// They lose as soon as the last card is gone.
  losesAtOnce,

  /// They lose when they have to draw and cannot.
  losesOnDraw,

  /// They lose if it is empty at the end of any turn.
  losesAtEndOfTurn,

  /// They win as soon as the last card is gone.
  wins,

  /// Nothing.
  nothing;

  /// Parses an [EmptyDeck] from its wire [name].
  static EmptyDeck fromName(String name) =>
      values.asNameMap()[name] ??
      (throw ArgumentError.value(name, 'rule', 'Unknown EmptyDeck.'));
}

/// What a [ForbidEffect] is about.
enum Forbidden {
  play,
  block,

  /// What the player cannot do with their own effects.
  draw,
  lifeToHand,
  setEnergyActive;

  /// Whether it is about effects, and not about cards.
  bool get isOfEffects => this != .play && this != .block;
}

/// Keeps a player from doing something with the cards that match [filter],
/// also with those that come later.
@immutable
final class const ForbidEffect(
  final Forbidden what, {
  required final ModifierDuration duration,

  /// Which cards it is about, or `null` if [what] is about effects. Those are
  /// the effects of the player with this one.
  final TargetFilter? filter,

  /// Only effects of cards of these types, if there are any.
  final Set<CardType> cardTypes = const {},

  /// Whether cards from other places than the hand can still be played.
  final bool fromHand = false,
}) extends EffectStep {
  @override
  Map<String, Object?> toJson() => {
    'kind': switch (what) {
      .play => 'forbidPlay',
      .block => 'forbidBlock',
      _ => 'forbidEffect',
    },
    if (what.isOfEffects) 'what': what.name,
    'filter': ?filter?.toJson(),
    'duration': duration.name,
    if (cardTypes.isNotEmpty) 'cardTypes': [for (final t in cardTypes) t.name],
    if (fromHand) 'fromHand': true,
  };
}

/// The controller names a cost, and [owner] shows the top card of their deck. If
/// it has that cost, [effects] follow. The card stays there.
@immutable
final class const GuessTopDeckEffect({
  required final TargetOwner owner,
  required final List<EffectStep> effects,

  /// Set by the engine once the player has named it.
  final int? cost,
}) extends EffectStep {
  /// This effect once [cost] is named.
  GuessTopDeckEffect guessing(int cost) =>
      GuessTopDeckEffect(owner: owner, effects: effects, cost: cost);

  @override
  Map<String, Object?> toJson() => {
    'kind': 'guessTopDeck',
    'owner': owner.name,
    'effects': [for (final e in effects) e.toJson()],
    'cost': ?cost,
  };
}

/// Adds [delta] to the Counter of the cards that match [target], in the hand of
/// their player. For an ability that is always on.
@immutable
final class const ModifyCounterEffect({
  required final TargetFilter target,
  final int delta = 0,

  /// What the Counter is instead of the printed one, before any [delta].
  final int? value,
}) extends EffectStep {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'modifyCounter',
    'target': target.toJson(),
    if (delta != 0) 'delta': delta,
    'value': ?value,
  };
}

/// Gives the card more [names], everywhere and always. For an ability that is
/// always on.
@immutable
final class const AlsoNamedEffect(final List<String> names)
    extends CardRuleEffect {
  @override
  Map<String, Object?> toJson() => {'kind': 'alsoNamed', 'names': names};
}

/// Lets a deck have as many copies of the card as fit. For an ability that is
/// always on.
@immutable
final class const AnyNumberInDeckEffect() extends CardRuleEffect {
  @override
  Map<String, Object?> toJson() => {'kind': 'anyNumberInDeck'};
}

/// Something that is true of a card, or of the deck of a Leader, at all times.
/// For an ability that is always on, without conditions.
sealed class const CardRuleEffect() extends EffectStep;

/// Lets the deck of a Leader have only cards that match [filter] as they are
/// printed, or only others if [without].
@immutable
final class const DeckLimitEffect(
  final TargetFilter filter, {
  final bool without = false,
}) extends CardRuleEffect {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'deckLimit',
    'filter': filter.toJson(),
    if (without) 'without': true,
  };
}

/// Gives the player of a Leader [size] Energy cards for the whole match.
@immutable
final class const EnergyDeckEffect(final int size) extends CardRuleEffect {
  @override
  Map<String, Object?> toJson() => {'kind': 'energyDeck', 'size': size};
}

/// What an empty deck means for the player of a Leader.
@immutable
final class const EmptyDeckEffect(final EmptyDeck rule) extends CardRuleEffect {
  @override
  Map<String, Object?> toJson() => {'kind': 'emptyDeck', 'rule': rule.name};
}

/// Puts face-up Life cards that would go to the player's hand [to] another
/// place.
@immutable
final class const FaceUpLifeEffect(final CardDestination to)
    extends CardRuleEffect {
  @override
  Map<String, Object?> toJson() => {'kind': 'faceUpLife', 'to': to.name};
}

/// Deals [count] damage to [owner], as an attack on their Leader would. They
/// lose without Life, and can use the life triggers of what they lose.
@immutable
final class const DealDamageEffect({
  required final TargetOwner owner,
  final int count = 1,

  /// Set by the engine once nothing can replace it any more.
  final bool isCertain = false,
}) extends EffectStep {
  /// This damage, or what is left of it, once nothing replaces it.
  DealDamageEffect certain([int? count]) => DealDamageEffect(
    owner: owner,
    count: count ?? this.count,
    isCertain: true,
  );

  @override
  Map<String, Object?> toJson() => {
    'kind': 'dealDamage',
    'owner': owner.name,
    'count': count,
    if (isCertain) 'isCertain': true,
  };
}

/// Shows the hand of [owner] to both players, or [count] cards of it at random.
/// If one of those fits [filter], [effects] follow.
@immutable
final class const RevealHandEffect({
  required final TargetOwner owner,
  final int? count,
  final TargetFilter? filter,
  final List<EffectStep> effects = const [],
}) extends EffectStep {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'revealHand',
    'owner': owner.name,
    'count': ?count,
    'filter': ?filter?.toJson(),
    if (effects.isNotEmpty) 'effects': [for (final e in effects) e.toJson()],
  };
}

/// Gives a card that fits [first] and another one that fits [second] the base
/// power of each other. The player can decline. As always, the highest base
/// power that something gives a card is the one that counts.
@immutable
final class const SwapBasePowerEffect({
  required final TargetFilter first,
  required final TargetFilter second,
  required final ModifierDuration duration,

  /// Set by the engine once the first card is chosen.
  final String? firstId,
}) extends TargetedEffect {
  /// This effect once the first card is chosen.
  SwapBasePowerEffect from(String id) => SwapBasePowerEffect(
    first: first,
    second: second,
    duration: duration,
    firstId: id,
  );

  @override
  TargetFilter get target => firstId == null ? first : second;
  @override
  int get maxTargets => 1;
  @override
  int get minTargets => firstId == null ? 0 : 1;

  @override
  Map<String, Object?> toJson() => {
    'kind': 'swapBasePower',
    'targets': [first.toJson(), second.toJson()],
    'duration': duration.name,
    'firstId': ?firstId,
  };
}

/// When a [PutOffEffect] happens.
enum LaterMoment {
  /// After the abilities for the end of this turn.
  atEndOfTurn,

  /// After the abilities for the end of this battle. Never without one.
  atEndOfBattle,

  /// When the opponent of the controller can act in a turn of theirs again.
  atOpponentsMain;

  /// The effect that has [name] as its kind.
  static LaterMoment fromName(String name) => values.byName(name);
}

/// Does [effects] later, at the moment [at].
@immutable
final class const PutOffEffect(
  final List<EffectStep> effects, {
  final LaterMoment at = .atEndOfTurn,
}) extends EffectStep {
  @override
  Map<String, Object?> toJson() => {
    'kind': at.name,
    'effects': [for (final e in effects) e.toJson()],
  };
}

/// The opponent does [effects], and is meant by "self" in them. They choose, and
/// what they do is not an effect that the controller could be asked about.
@immutable
final class const OpponentDoesEffect(final List<EffectStep> effects)
    extends EffectStep {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'opponentDoes',
    'effects': [for (final e in effects) e.toJson()],
  };
}

/// Shows a card from the controller's hand and uses its life trigger. It stays
/// in the hand, unless the trigger says something else.
@immutable
final class const UseLifeTriggerEffect({
  @override required final TargetFilter target,
  @override final int minTargets = 0,
}) extends TargetedEffect {
  @override
  int get maxTargets => 1;

  @override
  Map<String, Object?> toJson() => {
    'kind': 'useLifeTrigger',
    'target': target.toJson(),
    if (minTargets != 0) 'minTargets': minTargets,
  };
}

/// [steps] of a life trigger whose card is in the hand and not in the trash.
List<EffectStep> asFromHand(List<EffectStep> steps) => [
  for (final step in steps)
    _rewritten(
      step,
      (json) => json['onlySelf'] == true && json['zone'] == 'trash'
          ? {...json, 'zone': 'hand'}
          : json,
    ),
];

/// The controller wins the match at once.
@immutable
final class const WinMatchEffect() extends EffectStep {
  @override
  Map<String, Object?> toJson() => {'kind': 'winMatch'};
}

/// The controller takes the turn after this one, too. In a turn of the opponent
/// that is so anyway, and nothing changes.
@immutable
final class const ExtraTurnEffect() extends EffectStep {
  @override
  Map<String, Object?> toJson() => {'kind': 'extraTurn'};
}

/// Modifies power of up to [maxTargets] cards matching [target].
@immutable
final class const ModifyPowerEffect({
  @override required final TargetFilter target,
  required final int delta,
  required final ModifierDuration duration,
  @override final int maxTargets = 1,
  @override final int minTargets = 0,
  @override final bool allTargets = false,

  /// How often [delta] counts, if not once.
  final Per? per,

  /// What the power becomes at that moment. Whatever changes it later still
  /// does. [delta] is how far away that is, once a card is chosen.
  final int? value,
}) extends TargetedEffect {
  /// Whether each card has its own [per].
  bool get isPerTarget => per?.known == .attachedToTarget;

  /// This effect with [times] times [delta].
  ModifyPowerEffect counted(int times) => ModifyPowerEffect(
    target: target,
    delta: delta * times,
    duration: duration,
    maxTargets: maxTargets,
    minTargets: minTargets,
    allTargets: allTargets,
  );

  @override
  Map<String, Object?> toJson() => {
    'kind': value == null ? 'modifyPower' : 'setPower',
    'target': target.toJson(),
    if (value == null) 'delta': delta else 'power': value,
    'duration': duration.name,
    ..._reach,
    if (per != null) 'per': per!.toJson(),
  };
}

/// Modifies effective cost of up to [maxTargets] cards matching [target].
@immutable
final class const ModifyCostEffect({
  @override required final TargetFilter target,
  required final int delta,
  required final ModifierDuration duration,
  @override final int maxTargets = 1,
  @override final int minTargets = 0,
  @override final bool allTargets = false,

  /// How often [delta] counts, if not once.
  final Per? per,

  /// What the cost becomes at that moment, as for [ModifyPowerEffect.value].
  final int? value,
}) extends TargetedEffect {
  /// This effect with [times] times [delta].
  ModifyCostEffect counted(int times) => ModifyCostEffect(
    target: target,
    delta: delta * times,
    duration: duration,
    maxTargets: maxTargets,
    minTargets: minTargets,
    allTargets: allTargets,
  );

  @override
  Map<String, Object?> toJson() => {
    'kind': value == null ? 'modifyCost' : 'setCost',
    'target': target.toJson(),
    if (value == null) 'delta': delta else 'cost': value,
    'duration': duration.name,
    ..._reach,
    if (per != null) 'per': per!.toJson(),
  };
}

/// K.O.s up to [maxTargets] Characters matching [target].
@immutable
final class const KoTargetEffect({
  @override required final TargetFilter target,
  @override final int maxTargets = 1,
  @override final int minTargets = 0,
}) extends TargetedEffect {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'koTarget',
    'target': target.toJson(),
    ..._reach,
  };
}

/// Returns up to [maxTargets] Characters matching [target] to owner's hand.
@immutable
final class const BounceToHandEffect({
  @override required final TargetFilter target,
  @override final int maxTargets = 1,
  @override final int minTargets = 0,
}) extends TargetedEffect {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'bounceToHand',
    'target': target.toJson(),
    ..._reach,
  };
}

/// Places up to [maxTargets] Characters matching [target] at bottom of deck.
@immutable
final class const BottomDeckEffect({
  @override required final TargetFilter target,
  @override final int maxTargets = 1,
  @override final int minTargets = 0,
}) extends TargetedEffect {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'bottomDeck',
    'target': target.toJson(),
    ..._reach,
  };
}

/// Rests up to [maxTargets] active cards matching [target].
@immutable
final class const RestTargetEffect({
  @override required final TargetFilter target,
  @override final int maxTargets = 1,
  @override final int minTargets = 0,
  @override final bool allTargets = false,

  /// Whether active Energy of the same player counts as a card, too. What
  /// [target] asks of a card does not matter for it.
  final bool orEnergy = false,
}) extends TargetedEffect {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'restTarget',
    'target': target.toJson(),
    ..._reach,
    if (orEnergy) 'orEnergy': true,
  };
}

/// Rests [count] active Energy of [owner], or as many as there are. They are
/// all the same, so nobody chooses.
@immutable
final class const RestEnergyCardsEffect({
  @override required final int count,
  required final TargetOwner owner,

  /// Whether the player may rest more. Only the engine sets this, to pay a
  /// cost.
  final bool orMore = false,
  @override final bool upTo = false,
}) extends CountedEffect {
  @override
  RestEnergyCardsEffect exactly(int count) =>
      RestEnergyCardsEffect(count: count, owner: owner);

  @override
  Map<String, Object?> toJson() => {
    'kind': 'restEnergyCards',
    'owner': owner.name,
    'count': count,
    if (orMore) 'orMore': true,
    if (upTo) 'upTo': true,
  };
}

/// Sets up to [maxTargets] rested cards matching [target] to Active.
@immutable
final class const SetActiveEffect({
  @override required final TargetFilter target,
  @override final int maxTargets = 1,
  @override final int minTargets = 0,
  @override final bool allTargets = false,
}) extends TargetedEffect {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'setActive',
    'target': target.toJson(),
    ..._reach,
  };
}

/// Adds [count] Energy from the Energy Deck to the Cost Area.
@immutable
final class const AddEnergyEffect({
  @override required final int count,
  required final bool active,

  /// Who gets it, from their own Energy Deck.
  final TargetOwner owner = .self,
  @override final bool upTo = false,
}) extends CountedEffect {
  @override
  AddEnergyEffect exactly(int count) =>
      AddEnergyEffect(count: count, active: active, owner: owner);

  @override
  Map<String, Object?> toJson() => {
    'kind': 'addEnergy',
    'count': count,
    'active': active,
    if (owner != .self) 'owner': owner.name,
    if (upTo) 'upTo': true,
  };
}

/// Moves [count] rested Energy from Cost Area onto a matching target. With
/// [upTo], each target gets as much of it as the player wants.
@immutable
final class const AttachRestedEnergyEffect({
  required final TargetFilter target,

  /// How much each card gets, as long as there is some.
  @override required final int count,
  final int maxTargets = 1,

  /// Whether all of them get it. If there is too little, the player chooses.
  final bool allTargets = false,
  @override final bool upTo = false,
}) extends CountedEffect {
  @override
  AttachRestedEnergyEffect exactly(int count) => AttachRestedEnergyEffect(
    target: target,
    count: count,
    maxTargets: maxTargets,
    allTargets: allTargets,
  );

  /// This effect for the card [targetId], which is chosen.
  AttachEnergyEffect to(String targetId) => AttachEnergyEffect(
    target: target,
    count: count,
    from: .restedEnergy,
    targetId: targetId,
    upTo: upTo,
  );

  @override
  Map<String, Object?> toJson() => {
    'kind': 'attachRestedEnergy',
    'target': target.toJson(),
    'count': count,
    if (maxTargets != 1) 'maxTargets': maxTargets,
    if (allTargets) 'allTargets': true,
    if (upTo) 'upTo': true,
  };
}

/// Attaches [count] Energy of [owner], or what there is of it, to one card that
/// matches [target]. The Energy is that of the card's player.
@immutable
final class const AttachEnergyEffect({
  required final TargetFilter target,
  @override required final int count,

  /// Which Energy: active, rested, or attached to other cards. If `null`,
  /// what is not attached: first rested Energy of the controller, or active
  /// Energy of the opponent.
  final Countable? from,
  final TargetOwner owner = .self,

  /// 1 if the player has to choose a card.
  final int minTargets = 0,

  /// The card that gets it, once that is chosen.
  final String? targetId,

  /// The card that gives one, once that is chosen.
  final String? sourceId,

  /// Whether the card got some of it before.
  final bool isRest = false,
  @override final bool upTo = false,
}) extends CountedEffect {
  factory AttachEnergyEffect._read(
    Map<String, Object?> json, {
    required int minTargets,
    bool upTo = false,
  }) => AttachEnergyEffect(
    target: TargetFilter.fromJson(_reqMap(json, 'target')),
    count: _reqInt(json, 'count'),
    from: switch (_optString(json, 'from')) {
      final String from => Countable.fromName(from),
      null => null,
    },
    owner: _optOwner(json),
    minTargets: minTargets,
    targetId: _optString(json, 'targetId'),
    sourceId: _optString(json, 'sourceId'),
    isRest: _optBool(json, 'isRest'),
    upTo: upTo,
  );

  /// All of it, so the player does not stop before that.
  @override
  AttachEnergyEffect exactly(int count) => AttachEnergyEffect(
    target: target,
    count: count,
    from: from,
    owner: owner,
    minTargets: 1,
    targetId: targetId,
    sourceId: sourceId,
    isRest: isRest,
  );

  /// This effect with [count] Energy for the card [targetId].
  AttachEnergyEffect to(
    String targetId, {
    int? count,
    String? sourceId,
    bool isRest = false,
  }) => AttachEnergyEffect(
    target: target,
    count: count ?? this.count,
    from: from,
    owner: owner,
    minTargets: minTargets,
    targetId: targetId,
    sourceId: sourceId,
    isRest: isRest || this.isRest,
    upTo: upTo,
  );

  @override
  Map<String, Object?> toJson() => {
    'kind': 'attachEnergy',
    'target': target.toJson(),
    'count': count,
    if (from != null) 'from': from!.name,
    if (owner != .self) 'owner': owner.name,
    if (minTargets > 0) 'minTargets': minTargets,
    if (targetId != null) 'targetId': targetId,
    if (sourceId != null) 'sourceId': sourceId,
    if (isRest) 'isRest': true,
    if (upTo) 'upTo': true,
  };
}

/// Turns the attack on the controller that is going on to a card that matches
/// [target], whatever can be attacked otherwise.
@immutable
final class const RedirectAttackEffect({
  @override required final TargetFilter target,
  @override final int minTargets = 0,
}) extends TargetedEffect {
  @override
  int get maxTargets => 1;

  @override
  Map<String, Object?> toJson() => {
    'kind': 'redirectAttack',
    'target': target.toJson(),
    if (minTargets > 0) 'minTargets': minTargets,
  };
}

/// Uses an Event that matches [target] without its cost, as if it was played.
@immutable
final class const ActivateEventEffect({
  @override required final TargetFilter target,
  @override final int minTargets = 0,
}) extends TargetedEffect {
  @override
  int get maxTargets => 1;

  @override
  Map<String, Object?> toJson() => {
    'kind': 'activateEvent',
    'target': target.toJson(),
    if (minTargets > 0) 'minTargets': minTargets,
  };
}

/// Looks at the top [lookCount] cards, lets the controller take up to
/// [maxPicks] that match [filter], and puts the others where [rest] says.
///
/// Without [lookCount] it is the whole deck, which is shuffled afterwards.
@immutable
final class const SearchTopDeckEffect({
  required final int? lookCount,
  required final TargetFilter filter,
  final int maxPicks = 1,

  /// Whether they come into play. If not, they go [to] another place.
  final bool play = false,

  /// The hand, the trash, or the top of Life.
  final CardDestination to = .hand,

  /// Whether both players see the cards that go to Life.
  final bool faceUp = false,

  /// The bottom or the top of the deck, either as the player wants, or the
  /// trash.
  final CardDestination rest = .deckBottom,

  /// Whether cards that come into play are rested.
  final bool rested = false,

  /// Whether the opponent sees all the cards, too.
  final bool reveal = false,

  /// Whether the cards in the trash that fit can be taken, too. Only to play
  /// them, and only with the whole deck.
  final bool orTrash = false,
}) extends EffectStep {
  @override
  Map<String, Object?> toJson() => {
    'kind': lookCount == null ? 'searchDeck' : 'searchTopDeck',
    'lookCount': ?lookCount,
    'filter': filter.toJson(),
    if (maxPicks != 1) 'maxPicks': maxPicks,
    if (play) 'to': 'play' else if (to != .hand) 'to': to.name,
    if (faceUp) 'faceUp': true,
    if (rest != .deckBottom) 'rest': rest.name,
    if (rested) 'rested': true,
    if (reveal) 'reveal': true,
    if (orTrash) 'orTrash': true,
  };
}

/// Shows the top card of the controller's deck to both players. If it matches
/// [filter], [effects] follow, and then it goes [to] another place.
///
/// With [life], it is the top Life card instead, and [effects] can say
/// [TargetFilter.chosen] about it. It stays there if they do nothing with it.
@immutable
final class const RevealTopDeckEffect({
  required final TargetFilter filter,
  final List<EffectStep> effects = const [],

  /// Where the card goes, or `null` if it stays on top.
  final CardDestination? to,

  /// Set by the engine once [effects] are done: the card to move.
  final String? revealedId,
  final bool life = false,
}) extends EffectStep {
  @override
  Map<String, Object?> toJson() => {
    'kind': life ? 'revealTopLife' : 'revealTopDeck',
    'filter': filter.toJson(),
    if (effects.isNotEmpty) 'effects': [for (final e in effects) e.toJson()],
    if (to != null) 'to': to!.name,
  };
}

/// The controller looks at the next cards of a pile and puts them back in the
/// order they want.
@immutable
final class const ArrangeCardsEffect({
  /// How many cards from the top. All of them if `null`; then they have only
  /// an order, and none goes to the bottom.
  final int? count,

  /// Whether it is about Life cards, not about the deck.
  final bool life = false,

  /// Whose pile it is. With [TargetOwner.any], the player says.
  final TargetOwner owner = .self,

  /// Whether no card can go to the bottom.
  final bool staysOnTop = false,

  /// Set by the engine after an effect has put [count] cards at the bottom of
  /// the deck: only their order is left, and [owner] says it.
  final bool atBottom = false,

  /// Whether the first card goes on top of the deck, and only the others stay
  /// Life cards.
  final bool firstToDeck = false,
}) extends EffectStep {
  @override
  Map<String, Object?> toJson() => {
    'kind': !life
        ? 'arrangeTopDeck'
        : count == null
        ? 'arrangeLife'
        : 'arrangeTopLife',
    if (count != null) 'count': count,
    if (staysOnTop) 'to': 'deckTop',
    if (atBottom) 'atBottom': true,
    if (firstToDeck) 'firstToDeck': true,
    if (owner != .self) 'owner': owner.name,
  };
}

/// Trashes all Life cards of the controller that both players see.
@immutable
final class const TrashFaceUpLifeEffect() extends EffectStep {
  @override
  Map<String, Object?> toJson() => {'kind': 'trashFaceUpLife'};
}

/// Shows cards from the controller's hand to the opponent.
@immutable
final class const RevealFromHandEffect({
  @override required final TargetFilter target,
  @override final int maxTargets = 1,
  @override final int minTargets = 0,
}) extends TargetedEffect {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'revealFromHand',
    'target': target.toJson(),
    ..._reach,
  };
}

/// Returns [amount] Energy cards of [owner] to the Energy Deck. That player
/// chooses each: [active], [rested], or the ID of a card that has some.
@immutable
final class const ReturnEnergyEffect(
  final int amount, {

  final TargetOwner owner = .self,

  /// Whether only active ones count that are not attached.
  final bool activeOnly = false,

  /// Whether the player may return more.
  final bool orMore = false,

  /// How many the same effect has returned already. Counted by the engine.
  final int returned = 0,

  /// Whether it is so many that [owner] has no more than their opponent then,
  /// whatever [amount] says.
  final bool downToOpponent = false,

  /// See [ReturnEnergyCost.detaches].
  final bool detaches = false,
}) extends EffectStep {
  static const active = 'energy_active';
  static const rested = 'energy_rested';

  @override
  Map<String, Object?> toJson() => {
    'kind': detaches ? 'detachEnergy' : 'returnEnergy',
    if (downToOpponent) 'downTo': 'opponent' else 'amount': amount,
    if (owner != .self) 'owner': owner.name,
    if (activeOnly) 'activeOnly': true,
    if (orMore) 'orMore': true,
  };
}

/// Trashes [count] cards from the top of [targetOwner]'s Life Area.
@immutable
final class const TrashTopLifeEffect({
  required final TargetOwner targetOwner,
  @override required final int count,
  @override final bool upTo = false,
}) extends CountedEffect {
  @override
  TrashTopLifeEffect exactly(int count) =>
      TrashTopLifeEffect(targetOwner: targetOwner, count: count);

  @override
  Map<String, Object?> toJson() => {
    'kind': 'trashTopLife',
    'targetOwner': targetOwner.name,
    'count': count,
    if (upTo) 'upTo': true,
  };
}

/// Trashes cards until [owner] has only [count] left: Life from the top, or
/// cards from the hand, which that player chooses.
@immutable
final class const TrashDownToEffect(
  final int count, {
  required final bool life,
  final TargetOwner owner = .self,
}) extends EffectStep {
  @override
  Map<String, Object?> toJson() => {
    'kind': life ? 'trashLifeDownTo' : 'discardDownTo',
    'count': count,
    if (owner != .self) 'owner': owner.name,
  };
}

/// Adds [count] cards from the top of the controller's deck to their Life Area.
@immutable
final class const RecoverLifeFromDeckEffect(
  @override final int count, {
  @override final bool upTo = false,
}) extends CountedEffect {
  @override
  RecoverLifeFromDeckEffect exactly(int count) =>
      RecoverLifeFromDeckEffect(count);

  @override
  Map<String, Object?> toJson() => {
    'kind': 'recoverLife',
    'count': count,
    if (upTo) 'upTo': true,
  };
}

/// K.O.s every Character matching [target] simultaneously (respects steadfast).
@immutable
final class const KoAllEffect({required final TargetFilter target})
    extends EffectStep {
  @override
  Map<String, Object?> toJson() => {'kind': 'koAll', 'target': target.toJson()};
}

/// Grants [keyword] to up to [maxTargets] cards matching [target] for [duration].
@immutable
final class const GrantKeywordEffect({
  @override required final TargetFilter target,
  required final CardKeyword keyword,
  required final ModifierDuration duration,
  @override final int maxTargets = 1,
  @override final int minTargets = 0,
  @override final bool allTargets = false,

  /// Against which cards `battleProof` helps, against effects of which cards
  /// `koProof` does, or which ones `cannotAttack` is about, if not all.
  final TargetFilter? against,

  /// What `moreAttributes` adds.
  final CardAttribute? attribute,

  /// How much, for a keyword that is [CardKeyword.isCounted].
  final int? count,

  /// What `givenAbility` gives.
  final CardAbility? ability,

  /// Whether rested Energy of the same player counts as a card, too.
  final bool orEnergy = false,
}) extends TargetedEffect {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'grantKeyword',
    'target': target.toJson(),
    'keyword': keyword.name,
    'duration': duration.name,
    ..._reach,
    if (against != null) 'against': against!.toJson(),
    'attribute': ?attribute?.name,
    'count': ?count,
    'ability': ?ability?.toJson(),
    if (orEnergy) 'orEnergy': true,
  };
}

/// Returns up to [maxTargets] cards matching [target] from Trash to hand.
@immutable
final class const ReturnFromTrashEffect({
  @override required final TargetFilter target,
  @override final int maxTargets = 1,
  @override final int minTargets = 0,
}) extends TargetedEffect {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'returnFromTrash',
    'target': target.toJson(),
    ..._reach,
  };
}

/// Plays a Character from Trash with effective cost at most [maxCost].
@immutable
final class const PlayFromTrashEffect({
  required final int maxCost,
  final String? requiredTrait,
  final CardColor? requiredColor,
}) extends EffectStep {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'playFromTrash',
    'maxCost': maxCost,
    if (requiredTrait != null) 'requiredTrait': requiredTrait,
    if (requiredColor != null) 'requiredColor': requiredColor!.name,
  };
}

/// Draws [drawCount] cards, then prompts to trash [trashCount] cards from hand.
@immutable
final class const DrawThenTrashEffect({
  required final int drawCount,
  required final int trashCount,

  /// How often [drawCount] and [trashCount] count, if not once.
  final Per? per,
}) extends EffectStep {
  /// This effect with [times] times the cards.
  DrawThenTrashEffect counted(int times) => DrawThenTrashEffect(
    drawCount: drawCount * times,
    trashCount: trashCount * times,
  );

  @override
  Map<String, Object?> toJson() => {
    'kind': 'drawThenTrash',
    'drawCount': drawCount,
    'trashCount': trashCount,
    'per': ?per?.toJson(),
  };
}

/// Something of a player that a condition can count.
enum Countable {
  life,

  /// Life cards that everyone can see.
  faceUpLife,
  hand,
  deck,
  trash,
  characters,
  lifeAndHand,

  /// What the Characters of a player cost together.
  characterCost,

  /// The rested Leader, Characters, and Stage of a player, and their rested
  /// Energy.
  restedCards,

  /// All Energy a player has, attached or not, but not the Energy Deck.
  energy,
  activeEnergy,
  restedEnergy,

  /// Energy that is attached to cards.
  attachedEnergy;

  /// Parses a [Countable] from its wire [name].
  static Countable fromName(String name) {
    for (final value in values) {
      if (value.name == name) {
        return value;
      }
    }
    throw ArgumentError.value(name, 'of', 'Unknown Countable.');
  }
}

/// Condition that must hold for a [CardAbility] to trigger or activate.
@immutable
sealed class AbilityCondition {
  const AbilityCondition();

  /// Decodes an [AbilityCondition] from JSON.
  factory AbilityCondition.fromJson(Map<String, Object?> json) =>
      switch (_reqString(json, 'kind')) {
        'lifeAtMost' => LifeAtMostCondition(_reqInt(json, 'count')),
        'handAtMost' => HandAtMostCondition(_reqInt(json, 'count')),
        'controlsTrait' => ControlsTraitCondition(
          trait: _reqString(json, 'trait'),
          minCount: _optInt(json, 'minCount') ?? 1,
        ),
        'opponentCharactersAtLeast' => OpponentCharactersAtLeastCondition(
          _reqInt(json, 'count'),
        ),
        'yourTurn' => const YourTurnCondition(),
        'opponentTurn' => const OpponentTurnCondition(),
        'playedThisTurn' => const PlayedThisTurnCondition(),
        'handTrashedThisTurn' => const HandTrashedThisTurnCondition(),
        'happenedThisTurn' => HappenedThisTurnCondition(
          TurnEvent.fromName(_reqString(json, 'what')),
          owner: _optOwner(json),
          minBaseCost: _optInt(json, 'minBaseCost') ?? 0,
        ),
        'turn' => TurnCondition(
          min: _optInt(json, 'min'),
          max: _optIntWith(json, 'max', other: 'min'),
        ),
        'count' => CountCondition(
          of: Countable.fromName(_reqString(json, 'of')),
          owner: TargetOwner.fromName(_optString(json, 'owner') ?? 'self'),
          min: _optInt(json, 'min'),
          max: _optIntWith(json, 'max', other: 'min'),
        ),
        'compareCount' => CompareCountCondition(
          of: Countable.fromName(_reqString(json, 'of')),
          minDifference: _optInt(json, 'minDifference'),
          maxDifference: _optIntWith(
            json,
            'maxDifference',
            other: 'minDifference',
          ),
        ),
        'matching' => MatchingCardsCondition(
          filter: TargetFilter.fromJson(_reqMap(json, 'filter')),
          min: _optInt(json, 'min'),
          max: _optInt(json, 'max'),
        ),
        'onlyMatching' => OnlyMatchingCondition(
          TargetFilter.fromJson(_reqMap(json, 'filter')),
        ),
        'anyOf' => AnyOfCondition([
          for (final raw in _reqList(json, 'conditions'))
            AbilityCondition.fromJson(_asMap(raw, 'conditions')),
        ]),
        final other => throw ArgumentError.value(
          other,
          'kind',
          'Unknown AbilityCondition kind.',
        ),
      };

  /// Encodes this condition to JSON.
  Map<String, Object?> toJson();
}

/// Holds when the controller has at most [count] Life cards remaining.
@immutable
final class const LifeAtMostCondition(final int count)
    extends AbilityCondition {
  @override
  Map<String, Object?> toJson() => {'kind': 'lifeAtMost', 'count': count};
}

/// Holds when the controller has at most [count] cards in hand.
@immutable
final class const HandAtMostCondition(final int count)
    extends AbilityCondition {
  @override
  Map<String, Object?> toJson() => {'kind': 'handAtMost', 'count': count};
}

/// Holds when the controller has at least [minCount] cards in play with [trait].
@immutable
final class const ControlsTraitCondition({
  required final String trait,
  final int minCount = 1,
}) extends AbilityCondition {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'controlsTrait',
    'trait': trait,
    if (minCount != 1) 'minCount': minCount,
  };
}

/// Holds when the opponent has at least [count] Characters in play.
@immutable
final class const OpponentCharactersAtLeastCondition(final int count)
    extends AbilityCondition {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'opponentCharactersAtLeast',
    'count': count,
  };
}

/// Holds during the controller's own turn.
@immutable
final class const YourTurnCondition() extends AbilityCondition {
  @override
  Map<String, Object?> toJson() => {'kind': 'yourTurn'};
}

/// Holds during the opponent's turn.
@immutable
final class const OpponentTurnCondition() extends AbilityCondition {
  @override
  Map<String, Object?> toJson() => {'kind': 'opponentTurn'};
}

/// Holds on the turn on which the card with the ability came into play.
@immutable
final class const PlayedThisTurnCondition() extends AbilityCondition {
  @override
  Map<String, Object?> toJson() => {'kind': 'playedThisTurn'};
}

/// Holds if an effect or its cost has trashed a card from the hand of the
/// controller in this turn.
@immutable
final class const HandTrashedThisTurnCondition() extends AbilityCondition {
  @override
  Map<String, Object?> toJson() => {'kind': 'handTrashedThisTurn'};
}

/// Something that a match remembers until the turn is over, if a card asks.
enum TurnEvent {
  /// A Character was K.O.'d, in battle or by an effect.
  characterKo,

  /// A player has used an Event from the hand or by an effect. Its life trigger
  /// does not count.
  eventPlayed,

  /// The card has battled a Character of the opponent until one of them won.
  battledCharacter;

  /// Parses a [TurnEvent] from its wire [name].
  static TurnEvent fromName(String name) =>
      values.asNameMap()[name] ??
      (throw ArgumentError.value(name, 'what', 'Unknown TurnEvent.'));
}

/// Holds if [what] has happened in this turn to a card of [owner], or to the
/// card with the ability for [TurnEvent.battledCharacter].
@immutable
final class const HappenedThisTurnCondition(
  final TurnEvent what, {
  final TargetOwner owner = .self,

  /// Only cards on which this cost or more is printed.
  final int minBaseCost = 0,
}) extends AbilityCondition {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'happenedThisTurn',
    'what': what.name,
    if (owner != .self) 'owner': owner.name,
    if (minBaseCost > 0) 'minBaseCost': minBaseCost,
  };
}

/// Holds from turn [min] to turn [max] of the match, counting both players'
/// turns.
@immutable
final class const TurnCondition({final int? min, final int? max})
    extends AbilityCondition {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'turn',
    if (min != null) 'min': min,
    if (max != null) 'max': max,
  };
}

/// Holds when [owner] has at least [min] and at most [max] of something. With
/// [TargetOwner.any], both players' numbers are added up.
@immutable
final class const CountCondition({
  required final Countable of,
  final TargetOwner owner = .self,
  final int? min,
  final int? max,
}) extends AbilityCondition {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'count',
    'of': of.name,
    if (owner != .self) 'owner': owner.name,
    if (min != null) 'min': min,
    if (max != null) 'max': max,
  };
}

/// Compares the controller's number with the opponent's: holds when the
/// controller has at least [minDifference] and at most [maxDifference] more.
/// Fewer than the opponent is a [maxDifference] of -1.
@immutable
final class const CompareCountCondition({
  required final Countable of,
  final int? minDifference,
  final int? maxDifference,
}) extends AbilityCondition {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'compareCount',
    'of': of.name,
    if (minDifference != null) 'minDifference': minDifference,
    if (maxDifference != null) 'maxDifference': maxDifference,
  };
}

/// Holds when at least [min] and at most [max] cards match [filter], which
/// sees only what every player can see: cards in play and in the trash.
@immutable
final class MatchingCardsCondition extends AbilityCondition {
  /// Creates a [MatchingCardsCondition]. Without [min] and [max], one matching
  /// card is enough.
  const MatchingCardsCondition({required this.filter, int? min, this.max})
    : min = min ?? (max == null ? 1 : null);

  final TargetFilter filter;
  final int? min;
  final int? max;

  @override
  Map<String, Object?> toJson() => {
    'kind': 'matching',
    'filter': filter.toJson(),
    if (min != null) 'min': min,
    if (max != null) 'max': max,
  };
}

/// Holds when there are cards where [filter] looks, and all of them match.
@immutable
final class const OnlyMatchingCondition(final TargetFilter filter)
    extends AbilityCondition {
  /// All cards in that place.
  TargetFilter get all => TargetFilter(
    owner: filter.owner,
    zone: filter.zone,
    orZone: filter.orZone,
  );

  @override
  Map<String, Object?> toJson() => {
    'kind': 'onlyMatching',
    'filter': filter.toJson(),
  };
}

/// Holds when at least one of [conditions] does.
@immutable
final class const AnyOfCondition(final List<AbilityCondition> conditions)
    extends AbilityCondition {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'anyOf',
    'conditions': [for (final c in conditions) c.toJson()],
  };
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
