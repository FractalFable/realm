part of '../solo_bot.dart';

/// Moves that do nothing, which no bot should make.
extension _BotVoidMoves on SoloBot {
  bool _isVoidPlay(GameState state, PlayerSeat seat, String handInstanceId) {
    final board = state.boardOf(seat);
    final card = board.hand.firstWhere((c) => c.instanceId == handInstanceId);
    final def = catalog.of(card);
    if (def.type != .event ||
        // To have played one can be worth something, whatever it does.
        [board.leader, ...board.characters, ?board.stage].any(
          (own) => catalog
              .require(own.cardId)
              .abilities
              .any(
                (ability) =>
                    ability.trigger == .onEventPlayed ||
                    ability.orTrigger == .onEventPlayed,
              ),
        )) {
      return false;
    }
    final cost = state.effectiveCost(card, catalog);
    final played = state.withBoard(
      seat,
      board.copyWith(
        hand: [
          for (final other in board.hand)
            if (other.instanceId != handInstanceId) other,
        ],
        activeEnergy: board.activeEnergy - cost,
        restedEnergy: board.restedEnergy + cost,
      ),
    );
    final engine = GameEngine(catalog, writesLog: false);
    return !def
        .abilitiesFor(.onPlay)
        .any(
          (ability) =>
              engine.couldHappen(played, seat, card, ability) &&
              _stepsNow(
                played,
                seat,
                card.instanceId,
                def,
                ability.effects,
              ).any(
                (step) =>
                    step is! TargetedEffect ||
                    _hasMatchingTarget(
                      played,
                      seat,
                      step.target,
                      effect: step,
                      sourceInstanceId: card.instanceId,
                    ),
              ),
        );
  }

  /// Whether [action] can't hit, and no ability of [seat] is about this attack.
  bool _isVoidAttack(
    GameState state,
    PlayerSeat seat,
    DeclareAttackAction action,
  ) {
    final lead =
        _powerOf(state, action.attackerInstanceId) -
        _powerOf(state, action.targetInstanceId);
    if (lead >= (catalog.rules.tieHits ? 0 : 1)) {
      return false;
    }
    final attacker = action.attackerInstanceId;
    bool isAbout(CardInstance card, CardAbility ability) {
      if (card.attachedEnergy < ability.energyRequired ||
          ability.oncePerTurn &&
              card.usedOncePerTurnAbilityIds.contains(ability.id)) {
        return false;
      }
      return switch (ability.watch) {
        null => card.instanceId == attacker,
        // The other triggers can be about the card under attack.
        final watch
            when const {
              AbilityTrigger.whenAttacking,
              AbilityTrigger.onRested,
            }.containsAll({ability.trigger, ?ability.orTrigger}) =>
          state
              .findTargets(
                seat,
                watch,
                catalog,
                sourceInstanceId: card.instanceId,
              )
              .contains(attacker),
        _ => true,
      };
    }

    final board = state.boardOf(seat);
    return ![board.leader, ...board.characters, ?board.stage].any(
      (card) =>
          !state.hasKeyword(card, .silenced, catalog) &&
          catalog
              .require(card.cardId)
              .abilities
              .any(
                (ability) =>
                    (_onAttack.contains(ability.trigger) ||
                        _onAttack.contains(ability.orTrigger)) &&
                    isAbout(card, ability),
              ),
    );
  }

  /// [legal] without a target that the effect does nothing for, if there is one
  /// that it does something for.
  List<GameAction> _withoutVoidTargets(
    List<GameAction> legal,
    GameState state,
    PlayerSeat seat,
    SelectTargetsPrompt prompt,
  ) {
    if (prompt.player != seat || prompt.controller != seat) {
      return legal;
    }
    final steps = switch (prompt.pendingEffect) {
      final WithTargetEffect step => step.effects,
      final step => [step],
    };
    // Null if there is no telling.
    bool? helps(String id) {
      final found = state.findInPlay(id);
      if (found == null) {
        return null;
      }
      final (owner, card) = found;
      final hindrance = Hindrance(state, catalog, owner);
      bool? does(EffectStep step) => switch (step) {
        SetActiveEffect() when owner == seat => card.rested,
        // More power for one battle helps only a card that fights in it, or
        // that may still block.
        ModifyPowerEffect(:final delta, duration: .thisBattle)
            when owner == seat && delta > 0 =>
          id == state.battle?.attackerInstanceId ||
              id == state.battle?.targetInstanceId ||
              state.battle?.defenderSeat == seat &&
                  (state.battle!.step == .attack ||
                      state.battle!.step == .block) &&
                  state.isBlocker(card, catalog),
        AttachRestedEnergyEffect() when owner == seat =>
          id == state.battle?.attackerInstanceId ||
              _canAttackThisTurn(state, card),
        _ when owner != seat => switch (hindrance.lossOf(card, step)) {
          final loss? => loss > 0,
          null => null,
        },
        _ => null,
      };
      final each = [for (final step in steps) does(step)];
      return each.contains(true)
          ? true
          : each.contains(null)
          ? null
          : false;
    }

    final idle = <GameAction>{};
    var any = false;
    for (final action in legal) {
      if (action is SelectTargetsAction &&
          action.targetInstanceIds.length == 1) {
        switch (helps(action.targetInstanceIds.single)) {
          case true:
            any = true;
          case false:
            idle.add(action);
          case null:
            break;
        }
      }
    }
    return !any || idle.isEmpty
        ? legal
        : [
            for (final action in legal)
              if (!idle.contains(action)) action,
          ];
  }

