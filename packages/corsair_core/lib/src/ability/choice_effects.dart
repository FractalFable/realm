part of '../ability.dart';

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

  /// The player chooses one of the two ends for all cards, and their order.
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
