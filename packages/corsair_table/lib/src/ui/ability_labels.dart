import 'package:corsair_core/corsair_core.dart';

/// The text of the button that uses an [Activate: Main] [ability].
String activateMainLabel(
  CardAbility ability, {
  required String resourceLabel,
  required bool alreadyUsed,
}) {
  final parts = [
    if (ability.energyRequired > 0) '$resourceLabel x${ability.energyRequired}',
    for (final cost in ability.costs)
      switch (cost) {
        RestEnergyCost(:final amount) => 'Rest $amount $resourceLabel',
        RestSelfCost() => 'Rest Self',
        TrashFromHandCost(:final count) => 'Trash $count Hand',
        ReturnEnergyCost(:final amount) => 'Return $amount $resourceLabel',
        CardsCost(:final kind, :final count) => switch (kind) {
          .moveCards => 'Move $count',
          .restCards => 'Rest $count',
          .koCards => 'K.O. $count',
          .revealFromHand => 'Show $count Hand',
        },
        TrashSelfCost() => 'Trash Self',
        TakeLifeCost(:final count) => 'Take $count Life',
      },
  ];
  if (parts.isEmpty) {
    parts.addAll([
      for (final condition in ability.conditions)
        conditionLabel(condition, resourceLabel: resourceLabel),
    ]);
  }
  final base = parts.isEmpty
      ? 'Activate Main'
      : 'Activate (${parts.join(', ')})';
  return alreadyUsed ? '$base · Used' : base;
}

/// The title above the choice of targets for [effect].
String targetTitle(EffectStep effect, {required String resourceLabel}) =>
    switch (effect) {
      ReturnEnergyEffect(:final amount) =>
        'Return $resourceLabel ($amount to go)',
      PlayCardEffect(chosenId: _?) => 'Choose who makes room',
      PlayCardEffect() => 'Play a card',
      RevealFromHandEffect() => 'Show a card',
      MoveCardsEffect(:final target, to: .trash)
          when target.zone == .hand && target.owner == .self =>
        'Trash from hand',
      _ => 'Target Selection',
    };

/// A few words for [condition].
String conditionLabel(
  AbilityCondition condition, {
  required String resourceLabel,
}) => switch (condition) {
  LifeAtMostCondition(:final count) => 'Life <=$count',
  HandAtMostCondition(:final count) => 'Hand <=$count',
  ControlsTraitCondition(:final trait, :final minCount) =>
    minCount > 1 ? '${minCount}x $trait' : trait,
  OpponentCharactersAtLeastCondition(:final count) => 'Opp Chars >=$count',
  YourTurnCondition() => 'Your Turn',
  OpponentTurnCondition() => "Opponent's Turn",
  PlayedThisTurnCondition() => 'Played This Turn',
  TurnCondition(:final min, :final max) => 'Turn${_range(min, max)}',
  CountCondition(:final of, :final owner, :final min, :final max) =>
    '${switch (owner) {
      .self => '',
      .opponent => 'Opp ',
      .any => 'Both ',
    }}${_countableLabel(of, resourceLabel)}${_range(min, max)}',
  CompareCountCondition(
    :final of,
    :final minDifference,
    :final maxDifference,
  ) =>
    '${_countableLabel(of, resourceLabel)} vs Opp'
        '${_range(minDifference, maxDifference, signed: true)}',
  MatchingCardsCondition(:final filter, :final min, :final max) =>
    '${_filterLabel(filter)}${min == 1 && max == null ? '' : _range(min, max)}',
  AnyOfCondition(:final conditions) =>
    conditions
        .map((c) => conditionLabel(c, resourceLabel: resourceLabel))
        .join(' or '),
};

String _range(int? min, int? max, {bool signed = false}) {
  String number(int value) => signed && value > 0 ? '+$value' : '$value';
  return switch ((min, max)) {
    (final int a, final int b) when a == b => ' =${number(a)}',
    (final int a, final int b) => ' ${number(a)} to ${number(b)}',
    (final int a, null) => ' >=${number(a)}',
    (null, final int b) => ' <=${number(b)}',
    (null, null) => '',
  };
}

String _countableLabel(Countable of, String resourceLabel) => switch (of) {
  .life => 'Life',
  .hand => 'Hand',
  .deck => 'Deck',
  .trash => 'Trash',
  .characters => 'Characters',
  .energy => resourceLabel,
  .activeEnergy => 'Active $resourceLabel',
  .restedEnergy => 'Rested $resourceLabel',
  .attachedEnergy => 'Attached $resourceLabel',
};

String _filterLabel(TargetFilter filter) {
  final names = filter.names.isNotEmpty
      ? filter.names
      : {?filter.requiredTrait, ...filter.anyTraits, ?filter.traitContains};
  return [
    if (filter.owner == .opponent) 'Opp',
    if (filter.mustBeRested) 'Rested',
    if (filter.mustBeActive) 'Active',
    if (names.isNotEmpty) names.join(' or '),
    switch (filter.zone) {
      .leader => 'Leader',
      .trash => 'in Trash',
      _ => 'in Play',
    },
  ].join(' ');
}