  /// Whether it is worth something to [seat] now that a Leader gets the keyword
  /// of [effect], which is about its player.
  bool _isRuleUseful(
    GameState state,
    PlayerSeat seat,
    GrantKeywordEffect effect,
  ) {
    final board = state.boardOf(seat);
    final isForMe = effect.target.owner == .self;
    return switch (effect.keyword) {
      .cheaperNextPlay => board.hand.any((card) {
        final cost = state.playCost(seat, card, catalog);
        return cost > 0 &&
            cost - effect.count! <= board.activeEnergy &&
            catalog.of(card).type != .event &&
            state.discountsOf(seat, card, catalog).isEmpty &&
            state.matchesFilter(
              seat,
              card,
              effect.against!,
              catalog,
              sourceInstanceId: board.leader.instanceId,
            );
      }),
      // It costs a card each time, so once is enough, and not the last ones.
      .noOnPlay =>
        !isForMe &&
            board.hand.length >= 4 &&
            !state.leaderHas(seat.opponent, .noOnPlay, catalog),
      .energyStaysRested => !isForMe && state.energyToKeep(seat.opponent) > 0,
      .givenAbility => false,
      final keyword =>
        isForMe != keyword.hinders &&
            !state.leaderHas(isForMe ? seat : seat.opponent, keyword, catalog),
    };
  }

  /// Whether nothing that [action] does changes anything.
  bool _isVoidAbility(
    GameState state,
    PlayerSeat seat,
    ActivateAbilityAction action,
  ) {
    final (_, card) = state.findInPlay(action.sourceInstanceId)!;
    final def = catalog.of(card);
    final ability = def.abilities.firstWhere((a) => a.id == action.abilityId);
    final board = state.boardOf(seat);
    // To pay can be what it is for.
    if (ability.costs.any(
          (cost) => switch (cost) {
            ReturnEnergyCost() ||
            RestEnergyCost() ||
            RestSelfCost() ||
            TrashFromHandCost() => false,
            // Turned Life can meet the condition of an effect.
            TurnLifeCost() => ability.effects.any(
              (effect) => effect is! PlayCardEffect,
            ),
            _ => true,
          },
        ) ||
        ability.costs.isNotEmpty &&
            [board.leader, ...board.characters, ?board.stage].any(
              (own) => catalog
                  .require(own.cardId)
                  .abilities
                  .any(
                    (a) =>
                        _onPaying.contains(a.trigger) ||
                        _onPaying.contains(a.orTrigger),
                  ),
            )) {
      return false;
    }
    // [_stepsNow] knows only the first option, and another may do something.
    if (CardDefinition.allSteps(ability.effects)
        .any((step) => step is ChooseOneEffect)) {
      return false;
    }
    final steps = _stepsNow(state, seat, card.instanceId, def, ability.effects);
    final returns = ability.costs.any((cost) => cost is ReturnEnergyCost);
    final brings =
        steps.any((step) => step is AddEnergyEffect) &&
            (returns || board.energyDeck > 0) ||
        ability.costs.any((cost) => cost is RestEnergyCost);
    Iterable<CardInstance> targetsOf(TargetFilter target) => state
        .findTargets(seat, target, catalog, sourceInstanceId: card.instanceId)
        .map((id) => state.findInPlay(id)?.$2)
        .nonNulls;
    bool changesNothing(EffectStep step) => switch (step) {
      DrawThenTrashEffect(:final drawCount) => drawCount == 0,
      SetActiveEffect(:final target) => !targetsOf(
        target,
      ).any((card) => card.rested),
      AddEnergyEffect(owner: .self) => !returns && board.energyDeck == 0,
      AttachRestedEnergyEffect() => board.restedEnergy == 0 && !brings,
      SetEnergyActiveEffect() =>
        board.restedEnergy == 0 && !brings ||
            state.forbidsEffect(seat, .setEnergyActive, sourceType: def.type),
      // It only ties the player's own hands.
      ForbidEffect(filter: null) => true,
      GrantKeywordEffect(:final keyword) when keyword.isOfLeader =>
        !_isRuleUseful(state, seat, step),
      GrantKeywordEffect(orEnergy: true, :final target)
          when state.energyToKeep(
                target.owner == .self ? seat : seat.opponent,
              ) >
              0 =>
        false,
      GrantKeywordEffect(:final target, :final keyword, :final duration)
          when target.owner == .self && !keyword.hinders =>
        targetsOf(target).every(
          (card) => switch (keyword) {
            .rush || .rushCharacters =>
              card.rested || !state.waitsToAttack(card, catalog),
            .blocker when card.rested => true,
            _ => state.keywordModifiers.any(
              (modifier) =>
                  modifier.targetInstanceId == card.instanceId &&
                  modifier.keyword == keyword &&
                  modifier.duration == duration,
            ),
          },
        ),
      TargetedEffect(:final target) => !_hasMatchingTarget(
        state,
        seat,
        target,
        effect: step,
        sourceInstanceId: card.instanceId,
      ),
      PlayFromTrashEffect() => !_hasMatchingTarget(
        state,
        seat,
        step.asPlayCard.target,
        sourceInstanceId: card.instanceId,
      ),
      _ => false,
    };
    return ability.effects.isNotEmpty && steps.every(changesNothing);
  }
}

const _onAttack = <AbilityTrigger>{
  .whenAttacking,
  .onRested,
  .onBattle,
  .onBattleKo,
  .onBattleEnd,
};

const _onPaying = <AbilityTrigger>{
  .onEnergyReturned,
  .onHandTrashed,
  .onRested,
};
