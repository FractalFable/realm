part of '../game_engine.dart';

/// Whether an ability can be paid, and paying for it.
extension _Costs on GameEngine {
  RuleError? _canPayCosts(
    MatchView state,
    PlayerSeat actor,
    CardInstance source,
    List<AbilityCost> costs, {
    String? saves,
  }) {
    final board = state.boardOf(actor);
    var neededActiveEnergy = 0;
    var neededAnyEnergy = 0;
    var attachedEnergy = 0;
    var neededHandTrash = 0;
    var neededLife = 0;
    for (final cost in costs) {
      final step = switch (cost) {
        TakeLifeCost() => _fromOwnLife(1, .hand, orBottom: false),
        CardsCost(:final step) => step,
        _ => null,
      };
      if (step != null && _isForbidden(state, actor, source.instanceId, step)) {
        return const RuleError(
          code: .abilityUnavailable,
          message: 'Effects cannot add Life cards to the hand now.',
        );
      }
      switch (cost) {
        case RestEnergyCost(:final amount):
          neededActiveEnergy += amount;
        case RestSelfCost():
          if (source.rested) {
            return const RuleError(
              code: .abilityUnavailable,
              message: 'Card is already rested.',
            );
          }
          if (state.hasKeyword(source, .cannotBeRested, catalog)) {
            return const RuleError(
              code: .abilityUnavailable,
              message: 'An effect keeps this card from being rested.',
            );
          }
        case TrashFromHandCost(:final count, :final filter):
          neededHandTrash += count;
          if (filter != null &&
              state
                      .findTargets(
                        actor,
                        filter,
                        catalog,
                        sourceInstanceId: source.instanceId,
                      )
                      .length <
                  count) {
            return const RuleError(
              code: .abilityUnavailable,
              message: 'No matching card in hand to pay ability cost.',
            );
          }
        case ReturnEnergyCost(:final amount, detaches: true):
          if ([
                board.leader,
                ...board.characters,
              ].fold(0, (sum, card) => sum + card.attachedEnergy) <
              amount) {
            return const RuleError(
              code: .insufficientEnergy,
              message: 'Not enough Energy on cards to pay ability cost.',
            );
          }
        case ReturnEnergyCost(:final amount, activeOnly: true):
          neededActiveEnergy += amount;
        case ReturnEnergyCost(:final amount, :final isChosen):
          neededAnyEnergy += amount;
          if (isChosen) {
            attachedEnergy = [
              board.leader,
              ...board.characters,
            ].fold(0, (sum, card) => sum + card.attachedEnergy);
          }
        case CardsCost(:final step, :final count)
            when step is MoveCardsEffect && step.fromPile:
          if ((step.target.zone == .life ? board.lifeCount : board.deckCount) <
              count) {
            return const RuleError(
              code: .abilityUnavailable,
              message: 'Not enough cards on the pile to pay ability cost.',
            );
          }
        case CardsCost(:final step, :final count, :final orEnergy):
          final cards = _payable(
            state,
            actor,
            source,
            costs,
            step,
            saves: saves,
          ).length;
          if (orEnergy && cards < count) {
            neededActiveEnergy += count - cards;
          } else if (cards < count) {
            return const RuleError(
              code: .abilityUnavailable,
              message: 'Not enough matching cards to pay ability cost.',
            );
          }
        case TrashSelfCost():
          if (source.instanceId == saves) {
            return const RuleError(
              code: .abilityUnavailable,
              message: 'A card cannot be trashed to keep itself in play.',
            );
          }
          if (state.findInPlay(source.instanceId) == null) {
            return const RuleError(
              code: .cardNotFound,
              message: 'Source card is not in play.',
            );
          }
        case TakeLifeCost():
          neededLife += cost.countWith(board.lifeCount);
        case TrashLifeCost():
          neededLife += cost.countWith(board.lifeCount);
        case AttachEnergyCost(:final step):
          if (step.from == .activeEnergy && step.owner == .self) {
            neededActiveEnergy += step.count;
          }
          final targets = _attachTargets(
            state,
            actor,
            step,
            source.instanceId,
            step.count,
          );
          // A card that is trashed to pay is gone before the choice.
          if (costs.any((c) => c is TrashSelfCost)) {
            targets.remove(source.instanceId);
          }
          if (targets.isEmpty) {
            return const RuleError(
              code: .insufficientEnergy,
              message: 'Not enough Energy, or no card to attach it to.',
            );
          }
        case TurnLifeCost(:final count, :final faceUp, :final orBottom):
          if (_turnable(
            board,
            count,
            faceUp: faceUp,
            orBottom: orBottom,
          ).isEmpty) {
            return const RuleError(
              code: .abilityUnavailable,
              message: 'The top Life cards cannot be turned that way.',
            );
          }
      }
    }

    if (board.activeEnergy < neededActiveEnergy) {
      return const RuleError(
        code: .insufficientEnergy,
        message: 'Not enough active Energy to pay ability cost.',
      );
    }
    if (board.activeEnergy + board.restedEnergy + attachedEnergy <
        neededAnyEnergy) {
      return const RuleError(
        code: .insufficientEnergy,
        message: 'Not enough Energy in Cost Area for Return-Energy cost.',
      );
    }
    if (board.handCount < neededHandTrash) {
      return const RuleError(
        code: .abilityUnavailable,
        message: 'Not enough cards in hand to pay ability cost.',
      );
    }
    if (board.lifeCount < neededLife) {
      return const RuleError(
        code: .abilityUnavailable,
        message: 'Not enough Life cards to pay ability cost.',
      );
    }
    return null;
  }

