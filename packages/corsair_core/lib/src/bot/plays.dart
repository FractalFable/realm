part of '../solo_bot.dart';

/// The main phase: which card the bot plays, and when.
extension _BotPlays on SoloBot {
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

    // If the attacks can win now, nothing else matters.
    if (chooseLethal(state, seat, legal) case final move?) {
      return move;
    }

    // 2. Play affordable Characters, Stages, and productive [Main] Events. One
    // that does nothing for the attacks waits until they are over, because
    // what they set off could remove it.
    final playAction = _chooseBestCardPlay(state, seat, legal);
    final waits = playAction != null && canPlayAfterAttacks(state, playAction);
    if (playAction != null && !waits) {
      return playAction;
    }
    final spare =
        state.boardOf(seat).activeEnergy -
        (waits ? _energyForWaiting(state, seat, legal) : 0);

    // 3. Post-play [Activate: Main] abilities (restand, rest blockers, buffs).
    final postAbility = _chooseBestAbility(
      state,
      seat,
      legal,
      prePlayOnly: false,
      spareEnergy: waits ? spare : null,
    );
    if (postAbility != null) {
      return postAbility;
    }

    // 4. Attach the Energy for one attack, then attack. The rest stays active,
    // so the opponent can't tell what comes, and the bot can still react.
    final attackAction = _chooseNextOfAttacks(state, seat, legal, spare);
    if (attackAction != null) {
      return attackAction;
    }
    if (playAction != null) {
      return playAction;
    }

