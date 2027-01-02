part of '../solo_bot.dart';

/// Whether an ability is worth its cost.
extension _BotAbilities on SoloBot {
  /// [spareEnergy] is what the ability may rest, or `null` for all there is.
  ActivateAbilityAction? _chooseBestAbility(
    GameState state,
    PlayerSeat seat,
    List<GameAction> legal, {
    required bool prePlayOnly,
    int? spareEnergy,
  }) {
    final board = state.boardOf(seat);
    final opp = state.boardOf(seat.opponent);
    ActivateAbilityAction? best;
    var bestScore = 0;

    for (final action in legal) {
      if (action is! ActivateAbilityAction) {
        continue;
      }
      final found = state.findInPlay(action.sourceInstanceId);
      if (found == null) {
        continue;
      }
      final def = catalog.require(found.$2.cardId);
      CardAbility? ability;
      for (final candidate in def.abilitiesFor(.activateMain)) {
        if (candidate.id == action.abilityId) {
          ability = candidate;
          break;
        }
      }
      if (ability == null) {
        continue;
      }
      // Guard against infinite loops on custom zero-cost repeatable abilities.
      if (!ability.oncePerTurn && ability.costs.isEmpty) {
        continue;
      }

      final hasRestEnergyCost = ability.costs.any((c) => c is RestEnergyCost);
      if (spareEnergy != null &&
          ability.costs.whereType<RestEnergyCost>().fold(
                0,
                (sum, cost) => sum + cost.amount,
              ) >
              spareEnergy) {
        continue;
      }
      final steps = _stepsNow(
        state,
        seat,
        action.sourceInstanceId,
        def,
        ability.effects,
      );
      final hasCostReduction = steps.any(
        (e) => e is ModifyCostEffect && e.delta < 0,
      );
      if (prePlayOnly) {
        // Before playing cards, run 0-Energy abilities or cost-reduction setup
        // when we have a cost-based K.O. card in hand we can still afford.
        final isCostSetup =
            hasCostReduction &&
            opp.characters.isNotEmpty &&
            _hasAffordableCostKoAfter(state, seat, ability.costs);
        if (hasRestEnergyCost && !isCostSetup) {
          continue;
        }
        if (ability.costs.any(
          (c) => c is ReturnEnergyCost || c is TakeLifeCost,
        )) {
          continue;
        }
        if (_isEnergyBetterLater(state, seat, steps, legal)) {
          continue;
        }
      }

      if (!_isAbilityWorthActivating(state, seat, found.$2, ability)) {
        continue;
      }

      var score = 1000;
      if (hasCostReduction) {
        score += 2500;
      }
      if (steps.any((e) => e is SetActiveEffect)) {
        score += 3000;
      }
      if (steps.any((e) => e is RestTargetEffect)) {
        score += 2200;
      }
      if (steps.any((e) => e is ModifyPowerEffect)) {
        score += 1500;
      }
      if (board.activeEnergy == 0 && !hasRestEnergyCost) {
        score += 500;
      }

      if (score > bestScore) {
        bestScore = score;
        best = action;
      }
    }
    return best;
  }

  /// What happens when [seat] plays [card], if no effect keeps it from that.
  List<CardAbility> _onPlayOf(
    GameState state,
    PlayerSeat seat,
    CardDefinition card,
  ) => state.losesOnPlay(seat, card, catalog)
      ? const []
      : card.abilitiesFor(.onPlay);

  bool _hasAffordableCostKoAfter(
    GameState state,
    PlayerSeat seat,
    List<AbilityCost> costs,
  ) {
    final board = state.boardOf(seat);
    var energySpent = 0;
    for (final cost in costs) {
      if (cost is RestEnergyCost) {
        energySpent += cost.amount;
      }
    }
    final remainingEnergy = board.activeEnergy - energySpent;
    for (final card in board.hand) {
      final def = catalog.of(card);
      if (state.playCost(seat, card, catalog) > remainingEnergy) {
        continue;
      }
      for (final ability in _onPlayOf(state, seat, def)) {
        for (final step in ability.effects) {
          if (step is KoTargetEffect && step.target.maxCost != null) {
            return true;
          }
        }
      }
    }
    return false;
  }

