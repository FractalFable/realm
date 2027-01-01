part of '../ability.dart';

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
  battledCharacter,

  /// A card has left the Life of a player, by damage or by an effect or its
  /// cost. Nobody is told which one.
  lifeLost;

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
