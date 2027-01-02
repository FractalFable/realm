part of '../solo_bot.dart';

/// Which cards the bot chooses for an effect or a cost.
extension _BotTargets on SoloBot {
  GameAction _chooseTargets(
    GameState state,
    PlayerSeat seat,
    SelectTargetsPrompt prompt,
    List<GameAction> legal,
  ) {
    final effect = switch (prompt.pendingEffect) {
      // The first effect says best what the choice is for.
      final WithTargetEffect step =>
        step.unfolded.whereType<TargetedEffect>().firstOrNull ?? step,
      PayOrMoreEffect(:final cost) => cost.step,
      final step => step,
    };
    if (effect is ReturnEnergyEffect && effect.detaches) {
      // From a card that cannot use it any more in this turn, if there is one.
      return legal.firstWhere(
        (action) =>
            action is SelectTargetsAction &&
            action.targetInstanceIds.every((id) {
              final card = state.findInPlay(id)?.$2;
              return card != null &&
                  (card.rested || state.waitsToAttack(card, catalog));
            }),
        orElse: () => legal.first,
      );
    }
    if (effect is UseLifeTriggerEffect) {
      final best = _bestLifeTrigger(
        state,
        seat,
        effect,
        prompt.sourceInstanceId,
      );
      return prompt.minTargets > 0 && !legal.contains(best)
          ? legal.first
          : best;
    }
    if (effect is ReturnEnergyEffect) {
      // The first is a rested one, if there is any.
      return legal.first;
    }
    if (prompt.pendingEffect is PayOrMoreEffect &&
        areAboutPaidCards(prompt.remainingEffects)) {
      return _chooseHandTrash(state, seat, _payingWell(state, prompt, legal));
    }
    if (effect is MoveCardsEffect &&
        effect.to.isLife &&
        effect.target.owner == .self &&
        effect.target.zone == .hand) {
      return _chooseHandTrash(state, seat, [
        for (final action in legal)
          if (action is SelectTargetsAction &&
              action.targetInstanceIds.isNotEmpty)
            action,
      ]);
    }
    if (effect is RedirectAttackEffect) {
      final shield = _shieldFor(
        state,
        seat,
        effect.target,
        prompt.sourceInstanceId,
      );
      return legal.firstWhere(
        (action) =>
            action is SelectTargetsAction &&
            (shield == null
                ? action.targetInstanceIds.isEmpty
                : action.targetInstanceIds.contains(shield)),
        orElse: () => legal.first,
      );
    }
    if (effect is SwapBasePowerEffect) {
      return _bestSwap(state, seat, effect, prompt.sourceInstanceId, [
            for (final action in legal)
              if (action is SelectTargetsAction &&
                  action.targetInstanceIds.length == 1)
                action,
          ]) ??
          _findEmptyTargetSelection(legal) ??
          legal.first;
    }
    if (effect is PlayCardEffect &&
        effect.chosenId != null &&
        prompt.controller == seat) {
      return _chooseWhoMakesRoom(state, seat, legal);
    }
    if (effect is DrawThenTrashEffect ||
        prompt.controller != seat ||
        effect is TargetedEffect &&
            effect.target.owner == .self &&
            prompt.minTargets > 0 ||
        effect is MoveCardsEffect &&
            effect.target.zones.contains(TargetZone.hand)) {
      return _chooseHandTrash(state, seat, legal);
    }
    if (effect is ReturnFromTrashEffect ||
        effect is PlayCardEffect ||
        effect is ActivateEventEffect ||
        effect is MoveCardsEffect && effect.target.zone == .trash) {
      // Nobody has to make room for a card that is worth less.
      final worthIt = effect is! PlayCardEffect
          ? legal
          : [
              for (final action in legal)
                if (action is! SelectTargetsAction ||
                    action.targetInstanceIds.every(
                      (id) => _isWorthRoom(state, seat, id),
                    ))
                  action,
            ];
      final first = _chooseTrashTarget(
        state,
        seat,
        worthIt.isEmpty ? legal : worthIt,
      );
      return effect is PlayCardEffect && prompt.maxTargets > 1
          ? _withMore(
              state,
              prompt,
              first,
              _byWorth(state, seat, prompt.candidateInstanceIds),
              limit:
                  catalog.rules.maxCharacters -
                  state.boardOf(seat).characters.length,
            )
          : first;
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
      MoveCardsEffect() ||
      RestTargetEffect() => true,
      ModifyPowerEffect(value: _?, :final target) ||
      ModifyCostEffect(value: _?, :final target) => target.owner != .self,
      ModifyPowerEffect(:final delta) => delta < 0,
      SetBasePowerEffect(:final target) ||
      SwapBasePowerEffect(:final target) => target.owner == .opponent,
      ModifyCostEffect(:final delta) => delta < 0,
      GrantKeywordEffect(:final keyword) => keyword.hinders,
      AttachEnergyEffect(:final owner) => owner == .opponent,
      ReturnFromTrashEffect() ||
      PlayFromTrashEffect() ||
      DrawThenTrashEffect() ||
      SetActiveEffect() ||
      AttachRestedEnergyEffect() ||
      DrawCardsEffect() ||
      AddEnergyEffect() ||
      SearchTopDeckEffect() ||
      RevealTopDeckEffect() ||
      ArrangeCardsEffect() ||
      TrashTopLifeEffect() ||
      TrashDownToEffect() ||
      TrashFaceUpLifeEffect() ||
      PlayCardEffect() ||
      ActivateEventEffect() ||
      RedirectAttackEffect() ||
      WithTargetEffect() ||
      PayOrMoreEffect() ||
      SetEnergyActiveEffect() ||
      RestEnergyCardsEffect() ||
      RevealFromHandEffect() ||
      ReturnEnergyEffect() ||
      ConditionalEffect() ||
      UseAbilityEffect() ||
      TurnLifeEffect() ||
      ChooseOneEffect() ||
      MayDoEffect() ||
      PutOffEffect() ||
      OpponentDoesEffect() ||
      UseLifeTriggerEffect() ||
      ExtraTurnEffect() ||
      WinMatchEffect() ||
      DealDamageEffect() ||
      RevealHandEffect() ||
      ForbidEffect() ||
      GuessTopDeckEffect() ||
      ModifyCounterEffect() ||
      CardRuleEffect() ||
      RecoverLifeFromDeckEffect() => false,
    };

    // Counter Event played during our opponent's attack: buff the battle target!
    SelectTargetsAction? fighter;
    final battle = state.battle;
    if (!isHarmful && battle != null && battle.defenderSeat == seat) {
      for (final action in singleTargets) {
        if (action.targetInstanceIds.first == battle.targetInstanceId) {
          fighter = action;
        }
      }
    }
    // [When Attacking] self-buff: buff the active attacker if eligible.
    if (!isHarmful && battle != null && battle.attackerSeat == seat) {
      for (final action in singleTargets) {
        if (action.targetInstanceIds.first == battle.attackerInstanceId) {
          fighter = action;
        }
      }
    }
    // Costs of any size stay as small as they can be.
    final several =
        prompt.maxTargets > 1 && prompt.pendingEffect is! PayOrMoreEffect;
    if (fighter != null && !several) {
      return fighter;
    }

    // [effect] is only the first of several. If that rests the card and a later
    // one keeps it rested, it also loses its next attack.
    final staysRested = switch (prompt.pendingEffect) {
      WithTargetEffect(:final effects) => effects.any(
        (step) => step is GrantKeywordEffect && step.keyword == .staysRested,
      ),
      _ => false,
    };
    SelectTargetsAction? best;
    var bestScore = -1000000;
    final useful = <(String, int)>[];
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
          ? _scoreOpponentThreat(
              state,
              owner,
              card,
              effect,
              staysRested: staysRested,
            )
          : _scoreFriendlyBuffTarget(state, seat, card, effect);
      if (identical(action, fighter)) {
        useful.add((targetId, 1000000));
      } else if (score > 0) {
        useful.add((targetId, score));
      }
      if (score > bestScore) {
        bestScore = score;
        best = action;
      }
    }

