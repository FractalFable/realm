part of '../game_engine.dart';

/// Attacks, blocks, counters, and damage.
extension _Battle on GameEngine {
  EngineResult<GameState> _applyDeclareAttack(
    GameState state,
    PlayerSeat actor,
    DeclareAttackAction action,
  ) {
    if (state.turnNumber < _rules.firstAttackTurn) {
      return EngineErr(
        RuleError(
          code: .cannotAttackNow,
          message: 'No attacks before turn ${_rules.firstAttackTurn}.',
        ),
      );
    }
    final board = state.boardOf(actor);
    final opp = state.boardOf(actor.opponent);

    CardInstance? attacker;
    if (board.leader.instanceId == action.attackerInstanceId) {
      attacker = board.leader;
    } else {
      for (final char in board.characters) {
        if (char.instanceId == action.attackerInstanceId) {
          attacker = char;
          break;
        }
      }
    }
    if (attacker == null) {
      return const EngineErr(
        RuleError(code: .cardNotFound, message: 'Attacker not found on board.'),
      );
    }
    if (attacker.rested) {
      return const EngineErr(
        RuleError(
          code: .cannotAttackNow,
          message: 'Rested cards cannot attack.',
        ),
      );
    }
    final attackerDef = catalog.require(attacker.cardId);
    if (attackerDef.type == .character &&
        state.waitsToAttack(attacker, catalog)) {
      return const EngineErr(
        RuleError(
          code: .cannotAttackNow,
          message:
              'Characters cannot attack on the turn played without [Rush].',
        ),
      );
    }
    if (!state.canAttack(attacker, catalog)) {
      return EngineErr(
        RuleError(
          code: .cannotAttackNow,
          message: 'An effect keeps ${attackerDef.nameWithId} from attacking.',
        ),
      );
    }

    CardInstance? target;
    for (final card in [opp.leader, ...opp.characters]) {
      if (card.instanceId == action.targetInstanceId) {
        target = card;
      }
    }
    if (target == null) {
      return const EngineErr(
        RuleError(
          code: .invalidAttackTarget,
          message: 'Attack target not found on opponent board.',
        ),
      );
    }
    if (!state.canBeAttacked(target, catalog, attacker: attacker)) {
      return EngineErr(
        RuleError(
          code: .invalidAttackTarget,
          message:
              'Cannot attack ${target == opp.leader
                  ? 'the Leader'
                  : target.rested
                  ? 'a rested Character'
                  : 'an active Character'}.',
        ),
      );
    }

    var next = _bumpSeq(state);
    next = _rest(next, actor, attacker.instanceId);
    next = next.copyWith(
      battle: ActiveBattle(
        attackerSeat: actor,
        attackerInstanceId: attacker.instanceId,
        defenderSeat: actor.opponent,
        targetInstanceId: target.instanceId,
        step: .attack,
      ),
    );
    next = _appendLog(
      next,
      actor: actor,
      type: 'attackDeclared',
      kind: 'attack',
      sourceInstanceId: attacker.instanceId,
      targetInstanceIds: [target.instanceId],
      message:
          "${actor.name.toUpperCase()} attacked ${actor.opponent.name.toUpperCase()}'s "
          '${_withPower(next, target.instanceId)} with '
          '${_withPower(next, attacker.instanceId)}.',
      explained: {attacker.instanceId},
    );

