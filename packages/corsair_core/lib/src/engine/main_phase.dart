part of '../game_engine.dart';

/// What a player can do in the main phase, besides attacks.
extension _MainPhase on GameEngine {
  EngineResult<GameState> _applyAttachEnergy(
    GameState state,
    PlayerSeat actor,
    AttachEnergyAction action,
  ) {
    if (action.amount <= 0) {
      return const EngineErr(
        RuleError(
          code: .insufficientEnergy,
          message: 'Must attach at least 1 Energy.',
        ),
      );
    }
    final board = state.boardOf(actor);
    if (board.activeEnergy < action.amount) {
      return const EngineErr(
        RuleError(
          code: .insufficientEnergy,
          message: 'Not enough active Energy to attach.',
        ),
      );
    }

    if (board.leader.instanceId == action.targetInstanceId) {
      var next = _bumpSeq(state).withBoard(
        actor,
        board.copyWith(
          activeEnergy: board.activeEnergy - action.amount,
          leader: board.leader.copyWith(
            attachedEnergy: board.leader.attachedEnergy + action.amount,
          ),
        ),
      );
      next = _appendLog(
        next,
        actor: actor,
        type: 'energyAttached',
        kind: 'energy',
        targetInstanceIds: [board.leader.instanceId],
        message:
            '${actor.name.toUpperCase()} attached ${action.amount} '
            '${catalog.words.energy} to ${catalog.require(board.leader.cardId).nameWithId}'
            '${_powerNow(next, board.leader.instanceId)}.',
        explainsEnergy: true,
      );
      return EngineOk(_reactToAttached(next, action.targetInstanceId));
    }

    final idx = board.characters.indexWhere(
      (c) => c.instanceId == action.targetInstanceId,
    );
    if (idx == -1) {
      return const EngineErr(
        RuleError(
          code: .cardNotFound,
          message: 'Target Leader or Character not found on your board.',
        ),
      );
    }
    final updatedChars = List<CardInstance>.of(board.characters);
    final target = updatedChars[idx];
    updatedChars[idx] = target.copyWith(
      attachedEnergy: target.attachedEnergy + action.amount,
    );
    var next = _bumpSeq(state).withBoard(
      actor,
      board.copyWith(
        activeEnergy: board.activeEnergy - action.amount,
        characters: updatedChars,
      ),
    );
    next = _appendLog(
      next,
      actor: actor,
      type: 'energyAttached',
      kind: 'energy',
      targetInstanceIds: [target.instanceId],
      message:
          '${actor.name.toUpperCase()} attached ${action.amount} '
          '${catalog.words.energy} to ${catalog.of(target).nameWithId}'
          '${_powerNow(next, target.instanceId)}.',
      explainsEnergy: true,
    );
    return EngineOk(_reactToAttached(next, target.instanceId));
  }

