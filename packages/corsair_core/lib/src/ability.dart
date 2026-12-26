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
  continuous;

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
}

/// Lifetime of a temporary power or cost modifier.
enum ModifierDuration {
  thisBattle,
  thisTurn,
  untilStartOfNextTurn,

  /// Until the opponent's turn ends: the one that comes next, or the one
  /// going on.
  untilEndOfOpponentTurn,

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
}) {
  /// Decodes a [TargetFilter] from JSON.
  factory TargetFilter.fromJson(Map<String, Object?> json) => TargetFilter(
    owner: TargetOwner.fromName(_reqString(json, 'owner')),
    zone: TargetZone.fromName(_reqString(json, 'zone')),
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
  );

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
    if (minCost != null) 'minCost': minCost,
    if (minPower != null) 'minPower': minPower,
    if (anyTraits.isNotEmpty) 'anyTraits': anyTraits.toList(),
    if (names.isNotEmpty) 'names': names.toList(),
    if (excludedNames.isNotEmpty) 'excludedNames': excludedNames.toList(),
    if (requiredAttribute != null) 'requiredAttribute': requiredAttribute!.name,
    if (requiredKeyword != null) 'requiredKeyword': requiredKeyword!.name,
    if (hasLifeTrigger != null) 'hasLifeTrigger': hasLifeTrigger,
    if (withoutEffect) 'withoutEffect': true,
  };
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
    'restEnergy' || 'restDon' => RestEnergyCost(_reqInt(json, 'amount')),
    'restSelf' => const RestSelfCost(),
    'trashFromHand' => TrashFromHandCost(_reqInt(json, 'count')),
    'returnEnergy' || 'donMinus' => ReturnEnergyCost(_reqInt(json, 'amount')),
    'trashSelf' => const TrashSelfCost(),
    'takeLife' => TakeLifeCost(_reqInt(json, 'count')),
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
final class const RestEnergyCost(final int amount) extends AbilityCost {
  @override
  Map<String, Object?> toJson() => {'kind': 'restEnergy', 'amount': amount};
}

/// Rests the card that owns this ability.
@immutable
final class const RestSelfCost() extends AbilityCost {
  @override
  Map<String, Object?> toJson() => {'kind': 'restSelf'};
}

/// Trashes [count] cards from the activating player's hand.
@immutable
final class const TrashFromHandCost(final int count) extends AbilityCost {
  @override
  Map<String, Object?> toJson() => {'kind': 'trashFromHand', 'count': count};
}

/// Returns [amount] Energy cards from the Cost Area to the Energy Deck.
@immutable
final class const ReturnEnergyCost(final int amount) extends AbilityCost {
  @override
  Map<String, Object?> toJson() => {'kind': 'returnEnergy', 'amount': amount};
}

/// Trashes the source card as part of the cost.
@immutable
final class const TrashSelfCost() extends AbilityCost {
  @override
  Map<String, Object?> toJson() => {'kind': 'trashSelf'};
}

/// Adds [count] cards from the top of the activating player's Life to hand.
@immutable
final class const TakeLifeCost(final int count) extends AbilityCost {
  @override
  Map<String, Object?> toJson() => {'kind': 'takeLife', 'count': count};
}

/// Atomic effect step executed in sequence when an ability resolves.
@immutable
sealed class EffectStep {
  const EffectStep();