  bool _areCostsWorthwhile(
    GameState state,
    PlayerSeat seat,
    List<AbilityCost> costs,
  ) {
    final board = state.boardOf(seat);
    final pushingLethal = state.boardOf(seat.opponent).life.length <= 1;

    for (final cost in costs) {
      switch (cost) {
        case TakeLifeCost(:final all, :final count) ||
            TrashLifeCost(:final all, :final count):
          if ((all ? 0 : board.life.length - count) < 2 && !pushingLethal) {
            return false;
          }
        // It is rested then, but not lost.
        case ReturnEnergyCost(detaches: true):
          break;
        case ReturnEnergyCost(:final amount):
          if (board.activeEnergy + board.restedEnergy - amount < 4 &&
              !pushingLethal &&
              board.energyDeck + amount > _energyBackEachTurn(board)) {
            return false;
          }
        case TrashFromHandCost(:final count):
          if (board.hand.length <= count) {
            return false;
          }
        case CardsCost(:final target, :final count)
            when target.owner != .opponent:
          final owned = target.zone == .hand ? board.hand : board.characters;
          if (cost.kind != .restCards &&
              cost.kind != .revealFromHand &&
              cost.kind != .modifyPower &&
              target.zone != .trash &&
              owned.length <= count) {
            return false;
          }
        case RestEnergyCost() ||
            RestSelfCost() ||
            TrashSelfCost() ||
            AttachEnergyCost() ||
            CardsCost() ||
            TurnLifeCost():
          break;
      }
    }
    return true;
  }

  /// The most Energy that [board] gets in each turn without paying for it.
  int _energyBackEachTurn(PlayerBoardState board) {
    var energy = 0;
    for (final phase in catalog.rules.turn.phases.values) {
      for (final step in phase.auto) {
        if (step.kind == .gainEnergy) {
          energy += step.count;
        }
      }
    }
    for (final card in [board.leader, ...board.characters, ?board.stage]) {
      for (final ability in catalog.of(card).abilities) {
        if (ability.trigger == .activateMain &&
            ability.oncePerTurn &&
            ability.costs.isEmpty) {
          energy += _energyAdded(ability.effects);
        }
      }
    }
    return energy;
  }

  /// Whether an ability that adds the Energy of [steps] brings more once cards
  /// that return Energy are played, and lets nothing bigger be played now.
  bool _isEnergyBetterLater(
    GameState state,
    PlayerSeat seat,
    List<EffectStep> steps,
    List<GameAction> legal,
  ) {
    final board = state.boardOf(seat);
    if (_energyAdded(steps) <= board.energyDeck) {
      return false;
    }
    final activeNow = steps.fold(
      0,
      (sum, step) => switch (step) {
        AddEnergyEffect(owner: .self, active: true, :final count) =>
          sum + count,
        _ => sum,
      },
    );
    final playable = {
      for (final action in legal)
        if (action is PlayCardAction) action.handInstanceId,
    };
    var returns = false;
    for (final card in board.hand) {
      final def = catalog.of(card);
      final cost = state.playCost(seat, card, catalog);
      if (def.type == .character &&
          cost > board.activeEnergy &&
          cost <= board.activeEnergy + min(activeNow, board.energyDeck)) {
        return false;
      }
      returns =
          returns ||
          playable.contains(card.instanceId) &&
              _onPlayOf(state, seat, def).any(
                (ability) =>
                    ability.costs.any((cost) => cost is ReturnEnergyCost) &&
                    _isAbilityWorthActivating(state, seat, card, ability),
              );
    }
    return returns;
  }

