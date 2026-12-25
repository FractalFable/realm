import 'ability.dart';
import 'card_catalog.dart';
import 'game_engine.dart';
import 'game_state.dart';

/// Deterministic heuristic AI opponent for offline solo matches and soak tests.
///
/// Every chosen [GameAction] is selected from [GameEngine.legalActions] so the
/// bot never emits an illegal move.
class const SoloBot(final CardCatalog catalog) {
  /// Selects the best legal [GameAction] for [seat] in [state].
  GameAction chooseAction(GameState state, PlayerSeat seat) {
    final legal = GameEngine(catalog).legalActions(state, seat);
    if (legal.isEmpty) {
      throw StateError(
        'No legal actions available for ${seat.name} in phase ${state.phase.name}.',
      );
    }

    final prompt = state.pendingPrompt;
    if (prompt != null) {
      return _choosePromptAction(state, seat, prompt, legal);
    }

    final battle = state.battle;
    if (battle != null) {
      return _chooseBattleAction(state, seat, battle, legal);
    }

    return _chooseMainPhaseAction(state, seat, legal);
  }

  // ---------------------------------------------------------------------------
  // Prompt Decisions
  // ---------------------------------------------------------------------------

  GameAction _choosePromptAction(
    GameState state,
    PlayerSeat seat,
    PendingPrompt prompt,
    List<GameAction> legal,
  ) => switch (prompt) {
    ChooseTurnOrderPrompt() => _chooseTurnOrder(state, seat, legal),
    MulliganPrompt() => _chooseMulligan(state, seat, legal),
    LifeTriggerPrompt(:final lifeCard) => _chooseLifeTrigger(
      state,
      seat,
      lifeCard,
      legal,
    ),
    SelectFromRevealedPrompt(:final revealedCards) => _chooseRevealedCard(
      state,
      seat,
      revealedCards,
      legal,
    ),
    SelectTargetsPrompt() => _chooseTargets(state, seat, prompt, legal),
  };

  GameAction _chooseTurnOrder(
    GameState state,
    PlayerSeat seat,
    List<GameAction> legal,
  ) {
    final board = state.boardOf(seat);
    var oddCostCount = 0;
    var evenCostCount = 0;
    for (final card in board.deck) {
      final cost = catalog.require(card.cardId).cost ?? 0;
      if (cost <= 0) {
        continue;
      }
      if (cost.isEven) {
        evenCostCount++;
      } else {
        oddCostCount++;
      }
    }
    // Going second grants an extra draw and even-cost Energy curve (2, 4, 6...).
    final preferFirst = oddCostCount > evenCostCount + 4;
    for (final action in legal) {
      if (action is ChooseTurnOrderAction && action.goFirst == preferFirst) {
        return action;
      }
    }
    return legal.first;
  }

  GameAction _chooseMulligan(
    GameState state,
    PlayerSeat seat,
    List<GameAction> legal,
  ) {
    final board = state.boardOf(seat);
    var hasEarlyPlay = false;
    for (final card in board.hand) {
      final def = catalog.require(card.cardId);
      final cost = def.cost ?? 99;
      if ((def.type == .character || def.type == .stage) && cost <= 3) {
        hasEarlyPlay = true;
        break;
      }
    }
    for (final action in legal) {
      if (action is MulliganAction && action.keepHand == hasEarlyPlay) {
        return action;
      }
    }
    return legal.first;
  }

  GameAction _chooseLifeTrigger(
    GameState state,
    PlayerSeat seat,
    CardInstance lifeCard,
    List<GameAction> legal,
  ) {
    final def = catalog.require(lifeCard.cardId);
    final triggers = def.abilitiesFor(.lifeTrigger);
    final shouldActivate =
        triggers.isNotEmpty &&
        _isEffectListBeneficial(
          state,
          seat,
          triggers.first.effects,
          sourceInstanceId: lifeCard.instanceId,
          allowInBattle: true,
        );
    for (final action in legal) {
      if (action is ResolveLifeTriggerAction &&
          action.activateTrigger == shouldActivate) {
        return action;
      }
    }
    return legal.first;
  }

  GameAction _chooseRevealedCard(
    GameState state,
    PlayerSeat seat,
    List<CardInstance> revealedCards,
    List<GameAction> legal,
  ) {
    final board = state.boardOf(seat);
    final totalEnergy =
        board.activeEnergy +
        board.restedEnergy +
        board.leader.attachedEnergy +
        board.characters.fold<int>(0, (sum, c) => sum + c.attachedEnergy);
    final byId = {for (final c in revealedCards) c.instanceId: c};

    SelectRevealedCardAction? bestAction;
    var bestScore = -1;
    for (final action in legal) {
      if (action is! SelectRevealedCardAction) {
        continue;
      }
      final id = action.chosenInstanceId;
      if (id == null) {
        continue;
      }
      final card = byId[id];
      if (card == null) {
        continue;
      }
      final def = catalog.require(card.cardId);
      final cost = def.cost ?? 0;
      var score = (def.power ?? 0) ~/ 10 + def.counter;
      if (def.type == .character) {
        score += 1000;
      }
      if (cost <= totalEnergy + 2) {
        score += 1500;
      }
      if (def.counter >= 2000) {
        score += 1200;
      }
      if (def.hasKeyword(.rush) ||
          def.hasKeyword(.doubleAttack) ||
          def.hasKeyword(.banish)) {
        score += 1200;
      }
      if (def.hasKeyword(.blocker) || def.hasKeyword(.steadfast)) {
        score += 900;
      }
      if (def.hasKeyword(.evasive)) {
        score += 1000;
      }
      if (def.abilitiesFor(.onPlay).isNotEmpty) {
        score += 800;
      }
      if (score > bestScore) {
        bestScore = score;
        bestAction = action;
      }
    }

    if (bestAction != null) {
      return bestAction;
    }
    for (final action in legal) {
      if (action is SelectRevealedCardAction &&
          action.chosenInstanceId == null) {
        return action;
      }
    }
    return legal.first;
  }