  GameState _payCosts(
    GameState state,
    PlayerSeat actor,
    CardInstance source,
    List<AbilityCost> costs,
  ) {
    // What an earlier ability has moved is not about this one.
    var next = state.copyWith(moved: 0);
    // Rested Energy can still be returned, but not the other way around.
    for (final cost in [
      ...costs.whereType<RestEnergyCost>(),
      ...costs.where((cost) => cost is! RestEnergyCost),
    ]) {
      switch (cost) {
        case RestEnergyCost(:final amount, orMore: false):
          final b = next.boardOf(actor);
          next = next.withBoard(
            actor,
            b.copyWith(
              activeEnergy: b.activeEnergy - amount,
              restedEnergy: b.restedEnergy + amount,
            ),
          );
        case RestSelfCost():
          next = _rest(next, actor, source.instanceId, effectOf: actor);
        case TrashFromHandCost() ||
            CardsCost() ||
            AttachEnergyCost() ||
            RestEnergyCost(orMore: true) ||
            TurnLifeCost(orBottom: true) ||
            TakeLifeCost(orBottom: true) ||
            TrashLifeCost() ||
            ReturnEnergyCost(isChosen: true):
          break; // See [_chosenCosts].
        case ReturnEnergyCost(:final amount, :final activeOnly):
          final b = next.boardOf(actor);
          final fromRested = activeOnly ? 0 : min(amount, b.restedEnergy);
          final fromActive = amount - fromRested;
          next = next.withBoard(
            actor,
            b.copyWith(
              restedEnergy: b.restedEnergy - fromRested,
              activeEnergy: b.activeEnergy - fromActive,
              energyDeck: b.energyDeck + amount,
            ),
          );
          next = _reactToEnergy(next, actor, amount, effectOf: actor);
        case TrashSelfCost():
          final before = next;
          next = next.boardOf(actor).stage?.instanceId == source.instanceId
              ? _moveCards(next, [source.instanceId], .trash)
              : _removeCharacterToTrash(next, actor, source.instanceId);
          next = _reactToLeaving(before, next, effectOf: actor);
        case TurnLifeCost(:final count, :final faceUp):
          next = _turnLife(next, actor, count, faceUp: faceUp);
        case TakeLifeCost():
          final b = next.boardOf(actor);
          final count = cost.countWith(b.life.length);
          final taken = b.life.sublist(0, count);
          final before = next;
          next = next.withBoard(
            actor,
            _putAll(
              b.copyWith(life: b.life.sublist(count)),
              taken,
              (card) => _handFromLife(before, actor, card),
            ),
          );
          next = _reactToLifeLost(before, next, taken, effectOf: actor);
          if (taken.any((c) => _handFromLife(before, actor, c) == .hand)) {
            next = _reactToLifeInHand(next, actor, effectOf: actor);
          }
      }
    }
    return next;
  }

