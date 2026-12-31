part of '../ability.dart';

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