  GameAction _chooseTargets(
    GameState state,
    PlayerSeat seat,
    SelectTargetsPrompt prompt,
    List<GameAction> legal,
  ) {
    final effect = prompt.pendingEffect;
    if (effect is DrawThenTrashEffect) {
      return _chooseHandTrash(state, seat, legal);
    }
    if (effect is ReturnFromTrashEffect || effect is PlayFromTrashEffect) {
      return _chooseTrashTarget(state, seat, legal);
    }

    final singleTargets = <SelectTargetsAction>[
      for (final action in legal)
        if (action is SelectTargetsAction &&
            action.targetInstanceIds.length == 1)
          action,
    ];
    final emptySelection = _findEmptyTargetSelection(legal);
    if (singleTargets.isEmpty) {
      return emptySelection ?? legal.first;
    }

    final isHarmful = switch (effect) {
      KoTargetEffect() ||
      KoAllEffect() ||
      BounceToHandEffect() ||
      BottomDeckEffect() ||
      RestTargetEffect() => true,
      ModifyPowerEffect(:final delta) => delta < 0,
      ModifyCostEffect(:final delta) => delta < 0,
      GrantKeywordEffect() ||
      ReturnFromTrashEffect() ||
      PlayFromTrashEffect() ||
      DrawThenTrashEffect() ||
      SetActiveEffect() ||
      AttachRestedEnergyEffect() ||
      DrawCardsEffect() ||
      AddEnergyEffect() ||
      SearchTopDeckEffect() ||
      TrashTopLifeEffect() ||
      RecoverLifeFromDeckEffect() => false,
    };

    // Counter Event played during our opponent's attack: buff the battle target!
    final battle = state.battle;
    if (!isHarmful && battle != null && battle.defenderSeat == seat) {
      for (final action in singleTargets) {
        if (action.targetInstanceIds.first == battle.targetInstanceId) {
          return action;
        }
      }
    }
    // [When Attacking] self-buff: buff the active attacker if eligible.
    if (!isHarmful && battle != null && battle.attackerSeat == seat) {
      for (final action in singleTargets) {
        if (action.targetInstanceIds.first == battle.attackerInstanceId) {
          return action;
        }
      }
    }

    SelectTargetsAction? best;
    var bestScore = -1000000;
    for (final action in singleTargets) {
      final targetId = action.targetInstanceIds.first;
      final found = state.findInPlay(targetId);
      if (found == null) {
        continue;
      }
      final (owner, card) = found;
      if (isHarmful && owner == seat) {
        continue;
      }
      if (!isHarmful && owner != seat) {
        continue;
      }
      final score = isHarmful
          ? _scoreOpponentThreat(state, owner, card, effect)
          : _scoreFriendlyBuffTarget(state, seat, card, effect);
      if (score > bestScore) {
        bestScore = score;
        best = action;
      }
    }

    if (best != null) {
      return best;
    }
    return emptySelection ?? singleTargets.first;
  }

  GameAction _chooseHandTrash(
    GameState state,
    PlayerSeat seat,
    List<GameAction> legal,
  ) {
    final handById = {
      for (final c in state.boardOf(seat).hand) c.instanceId: c,
    };
    GameAction? best;
    var lowestValue = 1 << 30;
    for (final action in legal) {
      if (action is! SelectTargetsAction) {
        continue;
      }
      var total = 0;
      for (final id in action.targetInstanceIds) {
        final card = handById[id];
        if (card == null) {
          continue;
        }
        final def = catalog.require(card.cardId);
        total += (def.cost ?? 0) * 1000 + def.counter + (def.power ?? 0) ~/ 10;
      }
      if (total < lowestValue) {
        lowestValue = total;
        best = action;
      }
    }
    return best ?? legal.first;
  }

  GameAction _chooseTrashTarget(
    GameState state,
    PlayerSeat seat,
    List<GameAction> legal,
  ) {
    final trashById = {
      for (final c in state.boardOf(seat).trash) c.instanceId: c,
    };
    GameAction? best;
    var bestScore = -1;
    for (final action in legal) {
      if (action is! SelectTargetsAction ||
          action.targetInstanceIds.length != 1) {
        continue;
      }
      final card = trashById[action.targetInstanceIds.first];
      if (card == null) {
        continue;
      }
      final def = catalog.require(card.cardId);
      final score =
          (def.cost ?? 0) * 1200 +
          (def.power ?? 0) ~/ 10 +
          def.counter +
          (def.hasKeyword(.evasive) || def.hasKeyword(.steadfast) ? 1000 : 0);
      if (score > bestScore) {
        bestScore = score;
        best = action;
      }
    }
    return best ?? _findEmptyTargetSelection(legal) ?? legal.first;
  }

  SelectTargetsAction? _findEmptyTargetSelection(List<GameAction> legal) {
    for (final action in legal) {
      if (action is SelectTargetsAction && action.targetInstanceIds.isEmpty) {
        return action;
      }
    }
    return null;
  }