  bool _isAbilityWorthActivating(
    GameState state,
    PlayerSeat seat,
    CardInstance source,
    CardAbility ability,
  ) =>
      ability.effects.any((step) => step is WinMatchEffect) ||
      _givesExtraTurn(state, seat, ability.effects) &&
          _isTurnWorthIt(state, seat, source.instanceId) ||
      _areCostsWorthwhile(state, seat, ability.costs) &&
          _isEffectListBeneficial(
            state,
            seat,
            _stepsNow(
              state,
              seat,
              source.instanceId,
              catalog.of(source),
              ability.effects,
            ),
            sourceInstanceId: source.instanceId,
            allowInBattle: false,
          );

  bool _isEffectListBeneficial(
    GameState state,
    PlayerSeat seat,
    List<EffectStep> effects, {
    required String sourceInstanceId,
    required bool allowInBattle,
  }) {
    final board = state.boardOf(seat);
    final opp = state.boardOf(seat.opponent);
    var anyBeneficial = false;

    for (final step in effects) {
      switch (step) {
        case DrawCardsEffect(:final count):
          if (board.deck.length <= count + 2) {
            return false;
          }
          anyBeneficial = true;
        case DrawThenTrashEffect(:final drawCount):
          if (board.deck.length <= drawCount + 2) {
            return false;
          }
          anyBeneficial = anyBeneficial || drawCount > 0;
        case RecoverLifeFromDeckEffect(:final count):
          if (board.deck.length <= count + 2) {
            return false;
          }
          anyBeneficial = true;
        case AddEnergyEffect():
          if (board.energyDeck > 0) {
            anyBeneficial = true;
          }
        case TrashTopLifeEffect(:final targetOwner):
          if (targetOwner == .opponent && opp.life.isNotEmpty) {
            anyBeneficial = true;
          }
        case TrashDownToEffect(:final count, :final life, :final owner):
          if (owner == .opponent &&
              (life ? opp.life : opp.hand).length > count) {
            anyBeneficial = true;
          }
        case RevealTopDeckEffect(life: true):
          if (board.life.isNotEmpty) {
            anyBeneficial = true;
          }
        case SearchTopDeckEffect() ||
            RevealTopDeckEffect() ||
            ArrangeCardsEffect():
          if (board.deck.length > 3) {
            anyBeneficial = true;
          }
        case KoAllEffect():
          final oppHits = _koHits(
            state,
            seat,
            step,
            opp.characters,
            sourceInstanceId,
          );
          final selfHits = _koHits(
            state,
            seat,
            step,
            board.characters,
            sourceInstanceId,
          );
          if (oppHits > selfHits) {
            anyBeneficial = true;
          }
        case GrantKeywordEffect(:final keyword) when keyword.isOfLeader:
          anyBeneficial = anyBeneficial || _isRuleUseful(state, seat, step);
        case GrantKeywordEffect(orEnergy: true)
            when state.energyToKeep(seat.opponent) > 0:
          anyBeneficial = true;
        case GrantKeywordEffect(:final target) ||
            ReturnFromTrashEffect(:final target):
          if (_hasMatchingTarget(
            state,
            seat,
            target,
            effect: step,
            sourceInstanceId: sourceInstanceId,
          )) {
            anyBeneficial = true;
          }
        case PlayFromTrashEffect():
          if (_findsUse(state, seat, step.asPlayCard, sourceInstanceId)) {
            anyBeneficial = true;
          }
        case KoTargetEffect(:final target) ||
            BounceToHandEffect(:final target) ||
            BottomDeckEffect(:final target):
          if (_hasMatchingTarget(
            state,
            seat,
            target,
            effect: step,
            sourceInstanceId: sourceInstanceId,
          )) {
            anyBeneficial = true;
          }
        case RestTargetEffect(:final target):
          if (target.owner != .self &&
              (allowInBattle || _hasActiveAttacker(state, seat)) &&
              _hasMatchingTarget(
                state,
                seat,
                target,
                effect: step,
                sourceInstanceId: sourceInstanceId,
              )) {
            anyBeneficial = true;
          }
        case SetActiveEffect(:final target):
          if (state.turnNumber >= catalog.rules.firstAttackTurn &&
              _hasRestedAttackerMatching(
                state,
                seat,
                target,
                sourceInstanceId: sourceInstanceId,
              )) {
            anyBeneficial = true;
          }
        case ModifyPowerEffect(:final target, :final delta):
          if (delta > 0) {
            if (allowInBattle || _hasActiveAttacker(state, seat)) {
              anyBeneficial = true;
            }
          } else if (_hasMatchingTarget(
            state,
            seat,
            target,
            effect: step,
            sourceInstanceId: sourceInstanceId,
          )) {
            anyBeneficial = true;
          }
        case ModifyCostEffect(:final target, :final delta):
          if (delta < 0 &&
              _hasMatchingTarget(
                state,
                seat,
                target,
                effect: step,
                sourceInstanceId: sourceInstanceId,
              )) {
            anyBeneficial = true;
          }
        case AttachEnergyEffect(owner: .self || .any, :final from):
          if (from != .attachedEnergy &&
              board.activeEnergy + board.restedEnergy > 0 &&
              _hasActiveAttacker(state, seat)) {
            anyBeneficial = true;
          }
        case AttachEnergyEffect(owner: .opponent, :final from):
          // What is attached cannot pay in the opponent's next turn.
          if (from != .attachedEnergy &&
              opp.activeEnergy + opp.restedEnergy > 0) {
            anyBeneficial = true;
          }
        case RedirectAttackEffect(:final target):
          if (_shieldFor(state, seat, target, sourceInstanceId) != null) {
            anyBeneficial = true;
          }
        case ActivateEventEffect(:final target):
          if (_hasMatchingTarget(
            state,
            seat,
            target,
            sourceInstanceId: sourceInstanceId,
          )) {
            anyBeneficial = true;
          }
        case WinMatchEffect():
          return true;
        case DealDamageEffect(:final owner, :final count):
          if (owner == .opponent) {
            anyBeneficial = true;
          } else if (board.life.length < count) {
            return false;
          }
        case AttachRestedEnergyEffect():
          if (board.restedEnergy > 0 && _hasActiveAttacker(state, seat)) {
            anyBeneficial = true;
          }
        case UseLifeTriggerEffect():
          anyBeneficial =
              anyBeneficial ||
              switch (_bestLifeTrigger(state, seat, step, sourceInstanceId)) {
                SelectTargetsAction(targetInstanceIds: []) => false,
                _ => true,
              };
        case MoveCardsEffect() || PlayCardEffect():
          if (_findsUse(state, seat, step, sourceInstanceId)) {
            anyBeneficial = true;
          }
        case SetEnergyActiveEffect():
          if (board.restedEnergy > 0) {
            anyBeneficial = true;
          }
        case ConditionalEffect() ||
            TrashFaceUpLifeEffect() ||
            UseAbilityEffect() ||
            RevealFromHandEffect() ||
            TurnLifeEffect() ||
            ChooseOneEffect() ||
            MayDoEffect() ||
            SetBasePowerEffect() ||
            PutOffEffect() ||
            OpponentDoesEffect() ||
            ExtraTurnEffect() ||
            RevealHandEffect() ||
            SwapBasePowerEffect() ||
            WithTargetEffect() ||
            PayOrMoreEffect() ||
            ReturnEnergyEffect(owner: .self || .any):
          break;
        case ForbidEffect(what: .block, :final filter?):
          if (filter.owner != .self &&
              opp.characters.any((c) => state.canBlock(c, catalog))) {
            anyBeneficial = true;
          }
        case ForbidEffect(what: .play, :final filter?):
          if (filter.owner != .self) {
            anyBeneficial = true;
          }
        // The price of what else the ability does.
        case ForbidEffect() || GuessTopDeckEffect() || ModifyCounterEffect():
          break;
        case CardRuleEffect():
          break;
        case RestEnergyCardsEffect(:final owner):
          if (owner == .opponent && opp.activeEnergy > 0) {
            anyBeneficial = true;
          }
        case ReturnEnergyEffect(owner: .opponent):
          if (opp.totalEnergy > opp.energyDeck) {
            anyBeneficial = true;
          }
      }
    }
    return anyBeneficial;
  }

