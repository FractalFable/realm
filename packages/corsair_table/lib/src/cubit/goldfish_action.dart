import 'package:corsair_core/corsair_core.dart';

/// What the opponent in a goldfish match does, who only passes: one of [legal].
GameAction chooseGoldfishAction(GameState state, List<GameAction> legal) {
  final prompt = state.pendingPrompt;
  if (prompt != null) {
    return switch (prompt) {
      ChooseTurnOrderPrompt() => const ChooseTurnOrderAction(goFirst: false),
      MulliganPrompt() => const MulliganAction(keepHand: true),
      LifeTriggerPrompt() => const ResolveLifeTriggerAction(
        activateTrigger: false,
      ),
      ConfirmAbilityPrompt(canRefuse: true) => const ConfirmAbilityAction(
        use: false,
      ),
      ConfirmAbilityPrompt() => const ConfirmAbilityAction(use: true, index: 0),
      ChooseOptionPrompt(:final labels) => ChooseOptionAction(
        labels.length - 1,
      ),
      ArrangeCardsPrompt(:final cards) => ArrangeCardsAction(
        top: [for (final card in cards) card.instanceId],
      ),
      SelectFromRevealedPrompt() => const SelectRevealedCardAction(),
      SelectTargetsPrompt(:final minTargets, :final candidateInstanceIds) =>
        SelectTargetsAction(
          targetInstanceIds: minTargets == 0
              ? const []
              : candidateInstanceIds.take(minTargets).toList(),
        ),
    };
  }

  final battle = state.battle;
  if (battle != null) {
    if (battle.step == .block) {
      return const DeclareBlockerAction();
    }
    if (battle.step == .counter) {
      return const PassCounterStepAction();
    }
  }

  for (final action in legal) {
    if (action is EndMainPhaseAction) {
      return action;
    }
  }
  return legal.last;
}