  int _scoreOpponentThreat(
    GameState state,
    PlayerSeat owner,
    CardInstance card,
    EffectStep effect,
  ) {
    final power = state.effectivePower(owner, card, catalog);
    final cost = state.effectiveCost(card, catalog);
    var score = power + cost * 1200;
    if (state.hasKeyword(card, .blocker, catalog)) {
      score += 3500;
    }
    if (state.hasKeyword(card, .doubleAttack, catalog)) {
      score += 4000;
    }
    if (state.hasKeyword(card, .banish, catalog)) {
      score += 3000;
    }
    if (state.hasKeyword(card, .evasive, catalog)) {
      score += 2800;
    }
    if (state.hasKeyword(card, .steadfast, catalog)) {
      score += effect is KoTargetEffect || effect is KoAllEffect
          ? -50000
          : 1800;
    }
    if (state.hasKeyword(card, .rush, catalog)) {
      score += 1500;
    }
    if (effect is RestTargetEffect) {
      score += card.rested ? -50000 : 2000;
    }
    if (effect is ModifyCostEffect) {
      // Prefer reducing mid/high-cost threats into K.O. range rather than 0-cost.
      score += cost == 0 ? -20000 : cost * 1500;
    }
    return score;
  }

  int _scoreFriendlyBuffTarget(
    GameState state,
    PlayerSeat seat,
    CardInstance card,
    EffectStep effect,
  ) {
    final def = catalog.require(card.cardId);
    final power = state.effectivePower(seat, card, catalog);
    final canAttack = _canAttackThisTurn(state, card);

    if (effect is SetActiveEffect) {
      final canAttackIfActive =
          def.type == .leader ||
          card.turnPlayed < state.turnNumber ||
          def.hasKeyword(.rush);
      var score = power;
      if (card.rested) {
        score += 10000;
      }
      if (canAttackIfActive) {
        score += 8000;
      }
      if (def.hasKeyword(.doubleAttack) || def.hasKeyword(.banish)) {
        score += 3000;
      }
      if (def.hasKeyword(.blocker)) {
        score += 2000;
      }
      return score;
    }

    var score = power;
    if (canAttack) {
      score += 12000;
      if (def.hasKeyword(.doubleAttack)) {
        score += 4000;
      }
      if (def.hasKeyword(.banish)) {
        score += 3000;
      }
      final opp = state.boardOf(seat.opponent);
      final oppLeaderPower = state.effectivePower(
        seat.opponent,
        opp.leader,
        catalog,
      );
      // Prefer pushing an attacker from below Leader power to at/above it.
      if (power < oppLeaderPower) {
        score += 3500;
      }
    } else if (def.hasKeyword(.blocker) && !card.rested) {
      score += 2000;
    }
    return score;
  }

  // ---------------------------------------------------------------------------
  // Battle Decisions (Block Step & Counter Step)
  // ---------------------------------------------------------------------------

  GameAction _chooseBattleAction(
    GameState state,
    PlayerSeat seat,
    ActiveBattle battle,
    List<GameAction> legal,
  ) {
    if (battle.step == .block) {
      return _chooseBlocker(state, seat, battle, legal);
    }
    if (battle.step == .counter) {
      return _chooseCounter(state, seat, battle, legal);
    }
    return legal.last;
  }

  GameAction _chooseBlocker(
    GameState state,
    PlayerSeat seat,
    ActiveBattle battle,
    List<GameAction> legal,
  ) {
    final declineAction = _findDeclineBlock(legal);
    final attackerFound = state.findInPlay(battle.attackerInstanceId);
    final targetFound = state.findInPlay(battle.targetInstanceId);
    if (attackerFound == null || targetFound == null) {
      return declineAction ?? legal.last;
    }

    final attackerPower = state.effectivePower(
      battle.attackerSeat,
      attackerFound.$2,
      catalog,
    );
    final targetPower = state.effectivePower(
      battle.defenderSeat,
      targetFound.$2,
      catalog,
    );
    if (attackerPower < targetPower) {
      return declineAction ?? legal.last;
    }

    final board = state.boardOf(seat);
    final attackerDef = catalog.require(attackerFound.$2.cardId);
    final targetIsLeader = targetFound.$2.instanceId == board.leader.instanceId;
    final targetDef = catalog.require(targetFound.$2.cardId);

    final isLethal = targetIsLeader && board.life.isEmpty;
    final isHighThreatOnLeader =
        targetIsLeader &&
        (board.life.length <= 2 ||
            attackerDef.hasKeyword(.doubleAttack) ||
            attackerDef.hasKeyword(.banish) ||
            attackerPower >= targetPower + 2000);
    final isValuableCharacter =
        !targetIsLeader &&
        ((targetDef.cost ?? 0) >= 4 || (targetDef.power ?? 0) >= 6000);

    final blockerActions = <(DeclareBlockerAction, CardInstance)>[];
    for (final action in legal) {
      if (action is DeclareBlockerAction && action.blockerInstanceId != null) {
        final found = state.findInPlay(action.blockerInstanceId!);
        if (found != null) {
          blockerActions.add((action, found.$2));
        }
      }
    }
    if (blockerActions.isEmpty) {
      return declineAction ?? legal.last;
    }

    // If a blocker survives the attack cleanly, always take the free block.
    DeclareBlockerAction? survivingBlocker;
    var survivingLowestCost = 999;
    for (final (action, blocker) in blockerActions) {
      final blockerPower = state.effectivePower(seat, blocker, catalog);
      final blockerCost = catalog.require(blocker.cardId).cost ?? 0;
      if (blockerPower > attackerPower && blockerCost < survivingLowestCost) {
        survivingLowestCost = blockerCost;
        survivingBlocker = action;
      }
    }
    if (survivingBlocker != null) {
      return survivingBlocker;
    }

    if (!isLethal && !isHighThreatOnLeader && !isValuableCharacter) {
      return declineAction ?? legal.last;
    }

    // Pick the lowest-value blocker to chump-block.
    DeclareBlockerAction? bestBlocker;
    var bestValue = 1000000;
    for (final (action, blocker) in blockerActions) {
      final def = catalog.require(blocker.cardId);
      final cost = def.cost ?? 0;
      if (isValuableCharacter && !isLethal && cost >= (targetDef.cost ?? 0)) {
        continue;
      }
      final value = cost * 1000 + (def.power ?? 0);
      if (value < bestValue) {
        bestValue = value;
        bestBlocker = action;
      }
    }
    return bestBlocker ?? declineAction ?? legal.last;
  }

