part of '../table_cubit.dart';

/// What the player has chosen on the table, and what a tap then does.
mixin _Choosing on _TableSession {
  /// Toggles attach-Energy targeting mode in a phase that allows it.
  void toggleAttachEnergyMode() {
    final current = state;
    if (current is! TableActive || !current.isInteractive) {
      return;
    }
    if (current.attachingEnergy) {
      emit(current.copyWith(attachingEnergy: false, clearErrorBanner: true));
      return;
    }
    if (!current.allows(.attach, _catalog)) {
      return;
    }
    if (current.bottomBoard.activeEnergy <= 0) {
      emit(
        current.copyWith(
          errorBanner: 'No active ${_catalog.words.energy} left.',
          isErrorBrief: true,
        ),
      );
      return;
    }
    emit(
      current.copyWith(
        attachingEnergy: true,
        clearSelectedHand: true,
        clearSelectedAttacker: true,
        clearErrorBanner: true,
      ),
    );
  }

  /// Selects or deselects a card in the viewer's hand.
  void selectHandCard(String? instanceId) {
    final current = state;
    if (current is! TableActive || !current.isInteractive) {
      return;
    }
    final nextId = instanceId == current.selectedHandInstanceId
        ? null
        : instanceId;
    emit(
      current.copyWith(
        selectedHandInstanceId: nextId,
        clearSelectedHand: nextId == null,
        clearSelectedAttacker: true,
        attachingEnergy: false,
        clearErrorBanner: true,
      ),
    );
  }

  /// Selects or deselects a card on the viewer's board, to attack with it or to
  /// use its ability. A Stage can only do the latter.
  void selectAttacker(String? instanceId) {
    final current = state;
    if (current is! TableActive || !current.isInteractive) {
      return;
    }
    final nextId = instanceId == current.selectedAttackerInstanceId
        ? null
        : instanceId;
    emit(
      current.copyWith(
        selectedAttackerInstanceId: nextId,
        clearSelectedAttacker: nextId == null,
        clearSelectedHand: true,
        attachingEnergy: false,
        clearErrorBanner: true,
      ),
    );
  }

  /// Clears any active hand selection, attacker selection, or attach-Energy
  /// mode.
  void clearSelection() {
    final current = state;
    if (current is! TableActive || !current.isInteractive) {
      return;
    }
    if (current.selectedHandInstanceId == null &&
        current.selectedAttackerInstanceId == null &&
        !current.attachingEnergy) {
      return;
    }
    emit(
      current.copyWith(
        clearSelectedHand: true,
        clearSelectedAttacker: true,
        attachingEnergy: false,
        clearErrorBanner: true,
      ),
    );
  }

  /// Handles tapping a board card [instanceId] based on current selection mode:
  /// - Resolves a single-target [SelectTargetsPrompt] if eligible,
  /// - Declares a Blocker during the defender's Block Step,
  /// - Attaches +1 Energy when `attachingEnergy` is active,
  /// - Declares an attack when an attacker is selected and an opponent card is
  ///   tapped, or
  /// - Selects/deselects a card on the viewer's board.
  Future<void> tapBoardTarget(String instanceId) async {
    final current = state;
    if (current is! TableActive || !current.isInteractive) {
      return;
    }

    final viewerSeat = current.projectedState.viewer.seat!;

    // 1. Target selection prompt.
    if (current.projectedState.pendingPrompt
        case VisiblePrompt(:final SelectTargetsPrompt prompt)
        when prompt.player == viewerSeat) {
      if (prompt.candidateInstanceIds.contains(instanceId) &&
          prompt.maxTargets == 1) {
        await submitAction(
          SelectTargetsAction(targetInstanceIds: [instanceId]),
        );
      }
      return;
    }

    // 2. Block Step: tapping one of our active Blockers declares a block.
    final battle = current.projectedState.battle;
    if (battle != null &&
        battle.step == .block &&
        battle.defenderSeat == viewerSeat) {
      final found = current.projectedState.findInPlay(instanceId);
      if (found != null && found.$1 == viewerSeat) {
        final card = found.$2;
        if (current.projectedState.isBlocker(card, _catalog)) {
          await submitAction(
            DeclareBlockerAction(blockerInstanceId: card.instanceId),
          );
        }
      }
      return;
    }

    // 3. Attach Energy mode.
    if (current.attachingEnergy) {
      await submitAction(AttachEnergyAction(targetInstanceId: instanceId));
      return;
    }

    final found = current.projectedState.findInPlay(instanceId);
    if (found == null) {
      return;
    }
    final owner = found.$1;

    // 4. Attack declaration when an attacker is already selected.
    final attackerId = current.selectedAttackerInstanceId;
    if (attackerId != null) {
      if (instanceId == attackerId) {
        selectAttacker(null);
        return;
      }
      if (owner != viewerSeat) {
        // A chosen Stage is there for its ability. It never attacks.
        final chosen = current.projectedState.findInPlay(attackerId)?.$2;
        if (chosen != null && _catalog.require(chosen.cardId).type == .stage) {
          return;
        }
        await submitAction(
          DeclareAttackAction(
            attackerInstanceId: attackerId,
            targetInstanceId: instanceId,
          ),
        );
        return;
      }
      // Tapped another friendly card: switch the selection.
      selectAttacker(instanceId);
      return;
    }

    // 5. Default: select a friendly card, to attack or to use its ability.
    if (owner == viewerSeat && current.isViewerMainPhase) {
      selectAttacker(instanceId);
    }
  }

  /// Activates an `[Activate: Main]` ability on [sourceId].
  Future<void> activateAbility(String sourceId, String abilityId) =>
      submitAction(
        ActivateAbilityAction(sourceInstanceId: sourceId, abilityId: abilityId),
      );

  /// Ends the phase that the viewer's turn is in, which often ends the turn.
  Future<void> endTurn() => submitAction(const EndMainPhaseAction());

  /// Concedes the active match.
  Future<void> concede() => submitAction(const ConcedeAction());
}