    // 5. End turn when no productive moves remain.
    for (final action in legal) {
      if (action is EndMainPhaseAction) {
        return action;
      }
    }
    return legal.last;
  }

  /// The Energy for the Characters that [canPlayAfterAttacks] is true for,
  /// most expensive first, as [_chooseBestCardPlay] mostly takes them.
  int _energyForWaiting(
    GameState state,
    PlayerSeat seat,
    List<GameAction> legal,
  ) {
    final board = state.boardOf(seat);
    final waiting = {
      for (final action in legal)
        if (action is PlayCardAction && canPlayAfterAttacks(state, action))
          action.handInstanceId,
    };
    final costs = [
      for (final card in board.hand)
        if (waiting.contains(card.instanceId))
          state.playCost(seat, card, catalog),
    ]..sort((a, b) => b - a);
    var energy = 0;
    for (final cost in costs) {
      if (energy + cost <= board.activeEnergy) {
        energy += cost;
      }
    }
    return energy;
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
      final def = catalog.of(card);
      final cost = state.playCost(seat, card, catalog);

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
        final steps = _stepsNow(
          state,
          seat,
          card.instanceId,
          def,
          ability.effects,
        );
        final hasRemoval = steps.any(
          (e) =>
              e is KoTargetEffect ||
              e is KoAllEffect ||
              e is BounceToHandEffect ||
              e is BottomDeckEffect ||
              e is MoveCardsEffect && e.target.owner == .opponent,
        );
        final hasRest = steps.any((e) => e is RestTargetEffect);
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
          final victimDef = catalog.of(victimCard);
          final victimCost = victimDef.cost ?? 0;
          if (victimCard.turnPlayed == state.turnNumber ||
              cost < victimCost + 2 ||
              (state.hasKeyword(victimCard, .blocker, catalog) &&
                  !def.hasKeyword(.blocker))) {
            continue;
          }
        }

        // Avoid decking out via mandatory draw/life-recover [On Play].
        final onPlay = _onPlayOf(state, seat, def);
        final onPlaySteps = _stepsNow(
          state,
          seat,
          card.instanceId,
          def,
          onPlay.firstOrNull?.effects ?? const [],
        );
        if (onPlay.isNotEmpty) {
          var dangerousDeckOut = false;
          var badReturnEnergy = false;
          for (final step in onPlaySteps) {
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
                onPlaySteps,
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
        if ((def.hasKeyword(.rush) || catalog.rules.attacksWhenPlayed) &&
            state.turnNumber >= catalog.rules.firstAttackTurn) {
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
          for (final step in onPlaySteps) {
            switch (step) {
              case KoTargetEffect(:final target) ||
                  BounceToHandEffect(:final target) ||
                  BottomDeckEffect(:final target):
                if (_hasMatchingTarget(
                  state,
                  seat,
                  target,
                  effect: step,
                  sourceInstanceId: card.instanceId,
                )) {
                  score += 3600;
                }
              case KoAllEffect():
                final oppHits = _koHits(
                  state,
                  seat,
                  step,
                  opp.characters,
                  card.instanceId,
                );
                final selfHits = _koHits(
                  state,
                  seat,
                  step,
                  board.characters,
                  card.instanceId,
                );
                if (oppHits > selfHits) {
                  score += (oppHits - selfHits) * 2800;
                }
              case GrantKeywordEffect(:final target):
                if (_hasMatchingTarget(
                  state,
                  seat,
                  target,
                  effect: step,
                  sourceInstanceId: card.instanceId,
                )) {
                  score += 1200;
                }
              case ReturnFromTrashEffect(:final target):
                if (_hasMatchingTarget(
                  state,
                  seat,
                  target,
                  effect: step,
                  sourceInstanceId: card.instanceId,
                )) {
                  score += 1400;
                }
              case PlayFromTrashEffect(
                :final maxCost,
                :final requiredTrait,
                :final requiredColor,
              ):
                if (board.characters.length < catalog.rules.maxCharacters &&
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
              case TrashDownToEffect(
                :final count,
                :final life,
                owner: .opponent,
              ):
                if ((life ? opp.life : opp.hand).length > count) {
                  score += 2200;
                }
              case TrashDownToEffect():
                break;
              case RecoverLifeFromDeckEffect():
                if (board.life.length <= 4) {
                  score += 1600;
                }
              case DrawCardsEffect() || SearchTopDeckEffect():
                score += 1300;
              case DealDamageEffect(:final owner, :final count):
                score += owner == .opponent
                    ? 2600 * count
                    : board.life.length < count
                    ? -100000
                    : -900 * count;
              case RevealTopDeckEffect() || ArrangeCardsEffect():
                score += 500;
              case RestTargetEffect(:final target):
                if (state.turnNumber >= catalog.rules.firstAttackTurn &&
                    _hasMatchingTarget(
                      state,
                      seat,
                      target,
                      effect: step,
                      sourceInstanceId: card.instanceId,
                    )) {
                  score += 1500;
                }
              case MoveCardsEffect(:final target) ||
                  PlayCardEffect(:final target):
                if (_findsUse(state, seat, step, card.instanceId)) {
                  score += switch (step) {
                    PlayCardEffect() => 2600,
                    _ => target.owner == .opponent ? 3600 : 1400,
                  };
                }
              case SetEnergyActiveEffect(:final count):
                score += min(count, board.restedEnergy + cost) * 900;
              case ConditionalEffect() ||
                  TrashFaceUpLifeEffect() ||
                  UseAbilityEffect() ||
                  TurnLifeEffect() ||
                  ChooseOneEffect() ||
                  MayDoEffect() ||
                  SetBasePowerEffect() ||
                  PutOffEffect() ||
                  OpponentDoesEffect() ||
                  UseLifeTriggerEffect() ||
                  ExtraTurnEffect() ||
                  WinMatchEffect() ||
                  RevealHandEffect() ||
                  SwapBasePowerEffect() ||
                  ForbidEffect() ||
                  GuessTopDeckEffect() ||
                  ModifyCounterEffect() ||
                  CardRuleEffect() ||
                  RevealFromHandEffect() ||
                  RedirectAttackEffect() ||
                  WithTargetEffect() ||
                  PayOrMoreEffect() ||
                  ReturnEnergyEffect():
                break;
              case RestEnergyCardsEffect(:final owner):
                score += owner == .opponent && opp.activeEnergy > 0 ? 700 : 0;
              case ModifyCostEffect(:final delta):
                if (delta < 0 && opp.characters.isNotEmpty) {
                  score += 1200;
                }
              case ModifyPowerEffect(:final delta):
                if (delta > 0 &&
                    state.turnNumber >= catalog.rules.firstAttackTurn) {
                  score += 900;
                } else if (delta < 0 && opp.characters.isNotEmpty) {
                  score += 1400;
                }
              case SetActiveEffect(:final target):
                if (_hasMatchingTarget(
                  state,
                  seat,
                  target,
                  effect: step,
                  sourceInstanceId: card.instanceId,
                )) {
                  score += 1500;
                }
              case AttachEnergyEffect():
                if (_isEffectListBeneficial(
                  state,
                  seat,
                  [step],
                  sourceInstanceId: card.instanceId,
                  allowInBattle: false,
                )) {
                  score += 1000;
                }
              case ActivateEventEffect(:final target):
                if (_hasMatchingTarget(
                  state,
                  seat,
                  target,
                  sourceInstanceId: card.instanceId,
                )) {
                  score += 1800;
                }
              case AttachRestedEnergyEffect():
                if (board.restedEnergy > 0 &&
                    state.turnNumber >= catalog.rules.firstAttackTurn) {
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

  /// Whether the next Energy on the card [instanceId] counts for an
  /// [Activate: Main] ability that it has not used.
  bool _unlocksMainAbility(GameState state, String instanceId) {
    final (_, card) = state.findInPlay(instanceId)!;
    return catalog
        .require(card.cardId)
        .abilitiesFor(.activateMain)
        .any(
          (ability) =>
              ability.energyRequired > card.attachedEnergy &&
              !card.usedOncePerTurnAbilityIds.contains(ability.id),
        );
  }

  /// The only card that can still attack, if there is Energy that nothing else
  /// can use. It makes the attack harder to stop.
  String? _lastWithSpare(
    List<GameAction> legal,
    GameState state,
    PlayerSeat seat,
  ) {
    final board = state.boardOf(seat);
    final attackers = {
      for (final action in legal)
        if (action is DeclareAttackAction) action.attackerInstanceId,
    };
    if (attackers.length != 1 ||
        board.activeEnergy == 0 ||
        !_canUseEnergy(state, seat, attackers.single) ||
        !legal.any(
          (action) =>
              action is AttachEnergyAction &&
              action.targetInstanceId == attackers.single,
        ) ||
        legal.any(
          (action) =>
              action is PlayCardAction || action is ActivateAbilityAction,
        ) ||
        board.hand.any((card) {
          final def = catalog.of(card);
          return def.type == .event &&
              (def.cost ?? 0) > 0 &&
              def.cost! <= board.activeEnergy &&
              def.abilitiesFor(.counter).isNotEmpty;
        })) {
      return null;
    }
    return attackers.single;
  }
}

/// Whether [step] only moves cards that no attack of this turn looks at.
bool _isOnlyAboutCards(EffectStep step) => switch (step) {
  DrawCardsEffect() ||
  DrawThenTrashEffect() ||
  ArrangeCardsEffect() ||
  RecoverLifeFromDeckEffect() => true,
  SearchTopDeckEffect(:final play, :final ifNone) =>
    !play && ifNone.every(_isOnlyAboutCards),
  ConditionalEffect(:final effects, :final otherwise) =>
    effects.every(_isOnlyAboutCards) && otherwise.every(_isOnlyAboutCards),
  _ => false,
};

GameState _withEnergy(
  GameState state,
  PlayerSeat seat,
  AttachEnergyAction action,
) {
  final board = state.boardOf(seat);
  CardInstance given(CardInstance card) =>
      card.instanceId == action.targetInstanceId
      ? card.copyWith(attachedEnergy: card.attachedEnergy + action.amount)
      : card;
  return state.withBoard(
    seat,
    board.copyWith(
      activeEnergy: board.activeEnergy - action.amount,
      leader: given(board.leader),
      characters: [for (final card in board.characters) given(card)],
    ),
  );
}