  EngineResult<GameState> _applyPlayCard(
    GameState state,
    PlayerSeat actor,
    PlayCardAction action,
  ) {
    final board = state.boardOf(actor);
    final handIdx = board.hand.indexWhere(
      (c) => c.instanceId == action.handInstanceId,
    );
    if (handIdx == -1) {
      return const EngineErr(
        RuleError(code: .cardNotFound, message: 'Card not found in hand.'),
      );
    }

    final card = board.hand[handIdx];
    final def = catalog.of(card);
    if (!state.mayPlay(actor, card, catalog, fromHand: true)) {
      return EngineErr(
        RuleError(
          code: .abilityUnavailable,
          message: 'An effect keeps you from playing ${def.nameWithId} now.',
        ),
      );
    }
    final cost = state.playCost(actor, card, catalog);
    if (board.activeEnergy < cost) {
      return EngineErr(
        RuleError(
          code: .insufficientEnergy,
          message: 'Need $cost active Energy to play ${def.nameWithId}.',
        ),
      );
    }

    final remainingHand = List<CardInstance>.of(board.hand)..removeAt(handIdx);
    var updatedBoard = board.copyWith(
      activeEnergy: board.activeEnergy - cost,
      restedEnergy: board.restedEnergy + cost,
      hand: remainingHand,
    );

    if (def.type == .character) {
      final chars = List<CardInstance>.of(updatedBoard.characters);
      final trash = List<CardInstance>.of(updatedBoard.trash);
      var restedEnergy = updatedBoard.restedEnergy;

      if (chars.length >= _rules.maxCharacters) {
        final trashId = action.trashCharacterInstanceId;
        if (trashId == null || _rules.fullBoard == .refuse) {
          return EngineErr(
            RuleError(
              code: .boardFull,
              message:
                  'Character area is full (${_rules.maxCharacters})'
                  '${_rules.fullBoard == .replace ? '; choose a Character to trash.' : '.'}',
            ),
          );
        }
        final trashIdx = chars.indexWhere((c) => c.instanceId == trashId);
        if (trashIdx == -1) {
          return const EngineErr(
            RuleError(
              code: .cardNotFound,
              message: 'Overflow Character to trash was not found in play.',
            ),
          );
        }
        final removed = chars.removeAt(trashIdx);
        restedEnergy += removed.attachedEnergy;
        trash.add(removed.copyWith(attachedEnergy: 0, rested: false));
      } else if (action.trashCharacterInstanceId != null) {
        return const EngineErr(
          RuleError(
            code: .invalidTarget,
            message: 'Cannot overflow-trash when Character area is not full.',
          ),
        );
      }

      if (action.spot case final spot?) {
        final there = board.characterOn(spot)?.instanceId;
        if (spot < 0 ||
            spot >= _rules.maxCharacters ||
            there != null && there != action.trashCharacterInstanceId) {
          return EngineErr(
            RuleError(
              code: .invalidTarget,
              message: 'There is no free place ${spot + 1}.',
            ),
          );
        }
      }

      chars.add(
        card.copyWith(
          turnPlayed: state.turnNumber,
          rested: state.leaderHas(actor, .playsRested, catalog),
          usedOncePerTurnAbilityIds: const {},
        ),
      );
      updatedBoard = updatedBoard.copyWith(
        characters: chars,
        newSpot: action.spot,
        trash: trash,
        restedEnergy: restedEnergy,
      );
    } else if (def.type == .stage) {
      final trash = List<CardInstance>.of(updatedBoard.trash);
      if (updatedBoard.stage != null) {
        trash.add(updatedBoard.stage!.copyWith(rested: false));
      }
      updatedBoard = updatedBoard.copyWith(
        stage: card.copyWith(
          turnPlayed: state.turnNumber,
          rested: false,
          usedOncePerTurnAbilityIds: const {},
        ),
        trash: trash,
      );
    } else if (def.type == .event) {
      if (def.abilitiesFor(.onPlay).isEmpty) {
        return EngineErr(
          RuleError(
            code: .wrongPhase,
            message: '${def.nameWithId} is a Counter-only Event.',
          ),
        );
      }
      updatedBoard = updatedBoard.copyWith(
        trash: [...updatedBoard.trash, card],
      );
    } else {
      return const EngineErr(
        RuleError(
          code: .cardNotFound,
          message: 'Leaders cannot be played from hand.',
        ),
      );
    }

    var next = _bumpSeq(state).withBoard(actor, updatedBoard);
    next = _appendLog(
      next,
      actor: actor,
      type: 'cardPlayed',
      kind: 'play',
      sourceInstanceId: card.instanceId,
      targetInstanceIds: [
        if (action.trashCharacterInstanceId != null)
          action.trashCharacterInstanceId!,
      ],
      message:
          '${actor.name.toUpperCase()} played ${def.nameWithId} for $cost ${catalog.words.energy}.',
      explained: {card.instanceId},
      explainsEnergy: true,
    );

    if (state.discountsOf(actor, card, catalog) case final used
        when used.isNotEmpty) {
      next = next.copyWith(
        keywordModifiers: [
          for (final m in next.keywordModifiers)
            if (!used.contains(m)) m,
        ],
      );
    }

    // Resolve [On Play] / [Main] abilities on the played card via the trigger queue.
    next = _asNewCard(next, card);
    next = _reactToLeaving(state, next);
    // It was not there yet when it got its room.
    next = next.copyWith(
      pendingTriggers: [
        for (final t in next.pendingTriggers)
          if (t.trigger != .onCharacterLeft ||
              t.sourceInstanceId != card.instanceId)
            t,
      ],
    );
    return EngineOk(_reactToPlay(next, actor, card, from: .hand));
  }