  DeclareBlockerAction? _findDeclineBlock(List<GameAction> legal) {
    for (final action in legal) {
      if (action is DeclareBlockerAction && action.blockerInstanceId == null) {
        return action;
      }
    }
    return null;
  }

  GameAction _chooseCounter(
    GameState state,
    PlayerSeat seat,
    ActiveBattle battle,
    List<GameAction> legal,
  ) {
    final passAction = _findPassCounter(legal);
    final attackerFound = state.findInPlay(battle.attackerInstanceId);
    final targetFound = state.findInPlay(battle.targetInstanceId);
    if (attackerFound == null || targetFound == null) {
      return passAction ?? legal.last;
    }

    final attackerPower = state.effectivePower(
      battle.attackerSeat,
      attackerFound.$2,
      catalog,
    );
    final defenderPower = state.effectivePower(
      battle.defenderSeat,
      targetFound.$2,
      catalog,
    );
    // Defender wins when defenderPower > attackerPower.
    if (defenderPower > attackerPower) {
      return passAction ?? legal.last;
    }

    final needed = attackerPower - defenderPower + 1;
    final board = state.boardOf(seat);
    final targetIsLeader = targetFound.$2.instanceId == board.leader.instanceId;
    final attackerDef = catalog.require(attackerFound.$2.cardId);
    final targetDef = catalog.require(targetFound.$2.cardId);

    final isLethal = targetIsLeader && board.life.isEmpty;
    final maxWillingSpend = isLethal
        ? 100000
        : targetIsLeader
        ? (board.life.length <= 2 ||
                  attackerDef.hasKeyword(.doubleAttack) ||
                  attackerDef.hasKeyword(.banish)
              ? 4000
              : 2000)
        : ((targetDef.cost ?? 0) >= 4 || (targetDef.power ?? 0) >= 5000
              ? 2000
              : 0);

    if (needed > maxWillingSpend) {
      return passAction ?? legal.last;
    }

    final handById = {for (final c in board.hand) c.instanceId: c};
    final charCounters = <(PlayCounterCardAction, int)>[];
    final eventCounters = <(PlayCounterCardAction, int, int)>[];

    for (final action in legal) {
      if (action is! PlayCounterCardAction) {
        continue;
      }
      final card = handById[action.handInstanceId];
      if (card == null) {
        continue;
      }
      final def = catalog.require(card.cardId);
      if (def.type == .character && def.counter > 0) {
        charCounters.add((action, def.counter));
      } else if (def.type == .event) {
        final bonus = _counterEventPowerBonus(def);
        if (bonus > 0) {
          eventCounters.add((
            action,
            bonus,
            state.effectiveCost(card, catalog),
          ));
        }
      }
    }

    final totalCharCounter = charCounters.fold<int>(0, (s, e) => s + e.$2);
    final maxEventCounter = _maxEventCounterWithinEnergy(
      eventCounters,
      board.activeEnergy,
    );
    // Do not spend any Counter card if we cannot survive the attack overall.
    if (totalCharCounter + maxEventCounter < needed) {
      return passAction ?? legal.last;
    }

    // Prefer a single Counter card/event that meets `needed` with minimal waste.
    PlayCounterCardAction? bestSingle;
    var bestSingleWaste = 1000000;
    var bestSingleIsEvent = false;
    for (final (action, bonus) in charCounters) {
      if (bonus >= needed) {
        final waste = bonus - needed;
        if (waste < bestSingleWaste) {
          bestSingleWaste = waste;
          bestSingle = action;
          bestSingleIsEvent = false;
        }
      }
    }
    for (final (action, bonus, _) in eventCounters) {
      if (bonus >= needed) {
        final waste = bonus - needed;
        // Prefer a 1-card Counter Event over multiple Character Counters,
        // and prefer Character Counter on exact ties to save active Energy.
        if (waste < bestSingleWaste ||
            (bestSingle == null) ||
            (waste == bestSingleWaste && bestSingleIsEvent)) {
          bestSingleWaste = waste;
          bestSingle = action;
          bestSingleIsEvent = true;
        }
      }
    }
    if (bestSingle != null) {
      return bestSingle;
    }

    // Multiple counters needed: spend the highest-value counter first so
    // subsequent steps need fewer cards and never over-spend.
    PlayCounterCardAction? largestAction;
    var largestBonus = -1;
    for (final (action, bonus, _) in eventCounters) {
      if (bonus > largestBonus) {
        largestBonus = bonus;
        largestAction = action;
      }
    }
    for (final (action, bonus) in charCounters) {
      if (bonus > largestBonus) {
        largestBonus = bonus;
        largestAction = action;
      }
    }
    return largestAction ?? passAction ?? legal.last;
  }

  PassCounterStepAction? _findPassCounter(List<GameAction> legal) {
    for (final action in legal) {
      if (action is PassCounterStepAction) {
        return action;
      }
    }
    return null;
  }

  int _counterEventPowerBonus(CardDefinition def) {
    final abilities = def.abilitiesFor(.counter);
    if (abilities.isEmpty) {
      return 0;
    }
    var bonus = 0;
    for (final step in abilities.first.effects) {
      if (step is ModifyPowerEffect &&
          step.delta > 0 &&
          step.target.owner != .opponent) {
        bonus += step.delta;
      }
    }
    return bonus;
  }

  int _maxEventCounterWithinEnergy(
    List<(PlayCounterCardAction, int, int)> events,
    int activeEnergy,
  ) {
    if (events.isEmpty || activeEnergy <= 0) {
      return 0;
    }
    final dp = List<int>.filled(activeEnergy + 1, 0);
    for (final (_, bonus, cost) in events) {
      for (var d = activeEnergy; d >= cost; d--) {
        final candidate = dp[d - cost] + bonus;
        if (candidate > dp[d]) {
          dp[d] = candidate;
        }
      }
    }
    return dp[activeEnergy];
  }