  /// The part of [costs] that the player has to choose, as steps before the
  /// effects.
  ///
  /// Asked before anything is paid. If [effects] are about the cards that pay,
  /// the engine tells them which ones those are.
  List<EffectStep> _chosenCosts(
    MatchView state,
    PlayerSeat actor,
    CardInstance source,
    List<AbilityCost> costs, {
    required List<EffectStep> effects,
    String? saves,
  }) {
    if (costs.isEmpty) {
      return const [];
    }
    late final countsCards = areAboutPaidCards(effects);
    EffectStep fixed(CardsCost cost) {
      final ids = _payable(
        state,
        actor,
        source,
        costs,
        cost.step,
        saves: saves,
      );
      final target = TargetFilter(
        owner: cost.target.owner,
        zone: cost.target.zone,
        orZone: cost.target.orZone,
        onlyIds: ids.toSet(),
      );
      return cost.orMore
          ? PayOrMoreEffect(cost.on(target), maxTargets: ids.length)
          : countsCards
          ? PayOrMoreEffect(cost.on(target), maxTargets: cost.count)
          : cost.stepOn(target);
    }

    return [
      for (final cost in costs)
        ...switch (cost) {
          TrashFromHandCost(:final count, :final filter, :final orMore) => [
            fixed(
              CardsCost(
                kind: .moveCards,
                target: filter ?? const TargetFilter(owner: .self, zone: .hand),
                count: count,
                orMore: orMore,
              ),
            ),
          ],
          CardsCost(:final step)
              when step is MoveCardsEffect && step.fromPile =>
            [step],
          CardsCost() => [fixed(cost)],
          TakeLifeCost(orBottom: true) => [
            _fromOwnLife(
              cost.countWith(state.boardOf(actor).lifeCount),
              .hand,
              orBottom: true,
            ),
          ],
          TrashLifeCost(:final orBottom) => [
            _fromOwnLife(
              cost.countWith(state.boardOf(actor).lifeCount),
              .trash,
              orBottom: orBottom,
            ),
          ],
          AttachEnergyCost(:final step) => [step],
          RestEnergyCost(:final amount, orMore: true) => [
            RestEnergyCardsEffect(count: amount, owner: .self, orMore: true),
          ],
          TurnLifeCost(:final count, :final faceUp, orBottom: true) => [
            TurnLifeEffect(faceUp: faceUp, count: count, orBottom: true),
          ],
          ReturnEnergyCost(
            :final amount,
            :final orMore,
            :final detaches,
            isChosen: true,
          ) =>
            [ReturnEnergyEffect(amount, orMore: orMore, detaches: detaches)],
          _ => const <EffectStep>[],
        },
    ];
  }

  /// The cards that can pay for [step], one of [costs].
  List<String> _payable(
    MatchView state,
    PlayerSeat actor,
    CardInstance source,
    List<AbilityCost> costs,
    TargetedEffect step, {
    String? saves,
  }) {
    // Another cost may use this card first.
    final usesSelf = costs.any(
      (c) =>
          c is TrashSelfCost || c is RestSelfCost && step is RestTargetEffect,
    );
    return [
      for (final id in _candidates(state, actor, step, source.instanceId))
        // A card that leaves play to pay cannot be what the ability keeps there.
        if ((!usesSelf || id != source.instanceId) &&
            (id != saves ||
                step is RestTargetEffect ||
                step is ModifyPowerEffect))
          id,
    ];
  }
}