    next = _enterPhase(next, _rules.attack.start);
    final price = state.attackPrice(attacker);
    return EngineOk(
      price == 0
          ? next
          // Before anything reacts to the attack.
          : _executeEffectQueue(
              next,
              controller: actor,
              sourceInstanceId: attacker.instanceId,
              abilityId: _byTheRules,
              effects: [
                MoveCardsEffect(
                  target: const TargetFilter(owner: .self, zone: .hand),
                  to: .trash,
                  minTargets: price,
                  maxTargets: price,
                ),
              ],
            ),
    );
  }

  List<CardInstance> _eligibleBlockers(
    GameState state,
    PlayerBoardState defenderBoard,
    ActiveBattle battle,
  ) {
    final attacker = state.findInPlay(battle.attackerInstanceId)?.$2;
    if (attacker != null && state.hasKeyword(attacker, .evasive, catalog)) {
      return const [];
    }
    return [
      for (final char in defenderBoard.characters)
        if (char.instanceId != battle.targetInstanceId &&
            state.canBlock(char, catalog))
          char,
    ];
  }

  EngineResult<GameState> _applyBattleAction(
    GameState state,
    PlayerSeat actor,
    ActiveBattle battle,
    GameAction action,
  ) {
    if (actor != battle.defenderSeat) {
      return const EngineErr(
        RuleError(
          code: .notYourTurn,
          message: 'Only the defending player may act during this battle step.',
        ),
      );
    }

    if (battle.step == .block) {
      if (action is! DeclareBlockerAction) {
        return const EngineErr(
          RuleError(
            code: .wrongPhase,
            message: 'Declare a Blocker or pass during Block Step.',
          ),
        );
      }
      var next = _bumpSeq(state);
      final blockerId = action.blockerInstanceId;
      if (blockerId == null) {
        return EngineOk(_leavePhase(next));
      }
      final defenderBoard = next.boardOf(actor);
      final eligible = _eligibleBlockers(next, defenderBoard, battle);
      CardInstance? blocker;
      for (final candidate in eligible) {
        if (candidate.instanceId == blockerId) {
          blocker = candidate;
          break;
        }
      }
      if (blocker == null) {
        return const EngineErr(
          RuleError(
            code: .invalidBlocker,
            message: 'Chosen card is not an active eligible [Blocker].',
          ),
        );
      }
      next = _rest(next, actor, blocker.instanceId);
      next = next.copyWith(
        battle: battle.copyWith(
          targetInstanceId: blocker.instanceId,
          blockerUsed: true,
        ),
      );
      next = _appendLog(
        next,
        actor: actor,
        type: 'blockerDeclared',
        kind: 'block',
        sourceInstanceId: blocker.instanceId,
        targetInstanceIds: [battle.attackerInstanceId],
        message:
            '${actor.name.toUpperCase()} blocked with '
            '${_withPower(next, blocker.instanceId)}.',
        explained: {blocker.instanceId},
      );

      final blockTriggers = _collectCardTriggers(
        next,
        actor,
        blocker,
        .onBlock,
      );
      final reacted = _react(
        _enqueueTriggers(next, blockTriggers),
        .onBlockerUsed,
        _Happening(seen: next, cards: {blocker.instanceId}),
      );
      // What wins the match does not wait for what else the Blocker does.
      bool wins(PendingTrigger t) => t.effects.any((e) => e is WinMatchEffect);
      return EngineOk(
        reacted.pendingTriggers.any(wins)
            ? reacted.copyWith(
                pendingTriggers: [
                  ...reacted.pendingTriggers.where(wins),
                  ...reacted.pendingTriggers.where((t) => !wins(t)),
                ],
              )
            : reacted,
      );
    }

    if (battle.step == .counter) {
      if (action is PassCounterStepAction) {
        return EngineOk(_leavePhase(_bumpSeq(state)));
      }
      if (action is! PlayCounterCardAction) {
        return const EngineErr(
          RuleError(
            code: .wrongPhase,
            message: 'Play a Counter card or pass Counter Step.',
          ),
        );
      }
      final defenderBoard = state.boardOf(actor);
      final idx = defenderBoard.hand.indexWhere(
        (c) => c.instanceId == action.handInstanceId,
      );
      if (idx == -1) {
        return const EngineErr(
          RuleError(code: .cardNotFound, message: 'Counter card not in hand.'),
        );
      }
      final card = defenderBoard.hand[idx];
      final def = catalog.require(card.cardId);

      // Character Counter (+1000 / +2000 from hand)
      final counter = state.counterOf(card, catalog);
      if (def.type == .character || counter > 0) {
        if (counter <= 0) {
          return EngineErr(
            RuleError(
              code: .invalidCounter,
              message: '${def.nameWithId} has no Counter value.',
            ),
          );
        }
        final remainingHand = List<CardInstance>.of(defenderBoard.hand)
          ..removeAt(idx);
        var next = _bumpSeq(state)
            .withBoard(
              actor,
              defenderBoard.copyWith(
                hand: remainingHand,
                trash: [...defenderBoard.trash, card],
              ),
            )
            .copyWith(
              battle: battle.copyWith(
                counterPowerBonus: battle.counterPowerBonus + counter,
              ),
            );
        next = _appendLog(
          next,
          actor: actor,
          type: 'counterPlayed',
          kind: 'counter',
          sourceInstanceId: card.instanceId,
          targetInstanceIds: [battle.targetInstanceId],
          message:
              '${actor.name.toUpperCase()} countered with ${def.nameWithId} '
              '(+$counter)${_powerNow(next, battle.targetInstanceId)}.',
          explained: {card.instanceId},
        );
        return EngineOk(next);
      }

      // Counter Event (pays active Energy and runs counter ability)
      if (def.type == .event && def.abilitiesFor(.counter).isNotEmpty) {
        final cost = state.effectiveCost(card, catalog);
        if (defenderBoard.activeEnergy < cost) {
          return EngineErr(
            RuleError(
              code: .insufficientEnergy,
              message:
                  'Need $cost active Energy to play Counter Event ${def.nameWithId}.',
            ),
          );
        }
        final ability = def.abilitiesFor(.counter).first;
        final remainingHand = List<CardInstance>.of(defenderBoard.hand)
          ..removeAt(idx);
        var next = _bumpSeq(state).withBoard(
          actor,
          defenderBoard.copyWith(
            activeEnergy: defenderBoard.activeEnergy - cost,
            restedEnergy: defenderBoard.restedEnergy + cost,
            hand: remainingHand,
            trash: [...defenderBoard.trash, card],
          ),
        );
        next = _appendLog(
          next,
          actor: actor,
          type: 'counterEventPlayed',
          kind: 'counter',
          sourceInstanceId: card.instanceId,
          targetInstanceIds: [battle.targetInstanceId],
          message:
              '${actor.name.toUpperCase()} played the '
              '[${catalog.words.counter}] ${def.nameWithId} for $cost ${catalog.words.energy}.',
          explained: {card.instanceId},
          explainsEnergy: true,
        );
        // Its own effects come before the reactions to it, and can ask.
        next = _remember(next, .eventPlayed, actor, card);
        if (next.conditionsMet(
              actor,
              ability.conditions,
              catalog,
              sourceInstanceId: card.instanceId,
            ) &&
            _canPayCosts(next, actor, card, ability.costs) == null) {
          final chosen = _chosenCosts(
            next,
            actor,
            card,
            ability.costs,
            effects: ability.effects,
          );
          next = _payCosts(next, actor, card, ability.costs);
          next = _executeEffectQueue(
            next,
            controller: actor,
            sourceInstanceId: card.instanceId,
            abilityId: ability.id,
            effects: [...chosen, ...ability.effects],
          );
        }
        return EngineOk(_reactToEvent(next, actor, card));
      }

      return EngineErr(
        RuleError(
          code: .invalidCounter,
          message: '${def.nameWithId} cannot be played during Counter Step.',
        ),
      );
    }

    return const EngineErr(
      RuleError(code: .wrongPhase, message: 'Unexpected battle step.'),
    );
  }

  /// Compares both sides of the attack, and applies the result.
  GameState _dealDamage(GameState before) {
    final state = catalog.triggersInUse.contains(AbilityTrigger.onBattleEnd)
        ? before.copyWith(battle: before.battle!.copyWith(beforeDamage: before))
        : before;
    final battle = state.battle!;
    final attackerFound = state.findInPlay(battle.attackerInstanceId);
    final targetFound = state.findInPlay(battle.targetInstanceId);
    if (attackerFound == null || targetFound == null) {
      return state;
    }
    final attacker = attackerFound.$2;
    final target = targetFound.$2;
    final attackerPower = state.effectivePower(
      battle.attackerSeat,
      attacker,
      catalog,
    );
    final defenderPower = state.effectivePower(
      battle.defenderSeat,
      target,
      catalog,
    );

    final targetDef = catalog.require(target.cardId);
    final hits =
        attackerPower > defenderPower ||
        attackerPower == defenderPower && _rules.tieHits;
    final attackerFalls =
        _rules.weakerAttackerFalls &&
        attackerPower <= defenderPower &&
        targetDef.type == .character;
    var next = state;
    if (!hits) {
      next = _appendLog(
        next,
        actor: battle.defenderSeat,
        type: 'attackBlockedOrDefended',
        kind: 'battle',
        sourceInstanceId: battle.attackerInstanceId,
        targetInstanceIds: [battle.targetInstanceId],
        message: 'The attack failed ($attackerPower against $defenderPower).',
      );
    } else {
      next = _appendLog(
        next,
        actor: battle.attackerSeat,
        type: 'attackHit',
        kind: 'battle',
        sourceInstanceId: battle.attackerInstanceId,
        targetInstanceIds: [battle.targetInstanceId],
        message: 'The attack hit ($attackerPower against $defenderPower).',
      );
    }
    if (targetDef.type == .character) {
      next = _remember(next, .battledCharacter, battle.attackerSeat, attacker);
    }
    if (catalog.require(attacker.cardId).type == .character) {
      next = _remember(next, .battledCharacter, battle.defenderSeat, target);
    }
    if (!hits || targetDef.type == .character) {
      final fallen = [
        if (hits) target.instanceId,
        if (attackerFalls) attacker.instanceId,
      ];
      return _offerInstead(
            next,
            PendingRemoval(
              controller: battle.attackerSeat,
              sourceInstanceId: attacker.instanceId,
              abilityId: _byTheRules,
              effect: null,
              targetIds: fallen,
              leaving: fallen.toSet(),
            ),
          ) ??
          _koInBattle(next, fallen);
    }

    return _offerInstead(
          next,
          _damage(
            next,
            battle.defenderSeat,
            controller: battle.attackerSeat,
            sourceInstanceId: attacker.instanceId,
            abilityId: _byTheRules,
          ),
        ) ??
        _hitLeader(next);
  }

  /// Deals the damage of the attack to the Leader, if nothing replaces it.
  GameState _hitLeader(GameState state) {
    final battle = state.battle!;
    final attacker = state.findInPlay(battle.attackerInstanceId)!.$2;
    final defenderBoard = state.boardOf(battle.defenderSeat);
    if (defenderBoard.life.isEmpty) {
      return _finishMatch(
        state,
        winner: battle.attackerSeat,
        reason: .zeroLifeDamage,
        actor: battle.attackerSeat,
        message:
            '${battle.attackerSeat.name.toUpperCase()} dealt the last damage at 0 ${catalog.words.life}!',
      );
    }

    final requestedHits = state.hasKeyword(attacker, .doubleAttack, catalog)
        ? 2
        : 1;
    return state.copyWith(
      battle: battle.copyWith(
        step: .damage,
        remainingLeaderDamage: min(requestedHits, defenderBoard.life.length),
      ),
    );
  }

  /// K.O.s those of [fallen] that nothing keeps in play after an attack.
  GameState _koInBattle(GameState state, List<String> fallen) {
    final battle = state.battle!;
    var next = _koCharactersBatch(
      state,
      fallen,
      savedBy: .battleProof,
      inBattle: true,
    );
    for (final (winner, loser) in [
      (battle.attackerInstanceId, battle.targetInstanceId),
      (battle.targetInstanceId, battle.attackerInstanceId),
    ]) {
      if (fallen.contains(loser) && next.findInPlay(loser) == null) {
        next = _react(
          next,
          .onBattleKo,
          _Happening(seen: next, cards: {winner}, inBattle: true),
        );
      }
    }
    // What the fallen do comes after the attack, if nothing else does.
    final (phase, done) = _phaseOf(next);
    return done == phase.auto.length && _exitOf(next) == finishPhase
        ? _endBattle(next)
        : next;
  }

  /// Ends the battle, after the abilities that react to its end.
  GameState _endBattle(GameState state) {
    final battle = state.battle!;
    final triggers = [
      if (battle.beforeDamage case final seen?)
        ..._collectBattleTriggers(state, .onBattleEnd, seen),
      ...battle.atEnd,
    ];
    return triggers.isEmpty
        ? _cleanupBattle(state)
        : _enqueueTriggers(
            state.copyWith(battle: battle.copyWith(isOver: true)),
            triggers,
          );
  }

  GameState _cleanupBattle(GameState state) => _withoutModifiers(
    state.copyWith(clearBattle: true),
    (duration, _) => duration == .thisBattle ? null : duration,
  );
}