  // ---------------------------------------------------------------------------
  // Main Phase Decisions
  // ---------------------------------------------------------------------------

  GameAction _chooseMainPhaseAction(
    GameState state,
    PlayerSeat seat,
    List<GameAction> legal,
  ) {
    // 1. Pre-play [Activate: Main] abilities (free / cost-reduction setups).
    final preAbility = _chooseBestAbility(
      state,
      seat,
      legal,
      prePlayOnly: true,
    );
    if (preAbility != null) {
      return preAbility;
    }

    // 2. Play affordable Characters, Stages, and productive [Main] Events.
    final playAction = _chooseBestCardPlay(state, seat, legal);
    if (playAction != null) {
      return playAction;
    }

    // 3. Post-play [Activate: Main] abilities (restand, rest blockers, buffs).
    final postAbility = _chooseBestAbility(
      state,
      seat,
      legal,
      prePlayOnly: false,
    );
    if (postAbility != null) {
      return postAbility;
    }

    // 4. Attach spare active Energy to active attackers before attacking.
    final energyAction = _chooseBestEnergyAttach(state, seat, legal);
    if (energyAction != null) {
      return energyAction;
    }

    // 5. Declare favorable attacks (effectivePower >= targetPower).
    final attackAction = _chooseBestAttack(state, seat, legal);
    if (attackAction != null) {
      return attackAction;
    }

    // 6. End turn when no productive moves remain.
    for (final action in legal) {
      if (action is EndMainPhaseAction) {
        return action;
      }
    }
    return legal.last;
  }

