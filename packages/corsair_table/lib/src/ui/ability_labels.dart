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
        TrashSelfCost() => 'Trash Self',
        TakeLifeCost(:final count) => 'Take $count Life',
      },
  ];
  if (parts.isEmpty) {
    parts.addAll([
      for (final condition in ability.conditions) conditionLabel(condition),
    ]);
  }
  final base = parts.isEmpty
      ? 'Activate Main'
      : 'Activate (${parts.join(', ')})';
  return alreadyUsed ? '$base · Used' : base;
}

/// A few words for [condition].
String conditionLabel(AbilityCondition condition) => switch (condition) {
  LifeAtMostCondition(:final count) => 'Life <=$count',
  HandAtMostCondition(:final count) => 'Hand <=$count',
  ControlsTraitCondition(:final trait, :final minCount) =>
    minCount > 1 ? '${minCount}x $trait' : trait,
  OpponentCharactersAtLeastCondition(:final count) => 'Opp Chars >=$count',
};