  /// Decodes an [EffectStep] from JSON.
  factory EffectStep.fromJson(Map<String, Object?> json) =>
      switch (_reqString(json, 'kind')) {
        'draw' => DrawCardsEffect(_reqInt(json, 'count')),
        'modifyPower' => ModifyPowerEffect(
          target: TargetFilter.fromJson(_reqMap(json, 'target')),
          delta: _reqInt(json, 'delta'),
          duration: ModifierDuration._of(json),
          maxTargets: _optInt(json, 'maxTargets') ?? 1,
        ),
        'modifyCost' => ModifyCostEffect(
          target: TargetFilter.fromJson(_reqMap(json, 'target')),
          delta: _reqInt(json, 'delta'),
          duration: ModifierDuration._of(json),
          maxTargets: _optInt(json, 'maxTargets') ?? 1,
        ),
        'koTarget' => KoTargetEffect(
          target: TargetFilter.fromJson(_reqMap(json, 'target')),
          maxTargets: _optInt(json, 'maxTargets') ?? 1,
        ),
        'bounceToHand' => BounceToHandEffect(
          target: TargetFilter.fromJson(_reqMap(json, 'target')),
          maxTargets: _optInt(json, 'maxTargets') ?? 1,
        ),
        'bottomDeck' => BottomDeckEffect(
          target: TargetFilter.fromJson(_reqMap(json, 'target')),
          maxTargets: _optInt(json, 'maxTargets') ?? 1,
        ),
        'restTarget' => RestTargetEffect(
          target: TargetFilter.fromJson(_reqMap(json, 'target')),
          maxTargets: _optInt(json, 'maxTargets') ?? 1,
        ),
        'setActive' => SetActiveEffect(
          target: TargetFilter.fromJson(_reqMap(json, 'target')),
          maxTargets: _optInt(json, 'maxTargets') ?? 1,
        ),
        'addEnergy' || 'addDon' => AddEnergyEffect(
          count: _reqInt(json, 'count'),
          active: _optBool(json, 'active'),
        ),
        'attachRestedEnergy' || 'attachRestedDon' => AttachRestedEnergyEffect(
          target: TargetFilter.fromJson(_reqMap(json, 'target')),
          count: _reqInt(json, 'count'),
        ),
        'searchTopDeck' => SearchTopDeckEffect(
          lookCount: _reqInt(json, 'lookCount'),
          filter: TargetFilter.fromJson(_reqMap(json, 'filter')),
        ),
        'trashTopLife' => TrashTopLifeEffect(
          targetOwner: TargetOwner.fromName(_reqString(json, 'targetOwner')),
          count: _reqInt(json, 'count'),
        ),
        'recoverLife' => RecoverLifeFromDeckEffect(_reqInt(json, 'count')),
        'koAll' => KoAllEffect(
          target: TargetFilter.fromJson(_reqMap(json, 'target')),
        ),
        'grantKeyword' => GrantKeywordEffect(
          target: TargetFilter.fromJson(_reqMap(json, 'target')),
          keyword: CardKeyword.fromName(_reqString(json, 'keyword')),
          duration: ModifierDuration._of(json),
          maxTargets: _optInt(json, 'maxTargets') ?? 1,
        ),
        'returnFromTrash' => ReturnFromTrashEffect(
          target: TargetFilter.fromJson(_reqMap(json, 'target')),
          maxTargets: _optInt(json, 'maxTargets') ?? 1,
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

/// Draws [count] cards from the controller's deck.
@immutable
final class const DrawCardsEffect(final int count) extends EffectStep {
  @override
  Map<String, Object?> toJson() => {'kind': 'draw', 'count': count};
}

/// Modifies power of up to [maxTargets] cards matching [target].
@immutable
final class const ModifyPowerEffect({
  required final TargetFilter target,
  required final int delta,
  required final ModifierDuration duration,
  final int maxTargets = 1,
}) extends EffectStep {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'modifyPower',
    'target': target.toJson(),
    'delta': delta,
    'duration': duration.name,
    'maxTargets': maxTargets,
  };
}

/// Modifies effective cost of up to [maxTargets] cards matching [target].
@immutable
final class const ModifyCostEffect({
  required final TargetFilter target,
  required final int delta,
  required final ModifierDuration duration,
  final int maxTargets = 1,
}) extends EffectStep {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'modifyCost',
    'target': target.toJson(),
    'delta': delta,
    'duration': duration.name,
    'maxTargets': maxTargets,
  };
}

/// K.O.s up to [maxTargets] Characters matching [target].
@immutable
final class const KoTargetEffect({
  required final TargetFilter target,
  final int maxTargets = 1,
}) extends EffectStep {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'koTarget',
    'target': target.toJson(),
    'maxTargets': maxTargets,
  };
}