  /// Whether [effect], which moves or plays cards, finds one and helps [seat].
  bool _findsUse(
    GameState state,
    PlayerSeat seat,
    EffectStep effect,
    String sourceInstanceId,
  ) => switch (effect) {
    PlayCardEffect(:final target) =>
      state
          .findTargets(
            seat,
            target,
            catalog,
            sourceInstanceId: sourceInstanceId,
          )
          .any((id) => _isWorthRoom(state, seat, id)),
    MoveCardsEffect(:final target, :final to) =>
      (target.owner == .opponent ||
              target.zone == .trash ||
              to.isLife && target.zone != .character) &&
          _hasMatchingTarget(
            state,
            seat,
            target,
            effect: effect,
            sourceInstanceId: sourceInstanceId,
          ),
    _ => false,
  };

  /// Whether [seat] gains by having the card [id] played for free, though on a
  /// full board one of their Characters makes room for it.
  bool _isWorthRoom(GameState state, PlayerSeat seat, String id) {
    final board = state.boardOf(seat);
    if (board.characters.length < catalog.rules.maxCharacters) return true;
    final card = [
      ...board.hand,
      ...board.trash,
      ...board.deck,
      ...board.life,
    ].where((card) => card.instanceId == id).firstOrNull;
    // A Stage needs no room there.
    if (card == null || catalog.of(card).type != .character) return true;
    return catalog.rules.fullBoard == .replace &&
        board.characters.any((own) => _printedWorth(own) < _printedWorth(card));
  }