  ActivateAbilityAction? _chooseBestAbility(
    GameState state,
    PlayerSeat seat,
    List<GameAction> legal, {
    required bool prePlayOnly,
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
      final hasCostReduction = ability.effects.any(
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
      }

      if (!_isAbilityWorthActivating(state, seat, found.$2, ability)) {
        continue;
      }

      var score = 1000;
      if (hasCostReduction) {
        score += 2500;
      }
      if (ability.effects.any((e) => e is SetActiveEffect)) {
        score += 3000;
      }
      if (ability.effects.any((e) => e is RestTargetEffect)) {
        score += 2200;
      }
      if (ability.effects.any((e) => e is ModifyPowerEffect)) {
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
      final def = catalog.require(card.cardId);
      if (state.effectiveCost(card, catalog) > remainingEnergy) {
        continue;
      }
      for (final ability in def.abilitiesFor(.onPlay)) {
        for (final step in ability.effects) {
          if (step is KoTargetEffect && step.target.maxCost != null) {
            return true;
          }
        }
      }
    }
    return false;
  }

  bool _isAbilityWorthActivating(
    GameState state,
    PlayerSeat seat,
    CardInstance source,
    CardAbility ability,
  ) {
    final board = state.boardOf(seat);
    final opp = state.boardOf(seat.opponent);
    final pushingLethal = opp.life.length <= 1;

    for (final cost in ability.costs) {
      switch (cost) {
        case TakeLifeCost(:final count):
          if (board.life.length - count < 2 && !pushingLethal) {
            return false;
          }
        case ReturnEnergyCost(:final amount):
          if (board.activeEnergy + board.restedEnergy - amount < 4 &&
              !pushingLethal) {
            return false;
          }
        case TrashFromHandCost(:final count):
          if (board.hand.length <= count) {
            return false;
          }
        case RestEnergyCost() || RestSelfCost() || TrashSelfCost():
          break;
      }
    }

    return _isEffectListBeneficial(
      state,
      seat,
      ability.effects,
      sourceInstanceId: source.instanceId,
      allowInBattle: false,
    );
  }

  PlayCardAction? _chooseBestCardPlay(
    GameState state,
    PlayerSeat seat,
    List<GameAction> legal,
  ) {
    final board = state.boardOf(seat);
    final opp = state.boardOf(seat.opponent);
    final handById = {for (final c in board.hand) c.instanceId: c};

    PlayCardAction? best;
    var bestScore = 0;

    for (final action in legal) {
      if (action is! PlayCardAction) {
        continue;
      }
      final card = handById[action.handInstanceId];
      if (card == null) {
        continue;
      }
      final def = catalog.require(card.cardId);
      final cost = state.effectiveCost(card, catalog);

      if (def.type == .stage) {
        if (board.stage != null) {
          continue;
        }
        final score = cost * 900 + 1800;
        if (score > bestScore) {
          bestScore = score;
          best = action;
        }
        continue;
      }

      if (def.type == .event) {
        final mainAbilities = def.abilitiesFor(.onPlay);
        if (mainAbilities.isEmpty) {
          continue;
        }
        final ability = mainAbilities.first;
        if (!_isAbilityWorthActivating(state, seat, card, ability)) {
          continue;
        }
        final hasRemoval = ability.effects.any(
          (e) =>
              e is KoTargetEffect ||
              e is KoAllEffect ||
              e is BounceToHandEffect ||
              e is BottomDeckEffect,
        );
        final hasRest = ability.effects.any((e) => e is RestTargetEffect);
        final score = hasRemoval
            ? cost * 1000 + 3800
            : hasRest
            ? cost * 800 + 1600
            : cost * 400 + 400;
        if (score > bestScore) {
          bestScore = score;
          best = action;
        }
        continue;
      }

      if (def.type == .character) {
        // Guard board-full overflow trashing so we only upgrade significantly.
        if (action.trashCharacterInstanceId != null) {
          final victim = state.findInPlay(action.trashCharacterInstanceId!);
          if (victim == null) {
            continue;
          }
          final victimCard = victim.$2;
          final victimDef = catalog.require(victimCard.cardId);
          final victimCost = victimDef.cost ?? 0;
          if (victimCard.turnPlayed == state.turnNumber ||
              cost < victimCost + 2 ||
              (victimDef.hasKeyword(.blocker) && !def.hasKeyword(.blocker))) {
            continue;
          }
        }

        // Avoid decking out via mandatory draw/life-recover [On Play].
        final onPlay = def.abilitiesFor(.onPlay);
        if (onPlay.isNotEmpty) {
          var dangerousDeckOut = false;
          var badReturnEnergy = false;
          for (final step in onPlay.first.effects) {
            if (step is DrawCardsEffect &&
                board.deck.length <= step.count + 2) {
              dangerousDeckOut = true;
            }
            if (step is DrawThenTrashEffect &&
                board.deck.length <= step.drawCount + 2) {
              dangerousDeckOut = true;
            }
            if (step is RecoverLifeFromDeckEffect &&
                board.deck.length <= step.count + 2) {
              dangerousDeckOut = true;
            }
          }
          if (onPlay.first.costs.any((c) => c is ReturnEnergyCost) &&
              board.activeEnergy + board.restedEnergy < 5 &&
              !_isEffectListBeneficial(
                state,
                seat,
                onPlay.first.effects,
                sourceInstanceId: card.instanceId,
                allowInBattle: false,
              )) {
            badReturnEnergy = true;
          }
          if (dangerousDeckOut || badReturnEnergy) {
            continue;
          }
        }

        var score = cost * 1100 + (def.power ?? 0) ~/ 20;
        if (def.hasKeyword(.rush) && state.turnNumber > 2) {
          score += 1500;
        }
        if (def.hasKeyword(.doubleAttack) || def.hasKeyword(.banish)) {
          score += 1400;
        }
        if (def.hasKeyword(.evasive)) {
          score += 1100;
        }
        if (def.hasKeyword(.steadfast)) {
          score += 900;
        }
        if (def.hasKeyword(.blocker)) {
          score += board.life.length <= 3 ? 1600 : 700;
        }
        // Slightly prefer keeping +2000 Counter Characters in hand over
        // same-cost beaters.
        if (def.counter >= 2000) {
          score -= 500;
        }

        if (onPlay.isNotEmpty) {
          for (final step in onPlay.first.effects) {
            switch (step) {
              case KoTargetEffect(:final target) ||
                  BounceToHandEffect(:final target) ||
                  BottomDeckEffect(:final target):
                if (_hasMatchingTarget(
                  state,
                  seat,
                  target,
                  sourceInstanceId: card.instanceId,
                )) {
                  score += 3600;
                }
              case KoAllEffect(:final target):
                final oppHits = opp.characters
                    .where(
                      (c) =>
                          !state.hasKeyword(c, .steadfast, catalog) &&
                          _matchesFilter(
                            state,
                            seat.opponent,
                            c,
                            target,
                            sourceInstanceId: card.instanceId,
                          ),
                    )
                    .length;
                final selfHits = target.owner == .opponent
                    ? 0
                    : board.characters
                          .where(
                            (c) =>
                                !state.hasKeyword(c, .steadfast, catalog) &&
                                _matchesFilter(
                                  state,
                                  seat,
                                  c,
                                  target,
                                  sourceInstanceId: card.instanceId,
                                ),
                          )
                          .length;
                if (oppHits > selfHits) {
                  score += (oppHits - selfHits) * 2800;
                }
              case GrantKeywordEffect(:final target):
                if (_hasMatchingTarget(
                  state,
                  seat,
                  target,
                  sourceInstanceId: card.instanceId,
                )) {
                  score += 1200;
                }
              case ReturnFromTrashEffect(:final target):
                if (_hasMatchingTarget(
                  state,
                  seat,
                  target,
                  sourceInstanceId: card.instanceId,
                )) {
                  score += 1400;
                }
              case PlayFromTrashEffect(
                :final maxCost,
                :final requiredTrait,
                :final requiredColor,
              ):
                if (board.characters.length < maxCharactersInPlay &&
                    _hasMatchingTarget(
                      state,
                      seat,
                      TargetFilter(
                        owner: .self,
                        zone: .trash,
                        cardTypes: const {.character},
                        maxCost: maxCost,
                        requiredTrait: requiredTrait,
                        requiredColor: requiredColor,
                      ),
                      sourceInstanceId: card.instanceId,
                    )) {
                  score += 2600;
                }
              case DrawThenTrashEffect():
                score += 1000;
              case AddEnergyEffect():
                if (board.energyDeck > 0) {
                  score += 2600;
                }
              case TrashTopLifeEffect():
                if (opp.life.isNotEmpty) {
                  score += 2200;
                }
              case RecoverLifeFromDeckEffect():
                if (board.life.length <= 4) {
                  score += 1600;
                }
              case DrawCardsEffect() || SearchTopDeckEffect():
                score += 1300;
              case RestTargetEffect(:final target):
                if (state.turnNumber > 2 &&
                    _hasMatchingTarget(
                      state,
                      seat,
                      target,
                      sourceInstanceId: card.instanceId,
                    )) {
                  score += 1500;
                }
              case ModifyCostEffect(:final delta):
                if (delta < 0 && opp.characters.isNotEmpty) {
                  score += 1200;
                }
              case ModifyPowerEffect(:final delta):
                if (delta > 0 && state.turnNumber > 2) {
                  score += 900;
                } else if (delta < 0 && opp.characters.isNotEmpty) {
                  score += 1400;
                }
              case SetActiveEffect(:final target):
                if (_hasMatchingTarget(
                  state,
                  seat,
                  target,
                  sourceInstanceId: card.instanceId,
                )) {
                  score += 1500;
                }
              case AttachRestedEnergyEffect():
                if (board.restedEnergy > 0 && state.turnNumber > 2) {
                  score += 1000;
                }
            }
          }
        }

        // Tie-break overflow replacement toward trashing the weakest Character.
        if (action.trashCharacterInstanceId != null) {
          final victim = state.findInPlay(action.trashCharacterInstanceId!);
          if (victim != null) {
            final vDef = catalog.require(victim.$2.cardId);
            score -= (vDef.cost ?? 0) * 100 + (vDef.power ?? 0) ~/ 100;
          }
        }

        if (score > bestScore) {
          bestScore = score;
          best = action;
        }
      }
    }
    return best;
  }

  AttachEnergyAction? _chooseBestEnergyAttach(
    GameState state,
    PlayerSeat seat,
    List<GameAction> legal,
  ) {
    if (state.turnNumber <= 2) {
      return null;
    }
    final board = state.boardOf(seat);
    if (board.activeEnergy <= 0) {
      return null;
    }

    final opp = state.boardOf(seat.opponent);
    final oppLeaderPower = state.effectivePower(
      seat.opponent,
      opp.leader,
      catalog,
    );
    var minTargetPower = oppLeaderPower;
    for (final char in opp.characters) {
      if (char.rested) {
        final p = state.effectivePower(seat.opponent, char, catalog);
        if (p < minTargetPower) {
          minTargetPower = p;
        }
      }
    }

    AttachEnergyAction? best;
    var bestScore = -1;
    for (final action in legal) {
      if (action is! AttachEnergyAction) {
        continue;
      }
      final found = state.findInPlay(action.targetInstanceId);
      if (found == null) {
        continue;
      }
      final card = found.$2;
      if (!_canAttackThisTurn(state, card)) {
        continue;
      }
      final def = catalog.require(card.cardId);
      final currentPower = state.effectivePower(seat, card, catalog);

      var score = 1000;
      // 1. Unlock [Energy xN] abilities on Leader or Characters first!
      for (final ability in def.abilities) {
        if ((ability.trigger == .whenAttacking ||
                (ability.trigger == .activateMain &&
                    !card.usedOncePerTurnAbilityIds.contains(ability.id))) &&
            ability.energyRequired > card.attachedEnergy) {
          score += 6000;
          break;
        }
      }
      // 2. Help an under-powered attacker reach the target's power threshold.
      if (currentPower < minTargetPower) {
        score += 4500 - (minTargetPower - currentPower) ~/ 10;
      } else if (currentPower < oppLeaderPower + 2000) {
        // Push into the +1000/+2000 breakpoint above opponent Leader.
        score += 2500;
      }
      if (state.hasKeyword(card, .doubleAttack, catalog)) {
        score += 2000;
      }
      if (state.hasKeyword(card, .banish, catalog)) {
        score += 1500;
      }
      if (state.hasKeyword(card, .evasive, catalog)) {
        score += 800;
      }
      // Spread surplus Energy across attackers rather than stacking infinitely.
      score -= card.attachedEnergy * 300;
      if (def.type == .leader) {
        score += 200;
      }

      if (score > bestScore) {
        bestScore = score;
        best = action;
      }
    }
    return best;
  }

  DeclareAttackAction? _chooseBestAttack(
    GameState state,
    PlayerSeat seat,
    List<GameAction> legal,
  ) {
    final opp = state.boardOf(seat.opponent);
    DeclareAttackAction? best;
    var bestScore = -1;

    for (final action in legal) {
      if (action is! DeclareAttackAction) {
        continue;
      }
      final attackerFound = state.findInPlay(action.attackerInstanceId);
      final targetFound = state.findInPlay(action.targetInstanceId);
      if (attackerFound == null || targetFound == null) {
        continue;
      }
      final attacker = attackerFound.$2;
      final target = targetFound.$2;
      final attackerPower = state.effectivePower(seat, attacker, catalog);
      final targetPower = state.effectivePower(seat.opponent, target, catalog);

      // Never declare a hopeless attack that fails even with zero Counters.
      if (attackerPower < targetPower) {
        continue;
      }

      final attackerDef = catalog.require(attacker.cardId);
      final targetIsLeader = target.instanceId == opp.leader.instanceId;

      int score;
      if (targetIsLeader) {
        if (opp.life.isEmpty) {
          // Lethal attack! Lead with highest-power attacker to punch through.
          score = 100000 + attackerPower;
        } else {
          score = 15000 + (attackerPower - targetPower) ~/ 2;
          if (state.hasKeyword(attacker, .doubleAttack, catalog)) {
            score += 5000;
          }
          if (state.hasKeyword(attacker, .banish, catalog)) {
            score += 4000;
          }
          if (state.hasKeyword(attacker, .evasive, catalog)) {
            score += 2500;
          }
          if (attackerDef.abilitiesFor(.whenAttacking).isNotEmpty) {
            score += 3500;
          }
          if (opp.life.length == 1) {
            score += 6000;
          }
          // Lead with smaller attackers to bait Blockers/Counters first.
          score -= attackerPower ~/ 20;
        }
      } else {
        // Attacking a rested opponent Character.
        final targetCost = state.effectiveCost(target, catalog);
        score = 18000 + targetPower + targetCost * 1200;
        if (state.hasKeyword(target, .blocker, catalog)) {
          score += 4500;
        }
        if (state.hasKeyword(target, .doubleAttack, catalog) ||
            state.hasKeyword(target, .banish, catalog)) {
          score += 4000;
        }
        if (state.hasKeyword(target, .evasive, catalog)) {
          score += 2500;
        }
        // Use the smallest attacker that cleanly beats the rested target.
        score -= (attackerPower - targetPower) ~/ 2;
      }

      if (score > bestScore) {
        bestScore = score;
        best = action;
      }
    }
    return best;
  }

  // ---------------------------------------------------------------------------
  // Shared Evaluation Helpers
  // ---------------------------------------------------------------------------

  bool _canAttackThisTurn(GameState state, CardInstance card) {
    if (card.rested || state.turnNumber <= 2) {
      return false;
    }
    final def = catalog.require(card.cardId);
    if (def.type == .leader) {
      return true;
    }
    return def.type == .character &&
        (card.turnPlayed < state.turnNumber ||
            state.hasKeyword(card, .rush, catalog));
  }

  bool _hasActiveAttacker(GameState state, PlayerSeat seat) {
    final board = state.boardOf(seat);
    if (_canAttackThisTurn(state, board.leader)) {
      return true;
    }
    for (final char in board.characters) {
      if (_canAttackThisTurn(state, char)) {
        return true;
      }
    }
    return false;
  }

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
          anyBeneficial = true;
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
        case SearchTopDeckEffect():
          if (board.deck.length > 3) {
            anyBeneficial = true;
          }
        case KoAllEffect(:final target):
          final oppHits = opp.characters
              .where(
                (c) =>
                    !state.hasKeyword(c, .steadfast, catalog) &&
                    _matchesFilter(
                      state,
                      seat.opponent,
                      c,
                      target,
                      sourceInstanceId: sourceInstanceId,
                    ),
              )
              .length;
          final selfHits = target.owner == .opponent
              ? 0
              : board.characters
                    .where(
                      (c) =>
                          !state.hasKeyword(c, .steadfast, catalog) &&
                          _matchesFilter(
                            state,
                            seat,
                            c,
                            target,
                            sourceInstanceId: sourceInstanceId,
                          ),
                    )
                    .length;
          if (oppHits > selfHits) {
            anyBeneficial = true;
          }
        case GrantKeywordEffect(:final target) ||
            ReturnFromTrashEffect(:final target):
          if (_hasMatchingTarget(
            state,
            seat,
            target,
            sourceInstanceId: sourceInstanceId,
          )) {
            anyBeneficial = true;
          }
        case PlayFromTrashEffect(
          :final maxCost,
          :final requiredTrait,
          :final requiredColor,
        ):
          if (board.characters.length < maxCharactersInPlay &&
              _hasMatchingTarget(
                state,
                seat,
                TargetFilter(
                  owner: .self,
                  zone: .trash,
                  cardTypes: const {.character},
                  maxCost: maxCost,
                  requiredTrait: requiredTrait,
                  requiredColor: requiredColor,
                ),
                sourceInstanceId: sourceInstanceId,
              )) {
            anyBeneficial = true;
          }
        case KoTargetEffect(:final target) ||
            BounceToHandEffect(:final target) ||
            BottomDeckEffect(:final target):
          if (_hasMatchingTarget(
            state,
            seat,
            target,
            sourceInstanceId: sourceInstanceId,
          )) {
            anyBeneficial = true;
          }
        case RestTargetEffect(:final target):
          if ((allowInBattle || _hasActiveAttacker(state, seat)) &&
              _hasMatchingTarget(
                state,
                seat,
                target,
                sourceInstanceId: sourceInstanceId,
              )) {
            anyBeneficial = true;
          }
        case SetActiveEffect(:final target):
          if (state.turnNumber > 2 &&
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
                sourceInstanceId: sourceInstanceId,
              )) {
            anyBeneficial = true;
          }
        case AttachRestedEnergyEffect():
          if (board.restedEnergy > 0 && _hasActiveAttacker(state, seat)) {
            anyBeneficial = true;
          }
      }
    }
    return anyBeneficial;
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
      final def = catalog.require(char.cardId);
      final canAttackIfActive =
          char.turnPlayed < state.turnNumber || def.hasKeyword(.rush);
      if (!canAttackIfActive) {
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

  bool _hasMatchingTarget(
    GameState state,
    PlayerSeat controller,
    TargetFilter filter, {
    required String sourceInstanceId,
  }) {
    final seats = switch (filter.owner) {
      .self => [controller],
      .opponent => [controller.opponent],
      .any => [controller, controller.opponent],
    };
    for (final seat in seats) {
      final board = state.boardOf(seat);
      final pool = switch (filter.zone) {
        .leader => [board.leader],
        .character => board.characters,
        .leaderOrCharacter => [board.leader, ...board.characters],
        .hand => board.hand,
        .trash => board.trash,
        .life => board.life,
        .deckTop => board.deck,
      };
      for (final card in pool) {
        if (_matchesFilter(
          state,
          seat,
          card,
          filter,
          sourceInstanceId: sourceInstanceId,
        )) {
          return true;
        }
      }
    }
    return false;
  }

  bool _matchesFilter(
    GameState state,
    PlayerSeat owner,
    CardInstance card,
    TargetFilter filter, {
    required String sourceInstanceId,
  }) {
    if (filter.excludeSelf && card.instanceId == sourceInstanceId) {
      return false;
    }
    final def = catalog.require(card.cardId);
    if (filter.cardTypes.isNotEmpty && !filter.cardTypes.contains(def.type)) {
      return false;
    }
    if (filter.requiredColor != null &&
        !def.colors.contains(filter.requiredColor)) {
      return false;
    }
    if (filter.requiredTrait != null &&
        !def.traits.contains(filter.requiredTrait)) {
      return false;
    }
    if (filter.mustBeRested && !card.rested) {
      return false;
    }
    if (filter.mustBeActive && card.rested) {
      return false;
    }
    if (filter.maxCost != null) {
      if (def.type == .leader ||
          state.effectiveCost(card, catalog) > filter.maxCost!) {
        return false;
      }
    }
    if (filter.maxPower != null &&
        state.effectivePower(owner, card, catalog) > filter.maxPower!) {
      return false;
    }
    return true;
  }
}
