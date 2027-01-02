import 'ability.dart';
import 'game_state.dart';
import 'match_rules.dart';

/// The cards in play that an effect has hit, for as long as it has not done
/// with them what it does: a player may still have something else happen
/// instead, or has to answer another question before that.
///
/// The cards of a battle are not among them, because [GameState.battle] has
/// them. Those that somebody can still choose are not, either.
List<String> targetedCards(GameState state) {
  if (state.isGameOver) return const [];
  final asking = switch (state.pendingPrompt) {
    SelectTargetsPrompt(:final sourceInstanceId, :final abilityId) ||
    ChooseOptionPrompt(:final sourceInstanceId, :final abilityId) ||
    ArrangeCardsPrompt(
      :final sourceInstanceId,
      :final abilityId,
    ) => (sourceInstanceId, abilityId),
    _ => null,
  };
  final ids = {
    for (final removal in state.pendingRemovals)
      if (removal.effect != null) ...[
        ...removal.targetIds,
        // Its player is still paying for that it stays.
        if (asking case (final source, final ability))
          ...removal.savedBy(source, ability),
        ..._hitBy(removal.remainingEffects),
      ],
    ...switch (state.pendingPrompt) {
      SelectTargetsPrompt(:final pendingEffect, :final remainingEffects) => [
        ?_firstOf(pendingEffect),
        ..._hitBy(remainingEffects),
      ],
      // Where a card lies makes no difference to it.
      final ChooseOptionPrompt prompt when !asksForSpot(prompt) => [
        ?prompt.targetId,
        for (final option in prompt.options) ..._hitBy(option),
        ..._hitBy(prompt.remainingEffects),
      ],
      SelectFromRevealedPrompt(:final remainingEffects) ||
      ArrangeCardsPrompt(:final remainingEffects) => _hitBy(remainingEffects),
      _ => const <String>[],
    },
  };
  return [
    for (final id in ids)
      if (state.findInPlay(id) != null) id,
  ];
}

/// The cards that [steps] are about already, before they happen.
Iterable<String> _hitBy(List<EffectStep> steps) => [
  for (final step in steps) ...[
    ?_firstOf(step),
    if (step
        case TargetedEffect(:final target) ||
            AttachEnergyEffect(:final target) ||
            AttachRestedEnergyEffect(:final target))
      ...?target.chosenIds,
  ],
];

/// The card that was chosen for [step], which needs another one, too.
String? _firstOf(EffectStep step) => switch (step) {
  AttachEnergyEffect(:final targetId) => targetId,
  SwapBasePowerEffect(:final firstId) => firstId,
  _ => null,
};