  EngineResult<GameState> _applyActivateAbility(
    GameState state,
    PlayerSeat actor,
    ActivateAbilityAction action,
  ) {
    final found = state.findInPlay(action.sourceInstanceId);
    if (found == null || found.$1 != actor) {
      return const EngineErr(
        RuleError(
          code: .cardNotFound,
          message: 'Source card not found on your board.',
        ),
      );
    }
    final card = found.$2;
    final def = catalog.of(card);
    CardAbility? ability;
    for (final candidate in def.abilitiesFor(.activateMain)) {
      if (candidate.id == action.abilityId) {
        ability = candidate;
        break;
      }
    }
    if (ability == null) {
      return const EngineErr(
        RuleError(
          code: .abilityUnavailable,
          message: 'Matching [Activate: Main] ability not found.',
        ),
      );
    }
    final refusal = _canActivateAbility(state, actor, card, ability);
    if (refusal != null) {
      return EngineErr(refusal);
    }

    var next = _bumpSeq(state);
    // Bots use a free ability only once, so that they come to an end.
    if (ability.oncePerTurn || ability.costs.isEmpty) {
      next = _updateInPlayCard(
        next,
        actor,
        card.instanceId,
        (c) => c.copyWith(
          usedOncePerTurnAbilityIds: {
            ...c.usedOncePerTurnAbilityIds,
            ability!.id,
          },
        ),
      );
    }
    final chosen = _chosenCosts(
      next,
      actor,
      card,
      ability.costs,
      effects: ability.effects,
    );
    next = _payCosts(next, actor, card, ability.costs);
    next = _appendLog(
      next,
      actor: actor,
      type: 'abilityActivated',
      kind: 'ability',
      sourceInstanceId: card.instanceId,
      message:
          '${actor.name.toUpperCase()} used '
          '${_abilityNameOf(ability.trigger)} of ${def.nameWithId}.',
      abilityId: ability.id,
    );
    next = _executeEffectQueue(
      next,
      controller: actor,
      sourceInstanceId: card.instanceId,
      abilityId: ability.id,
      effects: [...chosen, ...ability.effects],
    );
    return EngineOk(next);
  }

  RuleError? _canActivateAbility(
    MatchView state,
    PlayerSeat actor,
    CardInstance card,
    CardAbility ability,
  ) {
    if (state.hasKeyword(card, .silenced, catalog)) {
      return const RuleError(
        code: .abilityUnavailable,
        message: 'An effect has turned off the abilities of this card.',
      );
    }
    if (card.attachedEnergy < ability.energyRequired) {
      return RuleError(
        code: .insufficientEnergy,
        message: 'Requires [Energy x${ability.energyRequired}] attached.',
      );
    }
    if (ability.oncePerTurn &&
        card.usedOncePerTurnAbilityIds.contains(ability.id)) {
      return const RuleError(
        code: .abilityUnavailable,
        message: 'This [Once Per Turn] ability was already used this turn.',
      );
    }
    if (!state.conditionsMet(
      actor,
      ability.conditions,
      catalog,
      sourceInstanceId: card.instanceId,
    )) {
      return const RuleError(
        code: .abilityUnavailable,
        message: 'Ability conditions are not met.',
      );
    }
    return _canPayCosts(state, actor, card, ability.costs);
  }
}