  bool _hasRestedAttackerMatching(
    GameState state,
    PlayerSeat seat,
    TargetFilter filter, {
    required String sourceInstanceId,
  }) {
    final board = state.boardOf(seat);
    for (final char in board.characters) {
      if (!char.rested) {
        continue;
      }
      if (state.waitsToAttack(char, catalog)) {
        continue;
      }
      if (_matchesFilter(
        state,
        seat,
        char,
        filter,
        sourceInstanceId: sourceInstanceId,
      )) {
        return true;
      }
    }
    return false;
  }

  /// Whether there is a card that fits [filter], and that does not resist
  /// [effect].
  bool _hasMatchingTarget(
    GameState state,
    PlayerSeat controller,
    TargetFilter filter, {
    required String sourceInstanceId,
    EffectStep? effect,
  }) => state
      .findTargets(
        controller,
        filter,
        catalog,
        sourceInstanceId: sourceInstanceId,
      )
      .any((id) {
        final found = state.findInPlay(id);
        return found == null ||
            effect == null ||
            !state.resists(
              found.$1,
              found.$2,
              effect,
              controller,
              catalog,
              sourceInstanceId: sourceInstanceId,
            );
      });

  /// How many of [cards] would fall to [effect] of [controller].
  int _koHits(
    GameState state,
    PlayerSeat controller,
    KoAllEffect effect,
    List<CardInstance> cards,
    String sourceInstanceId,
  ) {
    final ids = state.findTargets(
      controller,
      effect.target,
      catalog,
      sourceInstanceId: sourceInstanceId,
    );
    return [
      for (final id in ids)
        if (state.findInPlay(id) case (final owner, final card)
            when cards.contains(card) &&
                !state.hasKeyword(card, .steadfast, catalog) &&
                !state.resists(
                  owner,
                  card,
                  effect,
                  controller,
                  catalog,
                  sourceInstanceId: sourceInstanceId,
                ))
          id,
    ].length;
  }

  bool _matchesFilter(
    GameState state,
    PlayerSeat owner,
    CardInstance card,
    TargetFilter filter, {
    required String sourceInstanceId,
  }) => state.matchesFilter(
    owner,
    card,
    filter,
    catalog,
    sourceInstanceId: sourceInstanceId,
  );
}

int _energyAdded(List<EffectStep> effects) => effects.fold(
  0,
  (sum, step) => switch (step) {
    AddEnergyEffect(owner: .self, :final count) => sum + count,
    _ => sum,
  },
);