/// Returns up to [maxTargets] Characters matching [target] to owner's hand.
@immutable
final class const BounceToHandEffect({
  required final TargetFilter target,
  final int maxTargets = 1,
}) extends EffectStep {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'bounceToHand',
    'target': target.toJson(),
    'maxTargets': maxTargets,
  };
}

/// Places up to [maxTargets] Characters matching [target] at bottom of deck.
@immutable
final class const BottomDeckEffect({
  required final TargetFilter target,
  final int maxTargets = 1,
}) extends EffectStep {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'bottomDeck',
    'target': target.toJson(),
    'maxTargets': maxTargets,
  };
}

/// Rests up to [maxTargets] active cards matching [target].
@immutable
final class const RestTargetEffect({
  required final TargetFilter target,
  final int maxTargets = 1,
}) extends EffectStep {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'restTarget',
    'target': target.toJson(),
    'maxTargets': maxTargets,
  };
}

/// Sets up to [maxTargets] rested cards matching [target] to Active.
@immutable
final class const SetActiveEffect({
  required final TargetFilter target,
  final int maxTargets = 1,
}) extends EffectStep {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'setActive',
    'target': target.toJson(),
    'maxTargets': maxTargets,
  };
}

/// Adds [count] Energy from the Energy Deck to the Cost Area.
@immutable
final class const AddEnergyEffect({
  required final int count,
  required final bool active,
}) extends EffectStep {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'addEnergy',
    'count': count,
    'active': active,
  };
}

/// Moves up to [count] rested Energy from Cost Area onto a matching target.
@immutable
final class const AttachRestedEnergyEffect({
  required final TargetFilter target,
  required final int count,
}) extends EffectStep {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'attachRestedEnergy',
    'target': target.toJson(),
    'count': count,
  };
}

/// Looks at the top [lookCount] cards, lets controller pick up to 1 matching
/// [filter] to add to hand, and puts the rest at the bottom of the deck.
@immutable
final class const SearchTopDeckEffect({
  required final int lookCount,
  required final TargetFilter filter,
}) extends EffectStep {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'searchTopDeck',
    'lookCount': lookCount,
    'filter': filter.toJson(),
  };
}

/// Trashes [count] cards from the top of [targetOwner]'s Life Area.
@immutable
final class const TrashTopLifeEffect({
  required final TargetOwner targetOwner,
  required final int count,
}) extends EffectStep {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'trashTopLife',
    'targetOwner': targetOwner.name,
    'count': count,
  };
}

/// Adds [count] cards from the top of the controller's deck to their Life Area.
@immutable
final class const RecoverLifeFromDeckEffect(final int count)
    extends EffectStep {
  @override
  Map<String, Object?> toJson() => {'kind': 'recoverLife', 'count': count};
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
  required final TargetFilter target,
  required final CardKeyword keyword,
  required final ModifierDuration duration,
  final int maxTargets = 1,
}) extends EffectStep {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'grantKeyword',
    'target': target.toJson(),
    'keyword': keyword.name,
    'duration': duration.name,
    'maxTargets': maxTargets,
  };
}

/// Returns up to [maxTargets] cards matching [target] from Trash to hand.
@immutable
final class const ReturnFromTrashEffect({
  required final TargetFilter target,
  final int maxTargets = 1,
}) extends EffectStep {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'returnFromTrash',
    'target': target.toJson(),
    'maxTargets': maxTargets,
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
}) extends EffectStep {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'drawThenTrash',
    'drawCount': drawCount,
    'trashCount': trashCount,
  };
}

/// Something of a player that a condition can count.
enum Countable {
  life,
  hand,
  deck,
  trash,
  characters,

  /// All Energy a player has, attached or not, but not the Energy Deck.
  energy,
  activeEnergy,
  restedEnergy;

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
  final bool optional = false,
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
  );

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