    if (several && useful.length > 1) {
      useful.sort((a, b) => b.$2.compareTo(a.$2));
      final ranked = [for (final (id, _) in useful) id];
      return _withMore(
        state,
        prompt,
        SelectTargetsAction(targetInstanceIds: [ranked.first]),
        ranked,
        limit: prompt.maxTargets,
      );
    }
    return fighter ?? best ?? emptySelection ?? singleTargets.first;
  }

  /// Those of [legal] that pay with cards for which the rest of the ability
  /// finds something, or all of them if there are none.
  List<GameAction> _payingWell(
    GameState state,
    SelectTargetsPrompt prompt,
    List<GameAction> legal,
  ) {
    final cards = {
      for (final card in [
        ...state.cardsInPlay(prompt.controller),
        ...state.boardOf(prompt.controller).hand,
        ...state.boardOf(prompt.controller).trash,
      ])
        card.instanceId: catalog.of(card),
    };
    final source = cards[prompt.sourceInstanceId];
    if (source == null) {
      return legal;
    }
    bool isGood(GameAction action) {
      final ids = action is SelectTargetsAction
          ? action.targetInstanceIds
          : const <String>[];
      final steps = _stepsNow(
        state,
        prompt.controller,
        prompt.sourceInstanceId,
        source,
        withPaid(
          prompt.remainingEffects,
          ids.length,
          ids: ids,
          names: {for (final id in ids) ...?cards[id]?.names},
        ),
      );
      return steps.whereType<TargetedEffect>().every(
        (step) => _hasMatchingTarget(
          state,
          prompt.controller,
          step.target,
          sourceInstanceId: prompt.sourceInstanceId,
        ),
      );
    }

    final good = legal.where(isGood).toList();
    return good.isEmpty ? legal : good;
  }

  GameAction _chooseHandTrash(
    GameState state,
    PlayerSeat seat,
    List<GameAction> legal,
  ) {
    final board = state.boardOf(seat);
    final handById = {
      for (final c in [...board.hand, ...board.characters, ...board.trash])
        c.instanceId: c,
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
        final def = catalog.of(card);
        total += (def.cost ?? 0) * 1000 + def.counter + (def.power ?? 0) ~/ 10;
      }
      if (total < lowestValue) {
        lowestValue = total;
        best = action;
      }
    }
    return best ?? legal.first;
  }

  /// The Character of [seat] that is worth the least, as [_isWorthRoom] counts.
  GameAction _chooseWhoMakesRoom(
    GameState state,
    PlayerSeat seat,
    List<GameAction> legal,
  ) {
    final worth = {
      for (final card in state.boardOf(seat).characters)
        card.instanceId: _printedWorth(card),
    };
    int worthOf(SelectTargetsAction action) =>
        action.targetInstanceIds.fold(0, (sum, id) => sum + (worth[id] ?? 0));
    return legal.whereType<SelectTargetsAction>().reduce(
      (a, b) => worthOf(b) < worthOf(a) ? b : a,
    );
  }

  int _printedWorth(CardInstance card) {
    final def = catalog.of(card);
    return (def.cost ?? 0) * 1200 + (def.power ?? 0) ~/ 10;
  }

  /// [ids] of cards of [seat] out of play, the most useful first.
  List<String> _byWorth(GameState state, PlayerSeat seat, List<String> ids) {
    final board = state.boardOf(seat);
    return [
      for (final card in [
        ...board.trash,
        ...board.hand,
      ]..sort((a, b) => _printedWorth(b).compareTo(_printedWorth(a))))
        if (ids.contains(card.instanceId)) card.instanceId,
    ];
  }

  GameAction _chooseTrashTarget(
    GameState state,
    PlayerSeat seat,
    List<GameAction> legal,
  ) {
    final board = state.boardOf(seat);
    final trashById = {
      for (final c in [...board.trash, ...board.hand]) c.instanceId: c,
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
      final def = catalog.of(card);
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
    EffectStep effect, {
    required bool staysRested,
  }) {
    final power = state.effectivePower(owner, card, catalog);
    final cost = state.effectiveCost(card, catalog);
    var score = power + cost * 1200;
    final loss = Hindrance(
      state,
      catalog,
      owner,
    ).lossOf(card, effect, staysRested: staysRested);
    if (loss != null) {
      // How strong the card is only decides between equal losses.
      return loss + score ~/ 100;
    }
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
    if (effect is GrantKeywordEffect &&
        effect.keyword == .staysRested &&
        !card.rested) {
      score -= 50000;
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
    final def = catalog.of(card);
    final power = state.effectivePower(seat, card, catalog);
    bool has(CardKeyword keyword) => state.hasKeyword(card, keyword, catalog);
    final canAttack = _canAttackThisTurn(state, card);

    if (effect is SetActiveEffect) {
      final canAttackIfActive =
          def.type == .leader || !state.waitsToAttack(card, catalog);
      var score = power;
      if (card.rested) {
        score += 10000;
      }
      if (canAttackIfActive) {
        score += 8000;
      }
      if (has(.doubleAttack) || has(.banish)) {
        score += 3000;
      }
      if (has(.blocker)) {
        score += 2000;
      }
      return score;
    }

    var score = power;
    if (canAttack) {
      score += 12000;
      if (has(.doubleAttack)) {
        score += 4000;
      }
      if (has(.banish)) {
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
    } else if (has(.blocker) && !card.rested) {
      score += 2000;
    }
    return score;
  }
}
