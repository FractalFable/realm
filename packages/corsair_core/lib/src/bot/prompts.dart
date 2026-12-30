part of '../solo_bot.dart';

/// What the bot answers when the match asks it something.
extension _BotPrompts on SoloBot {
  GameAction _choosePromptAction(
    GameState state,
    PlayerSeat seat,
    PendingPrompt prompt,
    List<GameAction> legal,
  ) => switch (prompt) {
    ChooseTurnOrderPrompt() => _chooseTurnOrder(state, seat, legal),
    MulliganPrompt() => _chooseMulligan(state, seat, legal),
    final ConfirmAbilityPrompt prompt => _chooseAbility(state, seat, prompt),
    final ChooseOptionPrompt prompt => _chooseOption(state, seat, prompt),
    final ArrangeCardsPrompt prompt => _chooseArrangement(
      state,
      seat,
      prompt,
      legal,
    ),
    LifeTriggerPrompt(:final lifeCard) => _chooseLifeTrigger(
      state,
      seat,
      lifeCard,
      legal,
    ),
    final SelectFromRevealedPrompt prompt => _chooseRevealedCard(
      state,
      seat,
      prompt,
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
      final cost = catalog.of(card).cost ?? 0;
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
      final def = catalog.of(card);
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

  /// The first one that is worth it. If none is, the first one is refused, and
  /// the match asks about the others again.
  ConfirmAbilityAction _chooseAbility(
    GameState state,
    PlayerSeat seat,
    ConfirmAbilityPrompt prompt,
  ) {
    for (final (index, trigger) in prompt.all.indexed) {
      final isForced = prompt.others.isNotEmpty && !trigger.optional;
      if (isForced || _chooseToUse(state, seat, trigger).use) {
        return prompt.others.isEmpty
            ? const ConfirmAbilityAction(use: true)
            : ConfirmAbilityAction(use: true, index: index);
      }
    }
    return const ConfirmAbilityAction(use: false);
  }

  ConfirmAbilityAction _chooseToUse(
    GameState state,
    PlayerSeat seat,
    PendingTrigger trigger,
  ) {
    if (trigger.effects.any((step) => step is WinMatchEffect)) {
      return const ConfirmAbilityAction(use: true);
    }
    if (_givesExtraTurn(state, seat, trigger.effects)) {
      return ConfirmAbilityAction(
        use: _isTurnWorthIt(state, seat, trigger.sourceInstanceId),
      );
    }
    if (trigger.saves case final saved?
        when _onlyItselfPays(state, seat, saved, trigger)) {
      return ConfirmAbilityAction(
        use: _isBetterWayOut(state, seat, saved, trigger),
      );
    }
    if (!_areCostsWorthwhile(state, seat, trigger.costs)) {
      return const ConfirmAbilityAction(use: false);
    }
    if (trigger.trigger == .insteadOfDamage) {
      return ConfirmAbilityAction(use: _isWorthTheDamage(state, seat, trigger));
    }
    if (trigger.trigger == .insteadOfRest) {
      return ConfirmAbilityAction(
        use: _isWorthStanding(state, seat, trigger.saves!, trigger),
      );
    }
    if (trigger.saves case final saved?) {
      return ConfirmAbilityAction(
        use: _isWorthSaving(state, seat, saved, trigger),
      );
    }
    final effects = _stepsNow(
      state,
      seat,
      trigger.sourceInstanceId,
      catalog.require(trigger.sourceCardId),
      trigger.effects,
    );
    return ConfirmAbilityAction(
      use:
          (trigger.costs.isEmpty || _canTurnAttack(state, seat, effects)) &&
          _isEffectListBeneficial(
            state,
            seat,
            effects,
            sourceInstanceId: trigger.sourceInstanceId,
            allowInBattle: state.battle != null,
          ),
    );
  }

  /// The choice that leads to the most power for [seat] against the opponent, or
  /// `null` if none is worth it.
  SelectTargetsAction? _bestSwap(
    GameState state,
    PlayerSeat seat,
    SwapBasePowerEffect effect,
    String sourceInstanceId,
    List<SelectTargetsAction> choices,
  ) {
    (int, int) sideAndPower(String id) => switch (state.findInPlay(id)) {
      (final owner, final card) => (
        owner == seat ? 1 : -1,
        state.basePower(card, catalog) ?? 0,
      ),
      null => (0, 0),
    };
    int gain(String a, String b) {
      final (sideA, powerA) = sideAndPower(a);
      final (sideB, powerB) = sideAndPower(b);
      return (sideA - sideB) * (powerB - powerA);
    }

    final firstId = effect.firstId;
    final others = firstId != null
        ? const <String>[]
        : state.findTargets(
            seat,
            effect.second,
            catalog,
            sourceInstanceId: sourceInstanceId,
          );
    SelectTargetsAction? best;
    var most = 0;
    for (final choice in choices) {
      final id = choice.targetInstanceIds.single;
      final worth = firstId != null
          ? gain(firstId, id)
          : others
                .where((other) => other != id)
                .map((other) => gain(id, other))
                .fold(0, max);
      if (worth > most) {
        (best, most) = (choice, worth);
      }
    }
    return best;
  }

  /// Puts good cards on top of a pile of [seat], and bad ones on top of one of
  /// the opponent.
  GameAction _chooseArrangement(
    GameState state,
    PlayerSeat seat,
    ArrangeCardsPrompt prompt,
    List<GameAction> legal,
  ) {
    final owner = state.boardOf(prompt.owner);
    final energy = owner.totalEnergy - owner.energyDeck;
    final cards = {
      for (final card in prompt.cards) card.instanceId: catalog.of(card),
    };
    int worth(CardDefinition def, {required bool asLife}) =>
        _cardWorth(def, energy) +
        (asLife && def.abilitiesFor(.lifeTrigger).isNotEmpty ? 3000 : 0);
    int score(ArrangeCardsAction action) {
      var sum = 0;
      for (final (i, weight) in const [4, 2, 1].indexed) {
        // An unknown card of the pile is an average one.
        final value = switch (cards[action.top.elementAtOrNull(i)]) {
          final def? => worth(
            def,
            asLife: prompt.life && !(prompt.firstToDeck && i == 0),
          ),
          null => 3000,
        };
        sum += value * weight;
      }
      return prompt.owner == seat ? sum : -sum;
    }

    return legal.whereType<ArrangeCardsAction>().reduce(
      (a, b) => score(b) > score(a) ? b : a,
    );
  }

  /// The first option that helps [seat], or else the last one.
  GameAction _chooseOption(
    GameState state,
    PlayerSeat seat,
    ChooseOptionPrompt prompt,
  ) {
    if (prompt.options.every(
      (effects) => effects.firstOrNull is ReturnEnergyEffect,
    )) {
      // As few as possible.
      return const ChooseOptionAction(0);
    }
    if (_guess(state, prompt) ?? _keptRested(state, seat, prompt)
        case final index?) {
      return ChooseOptionAction(index);
    }
    if (prompt.howMany &&
        prompt.options.first.firstOrNull is AttachEnergyEffect) {
      // The card that gets it was the choice.
      return const ChooseOptionAction(0);
    }
    final controller = prompt.controller;
    final source = [
      for (final owner in PlayerSeat.values) ...[
        ...state.cardsInPlay(owner),
        ...state.boardOf(owner).trash,
        ...state.boardOf(owner).hand,
      ],
    ].where((card) => card.instanceId == prompt.sourceInstanceId).firstOrNull;
    if (source == null) {
      return ChooseOptionAction(prompt.labels.length - 1);
    }
    final index = prompt.options.indexWhere(
      (effects) =>
          _isEffectListBeneficial(
            state,
            controller,
            _stepsNow(
              state,
              controller,
              source.instanceId,
              catalog.of(source),
              effects,
            ),
            sourceInstanceId: source.instanceId,
            allowInBattle: state.battle != null,
          ) ==
          (controller == seat),
    );
    return ChooseOptionAction(index < 0 ? prompt.labels.length - 1 : index);
  }

  /// Which option names the cost that most of the owner's cards in sight have,
  /// if [prompt] asks for a cost.
  int? _guess(GameState state, ChooseOptionPrompt prompt) {
    final steps = [
      for (final effects in prompt.options)
        if (effects.firstOrNull case final GuessTopDeckEffect step) step,
    ];
    if (steps.length < prompt.options.length || steps.isEmpty) {
      return null;
    }
    final seat = steps.first.owner == .self
        ? prompt.controller
        : prompt.controller.opponent;
    final seen = <int, int>{};
    for (final card in [
      ...state.cardsInPlay(seat),
      ...state.boardOf(seat).trash,
    ]) {
      if (catalog.of(card).cost case final cost?) {
        seen[cost] = (seen[cost] ?? 0) + 1;
      }
    }
    // Without anything to go by, one in the middle.
    var best = steps.length ~/ 2;
    for (final (i, step) in steps.indexed) {
      if ((seen[step.cost] ?? 0) > (seen[steps[best].cost] ?? 0)) {
        best = i;
      }
    }
    return best;
  }

  /// If [prompt] asks how many Energy stay rested in place of cards: what keeps
  /// the most of the opponent, or the least of [seat].
  int? _keptRested(
    GameState state,
    PlayerSeat seat,
    ChooseOptionPrompt prompt,
  ) {
    int? worth(List<EffectStep> effects) {
      var sum = 0;
      for (final step in effects) {
        if (step is! GrantKeywordEffect) {
          return null;
        }
        final isMine =
            (step.target.owner == .self) == (prompt.controller == seat);
        final sign = isMine ? -1 : 1;
        switch (step.keyword) {
          case .energyStaysRested:
            sum += sign * 2 * (step.count ?? 0);
          case .staysRested:
            final there = state.findTargets(
              prompt.controller,
              step.target,
              catalog,
              sourceInstanceId: prompt.sourceInstanceId,
            );
            // A card is worth more than one Energy.
            sum += sign * 3 * min(step.maxTargets, there.length);
          case _:
            return null;
        }
      }
      return sum;
    }

    final values = [for (final effects in prompt.options) worth(effects)];
    if (values.contains(null)) {
      return null;
    }
    final best = values.nonNulls.reduce(max);
    return values.indexOf(best);
  }

  /// [first], and as many of the other cards of [prompt] as fit with it, the
  /// best of [ranked] first.
  GameAction _withMore(
    GameState state,
    SelectTargetsPrompt prompt,
    GameAction first,
    List<String> ranked, {
    required int limit,
  }) {
    final effect = prompt.pendingEffect;
    if (first is! SelectTargetsAction || first.targetInstanceIds.isEmpty) {
      return first;
    }
    final chosen = [...first.targetInstanceIds];
    for (final id in ranked) {
      if (chosen.length >= min(limit, prompt.maxTargets)) {
        break;
      }
      if (!chosen.contains(id) &&
          (effect is! TargetedEffect ||
              state.fitTogether(effect.target, [...chosen, id], catalog))) {
        chosen.add(id);
      }
    }
    return SelectTargetsAction(targetInstanceIds: chosen);
  }

  /// Whether [trigger] only lets the card [saved] leave play in another way,
  /// because no other card can pay for it.
  bool _onlyItselfPays(
    GameState state,
    PlayerSeat seat,
    String saved,
    PendingTrigger trigger,
  ) =>
      // The others stay, whichever card pays.
      trigger.savesToo.isEmpty &&
      trigger.costs.any(
        (cost) => switch (cost) {
          TrashSelfCost() => trigger.sourceInstanceId == saved,
          CardsCost(kind: .moveCards || .koCards, :final target, :final count)
              when target.zones.every((zone) => zone.isInPlay) =>
            state
                    .findTargets(
                      seat,
                      target,
                      catalog,
                      sourceInstanceId: trigger.sourceInstanceId,
                    )
                    .where((id) => id != saved)
                    .length <
                count,
          _ => false,
        },
      );

  /// Whether it helps [seat] that the card [saved] leaves play by [trigger]
  /// instead: the ability does more, or the card is K.O.'d and has an ability
  /// for that.
  bool _isBetterWayOut(
    GameState state,
    PlayerSeat seat,
    String saved,
    PendingTrigger trigger,
  ) {
    if (trigger.effects.isNotEmpty) {
      return true;
    }
    final card = state.findInPlay(saved)?.$2;
    return card != null &&
        !(state.pendingRemovals.lastOrNull?.isKo ?? true) &&
        trigger.costs.any((c) => c is CardsCost && c.kind == .koCards) &&
        !state.hasKeyword(card, .silenced, catalog) &&
        catalog
            .of(card)
            .abilitiesFor(.onKO)
            .any(
              (ability) =>
                  state.conditionsMet(
                    seat,
                    ability.conditions,
                    catalog,
                    sourceInstanceId: saved,
                  ) &&
                  ability.costs.every(
                    (cost) => switch (cost) {
                      TrashFromHandCost(:final count, :final filter) =>
                        (filter == null
                                    ? state.boardOf(seat).hand
                                    : state.findTargets(
                                        seat,
                                        filter,
                                        catalog,
                                        sourceInstanceId: saved,
                                      ))
                                .length >=
                            count,
                      _ => true,
                    },
                  ),
            );
  }

  /// Whether the cards that [trigger] saves are worth more than what it costs.
  /// If one of them pays, it counts on both sides.
  bool _isWorthSaving(
    GameState state,
    PlayerSeat seat,
    String saved,
    PendingTrigger trigger,
  ) {
    final worth = [
      for (final id in trigger.allSaved)
        if (state.findInPlay(id) case (final owner, final card)
            when owner == seat)
          _worthOf(state, seat, card),
    ];
    return worth.isNotEmpty &&
        worth.reduce((a, b) => a + b) > _priceOf(state, seat, saved, trigger);
  }

  /// Whether taking the damage is worse than what [trigger] costs. The last
  /// damage always is.
  bool _isWorthTheDamage(
    GameState state,
    PlayerSeat seat,
    PendingTrigger trigger,
  ) {
    final life = state.boardOf(seat).life.length;
    final battle = state.battle;
    final attacker = battle?.attackerSeat == seat.opponent
        ? state.findInPlay(battle!.attackerInstanceId)?.$2
        : null;
    final damage =
        attacker != null && state.hasKeyword(attacker, .doubleAttack, catalog)
        ? 2
        : 1;
    // A Life card is a card in hand, too, unless it goes to the trash.
    if (life == 0) {
      return true;
    }
    final loss =
        damage *
        switch (life) {
          1 => 9000,
          2 => 5000,
          _ => 3000,
        };
    return loss > _priceOf(state, seat, trigger.saves!, trigger);
  }

  /// Whether [seat] would rather pay for [trigger] than have the cards rested
  /// that it saves.
  bool _isWorthStanding(
    GameState state,
    PlayerSeat seat,
    String saved,
    PendingTrigger trigger,
  ) {
    const rest = RestTargetEffect(
      target: TargetFilter(owner: .self, zone: .character),
    );
    final hindrance = Hindrance(state, catalog, seat);
    int lossOf(String id) => switch (state.findInPlay(id)) {
      (_, final card) => hindrance.lossOf(card, rest) ?? 0,
      null => 0,
    };
    final loss = trigger.allSaved.fold(0, (sum, id) => sum + lossOf(id));
    final rested = [
      for (final cost in trigger.costs)
        if (cost case CardsCost(kind: .restCards, :final target))
          for (final id in state.findTargets(
            seat,
            target,
            catalog,
            sourceInstanceId: trigger.sourceInstanceId,
          ))
            if (!trigger.allSaved.contains(id)) lossOf(id),
    ];
    return rested.isEmpty
        ? _priceOf(state, seat, saved, trigger) < loss
        : rested.reduce(min) < loss;
  }

  int _worthOf(GameState state, PlayerSeat seat, CardInstance card) =>
      state.effectivePower(seat, card, catalog) +
      (catalog.of(card).cost ?? 0) * 1200;

  /// What [seat] loses to pay for [trigger], which keeps [saved].
  int _priceOf(
    GameState state,
    PlayerSeat seat,
    String saved,
    PendingTrigger trigger,
  ) {
    int worth(CardInstance card) => _worthOf(state, seat, card);
    var price = 0;
    for (final cost in trigger.costs) {
      price += switch (cost) {
        RestEnergyCost(:final amount) => amount * 500,
        ReturnEnergyCost(detaches: true) => 500,
        ReturnEnergyCost(:final amount) => amount * 2500,
        TrashFromHandCost(:final count) => count * 2500,
        TakeLifeCost(:final all, :final count) => (all ? 4 : count) * 3500,
        TrashLifeCost(:final all, :final count) => (all ? 4 : count) * 5000,
        TurnLifeCost() => 0,
        AttachEnergyCost() => 300,
        RestSelfCost() => 800,
        TrashSelfCost() => switch (state.findInPlay(trigger.sourceInstanceId)) {
          (_, final card) => worth(card),
          null => 0,
        },
        CardsCost(kind: .revealFromHand) ||
        CardsCost(target: TargetFilter(owner: .opponent)) => 0,
        CardsCost(kind: .modifyPower, :final delta) => delta < 0 ? -delta : 0,
        CardsCost(kind: .restCards, :final count) => count * 800,
        CardsCost(:final target, :final count) =>
          target.zone == .trash
              ? 0
              : target.zone == .hand
              ? count * 2500
              : ([
                  for (final id in state.findTargets(
                    seat,
                    target,
                    catalog,
                    sourceInstanceId: trigger.sourceInstanceId,
                  ))
                    if (state.findInPlay(id) case (_, final card)
                        when id != saved || trigger.savesToo.isNotEmpty)
                      worth(card),
                ]..sort()).take(count).fold(0, (sum, value) => sum + value),
      };
    }
    return price;
  }

  /// The card in hand with the life trigger that helps most now, or none.
  GameAction _bestLifeTrigger(
    GameState state,
    PlayerSeat seat,
    UseLifeTriggerEffect effect,
    String sourceInstanceId,
  ) {
    String? best;
    var most = 0;
    for (final id in state.findTargets(
      seat,
      effect.target,
      catalog,
      sourceInstanceId: sourceInstanceId,
    )) {
      final card = state
          .boardOf(seat)
          .hand
          .where((card) => card.instanceId == id)
          .firstOrNull;
      if (card == null) {
        continue;
      }
      final def = catalog.of(card);
      for (final ability in def.abilitiesFor(.lifeTrigger)) {
        if (!state.conditionsMet(
              seat,
              ability.conditions,
              catalog,
              sourceInstanceId: id,
            ) ||
            !_isEffectListBeneficial(
              state,
              seat,
              [
                for (final step in _stepsNow(
                  state,
                  seat,
                  id,
                  def,
                  asFromHand(ability.effects),
                ))
                  // Two could lead to each other.
                  if (step is! UseLifeTriggerEffect) step,
              ],
              sourceInstanceId: id,
              allowInBattle: state.battle != null,
            )) {
          continue;
        }
        // To play itself is worth what it costs.
        final value =
            asFromHand(ability.effects)
                .any((step) => step is PlayCardEffect && step.target.onlySelf)
            ? 2 + (def.cost ?? 0)
            : 1 + (def.cost ?? 0) ~/ 2;
        if (value > most) {
          best = id;
          most = value;
        }
      }
    }
    return SelectTargetsAction(targetInstanceIds: [?best]);
  }

  /// Whether [effects] can turn an attack on [seat] that would hit, if power
  /// for this battle is all that they give.
  bool _canTurnAttack(
    GameState state,
    PlayerSeat seat,
    List<EffectStep> effects,
  ) {
    final battle = state.battle;
    final boosts = effects.whereType<ModifyPowerEffect>();
    if (battle == null ||
        battle.defenderSeat != seat ||
        boosts.length != effects.length ||
        boosts.any((step) => step.duration != .thisBattle)) {
      return true;
    }
    final attacker = state.findInPlay(battle.attackerInstanceId);
    final target = state.findInPlay(battle.targetInstanceId);
    if (attacker == null || target == null) {
      return false;
    }
    final lead =
        state.effectivePower(attacker.$1, attacker.$2, catalog) -
        state.effectivePower(target.$1, target.$2, catalog) +
        (catalog.rules.tieHits ? 1 : 0);
    return lead > 0 &&
        boosts.fold(0, (sum, step) => sum + step.delta.abs()) >= lead;
  }

  /// A card that matches [filter] and withstands the attack on [seat], if the
  /// one that is attacked does not.
  String? _shieldFor(
    GameState state,
    PlayerSeat seat,
    TargetFilter filter,
    String sourceInstanceId,
  ) {
    final battle = state.battle;
    final attacker = state.findInPlay(battle?.attackerInstanceId ?? '');
    if (battle == null || battle.defenderSeat != seat || attacker == null) {
      return null;
    }
    final attack =
        state.effectivePower(attacker.$1, attacker.$2, catalog) +
        (catalog.rules.tieHits ? 1 : 0);
    int power(String id) => switch (state.findInPlay(id)) {
      (final owner, final card) => state.effectivePower(owner, card, catalog),
      null => attack,
    };

    if (power(battle.targetInstanceId) >= attack) {
      return null;
    }
    return state
        .findTargets(seat, filter, catalog, sourceInstanceId: sourceInstanceId)
        .where((id) => power(id) >= attack)
        .firstOrNull;
  }

  /// [counted] as often as [per] says, or nothing.
  List<EffectStep> _counted(
    GameState state,
    PlayerSeat seat,
    Per per,
    String sourceInstanceId,
    EffectStep Function(int times) counted,
  ) => switch (state.timesOf(
    seat,
    per,
    catalog,
    sourceInstanceId: sourceInstanceId,
  )) {
    0 => const [],
    final times => [counted(times)],
  };

  /// What [effects] of the card [def] would do now: the branch of each
  /// condition that holds, and the abilities that they use.
  List<EffectStep> _stepsNow(
    GameState state,
    PlayerSeat seat,
    String sourceInstanceId,
    CardDefinition def,
    List<EffectStep> effects,
  ) => [
    for (final step in effects)
      ...switch (step) {
        ConditionalEffect(
          :final conditions,
          :final effects,
          :final otherwise,
        ) =>
          _stepsNow(
            state,
            seat,
            sourceInstanceId,
            def,
            state.conditionsMet(
                  seat,
                  conditions,
                  catalog,
                  sourceInstanceId: sourceInstanceId,
                )
                ? effects
                : otherwise,
          ),
        GuessTopDeckEffect(:final effects) => _stepsNow(
          state,
          seat,
          sourceInstanceId,
          def,
          effects,
        ),
        WithTargetEffect(:final unfolded) => _stepsNow(
          state,
          seat,
          sourceInstanceId,
          def,
          unfolded,
        ),
        PlayCardEffect(:final then) when then.isNotEmpty => [
          step,
          ..._stepsNow(state, seat, sourceInstanceId, def, [
            // What the new card itself gets matters less than having it.
            for (final more in then)
              if (!mentionsChosen(more.toJson())) more,
          ]),
        ],
        // The opponent decides for what is worse, and that is hard to know.
        MayDoEffect(
          :final effects,
          :final ifDone,
          :final otherwise,
          :final byOpponent,
        ) =>
          _stepsNow(
            state,
            seat,
            sourceInstanceId,
            def,
            byOpponent && otherwise.isNotEmpty
                ? otherwise
                : [...effects, ...ifDone],
          ),
        ModifyPowerEffect(value: _?, :final target, :final duration) => [
          ModifyPowerEffect(
            target: target,
            delta: target.owner == .self ? 2000 : -2000,
            duration: duration,
          ),
        ],
        ModifyCostEffect(value: _?, :final target, :final duration) => [
          ModifyCostEffect(target: target, delta: -2, duration: duration),
        ],
        DrawCardsEffect(:final per?) => _counted(
          state,
          seat,
          per,
          sourceInstanceId,
          step.counted,
        ),
        DrawThenTrashEffect(:final per?) => _counted(
          state,
          seat,
          per,
          sourceInstanceId,
          step.counted,
        ),
        DrawCardsEffect(owner: .opponent) => const [],
        ChooseOneEffect(:final options) => _stepsNow(
          state,
          seat,
          sourceInstanceId,
          def,
          options.first.effects,
        ),
        PutOffEffect(:final effects) => _stepsNow(
          state,
          seat,
          sourceInstanceId,
          def,
          effects,
        ),
        ModifyCostEffect(:final per?) => [
          step.counted(
            state.timesOf(
              seat,
              per,
              catalog,
              sourceInstanceId: sourceInstanceId,
            ),
          ),
        ],
        ModifyPowerEffect(:final per?) => [
          step.counted(
            state.timesOf(
              seat,
              per,
              catalog,
              sourceInstanceId: sourceInstanceId,
            ),
          ),
        ],
        DrawCardsEffect(upToHand: _?) => [
          if (step.countWith(state.boardOf(seat).hand.length) case final n
              when n > 0)
            DrawCardsEffect(n),
        ],
        // Good for an own card, and bad for one of the opponent.
        SetBasePowerEffect(:final target, :final duration) => [
          ModifyPowerEffect(
            target: target,
            delta: target.owner == .self ? 2000 : -2000,
            duration: duration,
          ),
        ],
        UseAbilityEffect(:final trigger) => [
          for (final ability in def.abilitiesFor(trigger))
            ..._stepsNow(state, seat, sourceInstanceId, def, ability.effects),
        ],
        _ => [step],
      },
  ];

  GameAction _chooseLifeTrigger(
    GameState state,
    PlayerSeat seat,
    CardInstance lifeCard,
    List<GameAction> legal,
  ) {
    final def = catalog.of(lifeCard);
    final triggers = def.abilitiesFor(.lifeTrigger);
    final shouldActivate =
        triggers.isNotEmpty &&
        _isEffectListBeneficial(
          state,
          seat,
          _stepsNow(
            state,
            seat,
            lifeCard.instanceId,
            def,
            triggers.first.effects,
          ),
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
    SelectFromRevealedPrompt prompt,
    List<GameAction> legal,
  ) {
    final board = state.boardOf(seat);
    final totalEnergy =
        board.activeEnergy +
        board.restedEnergy +
        board.leader.attachedEnergy +
        board.characters.fold<int>(0, (sum, c) => sum + c.attachedEnergy);
    final byId = {for (final c in prompt.revealedCards) c.instanceId: c};
    // The deck keeps what is better than the trash.
    final isLost = prompt.search?.to == .trash;

    SelectRevealedCardAction? bestAction;
    int? bestScore;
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
      final worth = _cardWorth(catalog.of(card), totalEnergy);
      final score = isLost ? -worth : worth;
      if (score > (bestScore ?? (isLost ? score - 1 : -1))) {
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
}

bool _givesExtraTurn(
  GameState state,
  PlayerSeat seat,
  List<EffectStep> effects,
) =>
    state.activePlayer == seat &&
    state.nextTurnOf == null &&
    effects.any((step) => step is ExtraTurnEffect);

/// Whether another turn is worth a high price. Simulated matches, each played
/// on with it and without it, say so only if it can end the match, if [seat]
/// may not get another chance, or if it has no Characters but the one with the
/// ability, [sourceId].
bool _isTurnWorthIt(GameState state, PlayerSeat seat, String sourceId) {
  final board = state.boardOf(seat);
  return state.boardOf(seat.opponent).life.length <= 1 ||
      board.life.isEmpty ||
      board.characters.every((card) => card.instanceId == sourceId);
}

/// How much a player with [totalEnergy] wants to have [def] in hand.
int _cardWorth(CardDefinition def, int totalEnergy) {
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
  return score;
}
