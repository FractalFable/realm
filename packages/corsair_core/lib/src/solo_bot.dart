import 'dart:math' show max, min;

import 'ability.dart';
import 'card_catalog.dart';
import 'game_engine.dart';
import 'game_state.dart';
import 'hindrance.dart';
import 'lethal_math.dart';
import 'match_rules.dart';
import 'planning_bot.dart';

/// Difficulty tier controlling [SoloBot] decision quality and search budget.
enum BotDifficulty {
  novice,
  standard,
  tactical,

  /// Plays its moves through to the end of the turn before it chooses. See
  /// [PlanningBot].
  planning;

  /// Parses a [BotDifficulty] case-insensitively from [name].
  static BotDifficulty fromName(String name) {
    final normalized = name.trim().toLowerCase();
    for (final value in values) {
      if (value.name == normalized) {
        return value;
      }
    }
    throw ArgumentError.value(name, 'difficulty', 'Unknown BotDifficulty.');
  }
}

/// Deterministic AI opponent for offline solo matches and soak tests.
///
/// Every chosen [GameAction] is selected from [GameEngine.legalActions] so the
/// bot never emits an illegal move.
class const SoloBot(
  final CardCatalog catalog, {
  final BotDifficulty difficulty = .standard,

  /// How long it thinks at [BotDifficulty.planning].
  final PlanningEffort effort = const PlanningEffort(),

  /// What it cares about at [BotDifficulty.planning], or `null` for what the
  /// card pack says.
  final PlanningWeights? weights,
}) {
  /// Hard cap on [GameEngine.applyAction] calls per tactical decision.
  static const int maxLookaheadEvals = 24;

  static const String _redactedCardIdBase = 'SYS-REDACTED-000';
  static final Expando<(CardCatalog, String)> _searchCatalogCache = Expando();

  /// Selects the best legal [GameAction] for [seat] in [state].
  GameAction chooseAction(GameState state, PlayerSeat seat) =>
      chooseFrom(GameEngine(catalog).legalActions(state, seat), state, seat);

  /// [chooseAction], with what the bot thinks of the other moves. Only
  /// [BotDifficulty.planning] compares any.
  PlannedMove decide(GameState state, PlayerSeat seat) =>
      difficulty == .planning
      ? _planner.decide(state, seat)
      : PlannedMove([chooseAction(state, seat)], const [0]);

  PlanningBot get _planner => PlanningBot(
    catalog,
    effort: effort,
    weights: weights ?? catalog.manifest.bot ?? const PlanningWeights(),
  );

  /// [chooseAction] for a caller that already has the [legal] actions.
  GameAction chooseFrom(
    List<GameAction> legal,
    GameState state,
    PlayerSeat seat,
  ) {
    if (legal.isEmpty) {
      throw StateError(
        'No legal actions available for ${seat.name} in phase ${state.phase.name}.',
      );
    }

    return switch (difficulty) {
      .novice => _chooseNoviceAction(
        state,
        seat,
        withoutVoid(legal, state, seat),
      ),
      // It gives Energy to one that is too weak, if it sees that attack.
      .standard => _chooseStandardAction(
        state,
        seat,
        withoutVoid(legal, state, seat, attacksToo: false),
      ),
      .tactical => _chooseTacticalAction(
        state,
        seat,
        withoutWaste(legal, state, seat),
      ),
      .planning => _planner.chooseAction(state, seat),
    };
  }

  GameAction _chooseStandardAction(
    GameState state,
    PlayerSeat seat,
    List<GameAction> legal,
  ) {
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
    ConfirmAbilityPrompt(:final trigger) => _chooseToUse(state, seat, trigger),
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

  GameAction _chooseToUse(
    GameState state,
    PlayerSeat seat,
    PendingTrigger trigger,
  ) {
    if (_givesExtraTurn(state, seat, trigger.effects)) {
      return ConfirmAbilityAction(
        use: _isTurnWorthIt(state, seat, trigger.sourceInstanceId),
      );
    }
    if (!_areCostsWorthwhile(state, seat, trigger.costs)) {
      return const ConfirmAbilityAction(use: false);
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

  static bool _givesExtraTurn(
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
  static bool _isTurnWorthIt(
    GameState state,
    PlayerSeat seat,
    String sourceId,
  ) {
    final board = state.boardOf(seat);
    return state.boardOf(seat.opponent).life.length <= 1 ||
        board.life.isEmpty ||
        board.characters.every((card) => card.instanceId == sourceId);
  }

  /// How much a player with [totalEnergy] wants to have [def] in hand.
  static int _cardWorth(CardDefinition def, int totalEnergy) {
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
    final worth = {
      for (final card in prompt.cards)
        if (catalog.require(card.cardId) case final def)
          card.instanceId:
              _cardWorth(def, energy) +
              (prompt.life && def.abilitiesFor(.lifeTrigger).isNotEmpty
                  ? 3000
                  : 0),
    };
    int score(ArrangeCardsAction action) {
      var sum = 0;
      for (final (i, weight) in const [4, 2, 1].indexed) {
        // An unknown card of the pile is an average one.
        final value = worth[action.top.elementAtOrNull(i)] ?? 3000;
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
    if (_guess(state, prompt) case final index?) {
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
              catalog.require(source.cardId),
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
      if (catalog.require(card.cardId).cost case final cost?) {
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

  /// Whether the card [saved] is worth more than what [trigger] costs.
  bool _isWorthSaving(
    GameState state,
    PlayerSeat seat,
    String saved,
    PendingTrigger trigger,
  ) {
    int worth(CardInstance card) =>
        state.effectivePower(seat, card, catalog) +
        (catalog.require(card.cardId).cost ?? 0) * 1200;
    final found = state.findInPlay(saved);
    if (found == null || found.$1 != seat) {
      return false;
    }
    var price = 0;
    for (final cost in trigger.costs) {
      price += switch (cost) {
        RestEnergyCost(:final amount) => amount * 500,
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
                        when id != saved)
                      worth(card),
                ]..sort()).take(count).fold(0, (sum, value) => sum + value),
      };
    }
    return worth(found.$2) > price;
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
        AtEndOfTurnEffect(:final effects) => _stepsNow(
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
    final def = catalog.require(lifeCard.cardId);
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
      final worth = _cardWorth(catalog.require(card.cardId), totalEnergy);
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
    if (effect is ReturnEnergyEffect) {
      // The first is a rested one, if there is any.
      return legal.first;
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
    if (effect is DrawThenTrashEffect ||
        prompt.controller != seat ||
        effect is TargetedEffect &&
            effect.target.owner == .self &&
            prompt.minTargets > 0 ||
        effect is MoveCardsEffect &&
            effect.target.zones.contains(TargetZone.hand) ||
        effect is PlayCardEffect && effect.chosenId != null) {
      return _chooseHandTrash(state, seat, legal);
    }
    if (effect is ReturnFromTrashEffect ||
        effect is PlayFromTrashEffect ||
        effect is PlayCardEffect ||
        effect is ActivateEventEffect ||
        effect is MoveCardsEffect && effect.target.zone == .trash) {
      final first = _chooseTrashTarget(state, seat, legal);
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
      AtEndOfTurnEffect() ||
      ExtraTurnEffect() ||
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

  /// [ids] of cards of [seat] out of play, the most useful first.
  List<String> _byWorth(GameState state, PlayerSeat seat, List<String> ids) {
    final board = state.boardOf(seat);
    int worth(CardInstance card) {
      final def = catalog.require(card.cardId);
      return (def.cost ?? 0) * 1200 + (def.power ?? 0) ~/ 10;
    }

    return [
      for (final card in [
        ...board.trash,
        ...board.hand,
      ]..sort((a, b) => worth(b).compareTo(worth(a))))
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
    final def = catalog.require(card.cardId);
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
    final targetIsLeader = targetFound.$2.instanceId == board.leader.instanceId;
    final targetDef = catalog.require(targetFound.$2.cardId);

    final isLethal = targetIsLeader && board.life.isEmpty;
    final isHighThreatOnLeader =
        targetIsLeader &&
        (board.life.length <= 2 ||
            state.hasKeyword(attackerFound.$2, .doubleAttack, catalog) ||
            state.hasKeyword(attackerFound.$2, .banish, catalog) ||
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
    final targetDef = catalog.require(targetFound.$2.cardId);

    final isLethal = targetIsLeader && board.life.isEmpty;
    final maxWillingSpend = isLethal
        ? 100000
        : targetIsLeader
        ? (board.life.length <= 2 ||
                  state.hasKeyword(attackerFound.$2, .doubleAttack, catalog) ||
                  state.hasKeyword(attackerFound.$2, .banish, catalog)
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
      final counter = state.counterOf(card, catalog);
      if (counter > 0) {
        charCounters.add((action, counter));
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
    if (events.isEmpty) {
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

  /// The next step to win with the attacks of this turn, or `null` if they are
  /// not likely enough to win.
  GameAction? chooseLethal(
    GameState state,
    PlayerSeat seat,
    List<GameAction> legal,
  ) {
    final plan = lethalPlanOf(state, seat);
    if (plan == null || plan.chance < _likelyLethal) {
      return null;
    }
    final attacks = {
      for (final action in legal)
        if (action is DeclareAttackAction &&
            action.targetInstanceId ==
                state.boardOf(seat.opponent).leader.instanceId)
          action.attackerInstanceId: action,
    };
    final attaches = {
      for (final action in legal)
        if (action is AttachEnergyAction) action.targetInstanceId: action,
    };
    // One attack after the other, the weakest first to draw out Counters.
    final ready = preparedAttacker(state, seat);
    final order = plan.energy.keys.toList()
      ..sort((a, b) {
        if (a == ready || b == ready) {
          return a == b ? 0 : (a == ready ? -1 : 1);
        }
        final byPower = _powerOf(state, a).compareTo(_powerOf(state, b));
        return byPower != 0 ? byPower : a.compareTo(b);
      });
    for (final id in order) {
      final move = plan.energy[id]! > 0 ? attaches[id] : attacks[id];
      if (move != null) {
        return move;
      }
    }
    return null;
  }

  int _powerOf(GameState state, String instanceId) {
    final (seat, card) = state.findInPlay(instanceId)!;
    return state.effectivePower(seat, card, catalog);
  }

  /// From here on, going for the win beats any other plan for the turn.
  static const _likelyLethal = 0.5;

  /// How [seat] can win in this turn with attacks, and how likely.
  ///
  /// It knows the deck list of the opponent, as [PlanningBot] does, but not
  /// where the cards are: the hand is any part of those that are not in sight.
  /// So the same table gives the same plan with any cards in the hand.
  LethalPlan? lethalPlanOf(GameState state, PlayerSeat seat) {
    // During a choice, cards may be nowhere: see [_unseenCounters].
    if (state.pendingPrompt != null) {
      return null;
    }
    final opp = state.boardOf(seat.opponent);
    // Mostly there are too few attackers, and that is quick to see.
    final board = state.boardOf(seat);
    if (2 * (board.characters.length + 1) <= opp.life.length) {
      return null;
    }
    final attackers = lethalAttackersOf(state, seat, catalog);
    final blockers = opp.characters
        .where((card) => state.canBlock(card, catalog))
        .length;
    if (attackers.fold(0, (sum, attacker) => sum + attacker.damage) <=
        opp.life.length) {
      return null;
    }
    return LethalMath(
      leaderPower: state.effectivePower(seat.opponent, opp.leader, catalog),
      life: opp.life.length,
      blockers: blockers,
      cards: opp.hand.length + opp.life.length,
      counters: _unseenCounters(state, opp),
      attachedPower: catalog.rules.attachedPower,
      tieHits: catalog.rules.tieHits,
    ).planOf(attackers, board.activeEnergy);
  }

  /// Whether [seat] needs its active Blockers in the opponent's next turn: the
  /// attacks of all cards there would win against the Counters in the hand if
  /// one Blocker less could stop them, but not like this.
  bool _holdsBack(GameState state, PlayerSeat seat) {
    final board = state.boardOf(seat);
    final opp = state.boardOf(seat.opponent);
    final blockers = board.characters
        .where((card) => state.canBlock(card, catalog))
        .length;
    if (blockers == 0 || 2 * (opp.characters.length + 1) <= board.life.length) {
      return false;
    }
    final attackers = [
      for (final card in [opp.leader, ...opp.characters])
        if (!state.hasKeyword(card, .cannotAttack, catalog) &&
            !(card.rested && state.hasKeyword(card, .staysRested, catalog)))
          LethalAttacker(
            card.instanceId,
            power: state.effectivePower(seat.opponent, card, catalog),
            damage: state.hasKeyword(card, .doubleAttack, catalog) ? 2 : 1,
            isBlockable: !state.hasKeyword(card, .evasive, catalog),
          ),
    ];
    final inPlay = opp.totalEnergy - opp.energyDeck;
    final energy = inPlay + min<int>(opp.energyDeck, _energyBackEachTurn(opp));
    final counters = [
      for (final card in board.hand)
        _counterIn(state, card, board.activeEnergy),
    ];
    double dangerWith(int blockers) =>
        LethalMath(
          leaderPower: state.effectivePower(seat, board.leader, catalog),
          life: board.life.length,
          blockers: blockers,
          cards: counters.length,
          counters: counters,
          attachedPower: catalog.rules.attachedPower,
          tieHits: catalog.rules.tieHits,
        ).planOf(attackers, energy)?.chance ??
        0;
    return dangerWith(blockers - 1) > 0 && dangerWith(blockers) == 0;
  }

  /// The Counters of the cards that [board]'s player still has out of sight.
  ///
  /// That is their deck list without the cards that everybody has seen, because
  /// no card ever leaves the match. Only during a choice, some may be in none
  /// of these places. Sorted, so that which of them are in the
  /// hand, the deck, or Life has no part in it.
  List<int> _unseenCounters(GameState state, PlayerBoardState board) => [
    for (final card in [...board.hand, ...board.deck, ...board.life])
      _counterIn(state, card, board.activeEnergy),
  ]..sort();

  /// What [card] gives as a Counter to a player with [energy].
  int _counterIn(GameState state, CardInstance card, int energy) {
    final counter = state.counterOf(card, catalog);
    if (counter > 0) {
      return counter;
    }
    final def = catalog.require(card.cardId);
    return def.type == .event && (def.cost ?? 0) <= energy
        ? _counterEventPowerBonus(def)
        : 0;
  }

  /// Whether nothing about the Character of [play] can change the attacks of
  /// this turn, so that it is as good after them.
  bool canPlayAfterAttacks(GameState state, PlayCardAction play) {
    if (state.turnNumber < catalog.rules.firstAttackTurn ||
        catalog.rules.attacksWhenPlayed) {
      return false;
    }
    final card = state
        .boardOf(state.activePlayer)
        .hand
        .where((card) => card.instanceId == play.handInstanceId)
        .firstOrNull;
    if (card == null) {
      return false;
    }
    final def = catalog.require(card.cardId);
    return def.type == .character &&
        !def.hasKeyword(.rush) &&
        def.abilities.every(
          (ability) => switch (ability.trigger) {
            .onPlay =>
              ability.effects.every(_isOnlyAboutCards) &&
                  !ability.costs.any((cost) => cost is ReturnEnergyCost),
            .whenAttacking ||
            .onBlock ||
            .onKO ||
            .counter ||
            .lifeTrigger ||
            .onOpponentAttack ||
            .onAttacked ||
            .endOfTurn ||
            .endOfOpponentTurn => ability.orTrigger != .onPlay,
            _ => false,
          },
        );
  }

  /// Whether [step] only moves cards that no attack of this turn looks at.
  static bool _isOnlyAboutCards(EffectStep step) => switch (step) {
    DrawCardsEffect() ||
    DrawThenTrashEffect() ||
    SearchTopDeckEffect(play: false) ||
    ArrangeCardsEffect() ||
    RecoverLifeFromDeckEffect() => true,
    ConditionalEffect(:final effects, :final otherwise) =>
      effects.every(_isOnlyAboutCards) && otherwise.every(_isOnlyAboutCards),
    _ => false,
  };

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
          state.effectiveCost(card, catalog),
    ]..sort((a, b) => b - a);
    var energy = 0;
    for (final cost in costs) {
      if (energy + cost <= board.activeEnergy) {
        energy += cost;
      }
    }
    return energy;
  }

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
      for (final ability in catalog.require(card.cardId).abilities) {
        if (ability.trigger == .activateMain &&
            ability.oncePerTurn &&
            ability.costs.isEmpty) {
          energy += _energyAdded(ability.effects);
        }
      }
    }
    return energy;
  }

  static int _energyAdded(List<EffectStep> effects) => effects.fold(
    0,
    (sum, step) => switch (step) {
      AddEnergyEffect(owner: .self, :final count) => sum + count,
      _ => sum,
    },
  );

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
      final def = catalog.require(card.cardId);
      final cost = state.effectiveCost(card, catalog);
      if (def.type == .character &&
          cost > board.activeEnergy &&
          cost <= board.activeEnergy + min(activeNow, board.energyDeck)) {
        return false;
      }
      returns =
          returns ||
          playable.contains(card.instanceId) &&
              def
                  .abilitiesFor(.onPlay)
                  .any(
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
              catalog.require(source.cardId),
              ability.effects,
            ),
            sourceInstanceId: source.instanceId,
            allowInBattle: false,
          );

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
          final victimDef = catalog.require(victimCard.cardId);
          final victimCost = victimDef.cost ?? 0;
          if (victimCard.turnPlayed == state.turnNumber ||
              cost < victimCost + 2 ||
              (state.hasKeyword(victimCard, .blocker, catalog) &&
                  !def.hasKeyword(.blocker))) {
            continue;
          }
        }

        // Avoid decking out via mandatory draw/life-recover [On Play].
        final onPlay = def.abilitiesFor(.onPlay);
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
                  UseAbilityEffect() ||
                  TurnLifeEffect() ||
                  ChooseOneEffect() ||
                  MayDoEffect() ||
                  SetBasePowerEffect() ||
                  AtEndOfTurnEffect() ||
                  ExtraTurnEffect() ||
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

  /// The next favorable attack (effectivePower >= targetPower), or Energy for
  /// it. It shares [spare] Energy out between all attackers in its head, and
  /// attaches only the part of the one that attacks next.
  GameAction? _chooseNextOfAttacks(
    GameState state,
    PlayerSeat seat,
    List<GameAction> legal,
    int spare,
  ) {
    final given = <String, AttachEnergyAction>{};
    final known = <String, int>{};
    var planned = state;
    for (var left = spare; left > 0;) {
      final attach = _chooseBestEnergyAttach(planned, seat, legal, known);
      if (attach == null || attach.amount < 1 || attach.amount > left) {
        break;
      }
      // An ability that needs Energy may change who attacks.
      if (_unlocksMainAbility(planned, attach.targetInstanceId)) {
        return attach;
      }
      given[attach.targetInstanceId] = attach;
      left -= attach.amount;
      planned = _withEnergy(planned, seat, attach);
      known.remove(attach.targetInstanceId);
    }
    final attack = _chooseBestAttack(planned, seat, legal);
    return attack == null
        ? _chooseBestAttack(state, seat, legal)
        : given[attack.attackerInstanceId] ?? attack;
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

  static GameState _withEnergy(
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

  /// [legal] without the moves that only waste something: a Counter that can't
  /// stop the attack, or stopping halfway to one that can, an Event without its
  /// effect, and Energy that leads to no attack and no ability. Attacks with a
  /// Blocker that the player needs to survive are left out, too. So is letting
  /// the last attack through that a Blocker stops for free.
  ///
  /// A bot that thinks anew before each move needs this. It may otherwise pay
  /// for a plan, and then follow another one.
  List<GameAction> withoutWaste(
    List<GameAction> legal,
    GameState state,
    PlayerSeat seat,
  ) {
    if (state.pendingPrompt case final prompt?) {
      return switch (prompt) {
        ConfirmAbilityPrompt(:final trigger)
            when trigger.trigger == .onPlay &&
                catalog.require(trigger.sourceCardId).type == .event &&
                legal.contains(const ConfirmAbilityAction(use: true)) =>
          const [ConfirmAbilityAction(use: true)],
        SelectTargetsPrompt() => withoutVoid(legal, state, seat),
        _ => legal,
      };
    }
    if (state.battle case final battle?) {
      return battle.defenderSeat != seat
          ? legal
          : switch (battle.step) {
              .counter => _usefulCounters(legal, state, seat, battle),
              .block => _freeBlocks(legal, state, seat, battle),
              _ => legal,
            };
    }
    if (state.activePlayer != seat) {
      return legal;
    }
    final useful = withoutVoid(legal, state, seat);
    final ready = preparedAttacker(state, seat);
    final canHit =
        ready != null &&
        useful.any(
          (action) =>
              action is DeclareAttackAction &&
              action.attackerInstanceId == ready &&
              _powerOf(state, action.targetInstanceId) <=
                  _powerOf(state, ready),
        );
    final kept = {
      if (_holdsBack(state, seat) &&
          (lethalPlanOf(state, seat)?.chance ?? 0) < _likelyLethal)
        for (final card in state.boardOf(seat).characters)
          if (card.instanceId != ready && state.canBlock(card, catalog))
            card.instanceId,
    };
    final last = _lastWithSpare(useful, state, seat);
    return [
      for (final action in useful)
        if (switch (action) {
          EndMainPhaseAction() => !canHit,
          DeclareAttackAction(:final attackerInstanceId)
              when attackerInstanceId == last =>
            false,
          DeclareAttackAction(:final attackerInstanceId) =>
            canHit
                ? attackerInstanceId == ready
                : !kept.contains(attackerInstanceId),
          AttachEnergyAction(:final targetInstanceId) =>
            (!canHit || targetInstanceId == ready) &&
                !kept.contains(targetInstanceId) &&
                _canUseEnergy(state, seat, targetInstanceId),
          _ => true,
        })
          action,
    ];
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
          final def = catalog.require(card.cardId);
          return def.type == .event &&
              (def.cost ?? 0) > 0 &&
              def.cost! <= board.activeEnergy &&
              def.abilitiesFor(.counter).isNotEmpty;
        })) {
      return null;
    }
    return attackers.single;
  }

  /// [legal] without what does nothing: an Event or an ability without an
  /// effect, an attack that is too weak to hit, and a target that loses or
  /// gains nothing if another one does. Such attacks stay if not [attacksToo].
  List<GameAction> withoutVoid(
    List<GameAction> legal,
    GameState state,
    PlayerSeat seat, {
    bool attacksToo = true,
  }) {
    if (state.pendingPrompt case final SelectTargetsPrompt prompt) {
      return _withoutVoidTargets(legal, state, seat, prompt);
    }
    if (state.pendingPrompt != null ||
        state.battle != null ||
        state.activePlayer != seat) {
      return legal;
    }
    return [
      for (final action in legal)
        if (switch (action) {
          PlayCardAction(:final handInstanceId) => !_isVoidPlay(
            state,
            seat,
            handInstanceId,
          ),
          ActivateAbilityAction() => !_isVoidAbility(state, seat, action),
          DeclareAttackAction() =>
            !attacksToo || !_isVoidAttack(state, seat, action),
          _ => true,
        })
          action,
    ];
  }

  bool _isVoidPlay(GameState state, PlayerSeat seat, String handInstanceId) {
    final board = state.boardOf(seat);
    final card = board.hand.firstWhere((c) => c.instanceId == handInstanceId);
    final def = catalog.require(card.cardId);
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

  static const _onAttack = <AbilityTrigger>{
    .whenAttacking,
    .onRested,
    .onBattle,
    .onBattleKo,
    .onBattleEnd,
  };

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

  /// Whether nothing that [action] does changes anything.
  bool _isVoidAbility(
    GameState state,
    PlayerSeat seat,
    ActivateAbilityAction action,
  ) {
    final (_, card) = state.findInPlay(action.sourceInstanceId)!;
    final def = catalog.require(card.cardId);
    final ability = def.abilities.firstWhere((a) => a.id == action.abilityId);
    final board = state.boardOf(seat);
    // To pay can be what it is for.
    if (ability.costs.any(
          (cost) => switch (cost) {
            ReturnEnergyCost() ||
            RestEnergyCost() ||
            RestSelfCost() ||
            TrashFromHandCost() => false,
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
      _ => false,
    };
    return ability.effects.isNotEmpty && steps.every(changesNothing);
  }

  static const _onPaying = <AbilityTrigger>{
    .onEnergyReturned,
    .onHandTrashed,
    .onRested,
  };

  List<GameAction> _usefulCounters(
    List<GameAction> legal,
    GameState state,
    PlayerSeat seat,
    ActiveBattle battle,
  ) {
    final hand = {
      for (final card in state.boardOf(seat).hand) card.instanceId: card,
    };
    var most = 0;
    final events = <(PlayCounterCardAction, int, int)>[];
    final onlyPower = <GameAction>{};
    for (final action in legal) {
      if (action is! PlayCounterCardAction) {
        continue;
      }
      final card = hand[action.handInstanceId]!;
      final def = catalog.require(card.cardId);
      final counter = state.counterOf(card, catalog);
      if (counter > 0) {
        most += counter;
        onlyPower.add(action);
      } else {
        events.add((
          action,
          _counterEventPowerBonus(def),
          state.effectiveCost(card, catalog),
        ));
        if (def
            .abilitiesFor(.counter)
            .every(
              (ability) =>
                  ability.effects.every((step) => step is ModifyPowerEffect),
            )) {
          onlyPower.add(action);
        }
      }
    }
    most += _maxEventCounterWithinEnergy(
      events,
      state.boardOf(seat).activeEnergy,
    );
    // An effect may have removed a fighter, and then there is nothing to stop.
    final isOn =
        state.findInPlay(battle.attackerInstanceId) != null &&
        state.findInPlay(battle.targetInstanceId) != null;
    final needed = isOn
        ? _powerOf(state, battle.attackerInstanceId) -
              _powerOf(state, battle.targetInstanceId) +
              (catalog.rules.tieHits ? 1 : 0)
        : 0;
    final canStop = needed <= most;
    return [
      for (final action in legal)
        if (switch (action) {
          PassCounterStepAction() =>
            needed <= 0 || !canStop || !_hasCountered(state, battle),
          _ => needed > 0 && canStop || !onlyPower.contains(action),
        })
          action,
    ];
  }

  /// [legal] without letting the last attack through, if a Blocker is stronger
  /// than the attacker. That block costs nothing.
  List<GameAction> _freeBlocks(
    List<GameAction> legal,
    GameState state,
    PlayerSeat seat,
    ActiveBattle battle,
  ) {
    if (_hasActiveAttacker(state, seat.opponent)) {
      return legal;
    }
    final power = _powerOf(state, battle.attackerInstanceId);
    final free = [
      for (final action in legal)
        if (action case DeclareBlockerAction(:final blockerInstanceId?)
            when _powerOf(state, blockerInstanceId) > power)
          action,
    ];
    return free.isEmpty ? legal : free;
  }

  /// Whether the player under attack has already used a card for [battle].
  static bool _hasCountered(GameState state, ActiveBattle battle) =>
      battle.counterPowerBonus > 0 ||
      state.powerModifiers.any(
        (modifier) =>
            modifier.targetInstanceId == battle.targetInstanceId &&
            modifier.duration == .thisBattle,
      );

  /// Whether Energy on the card [instanceId] can lead to a hit or to an ability
  /// in this turn.
  bool _canUseEnergy(GameState state, PlayerSeat seat, String instanceId) {
    final (_, card) = state.findInPlay(instanceId)!;
    final energy = state.boardOf(seat).activeEnergy;
    if (catalog
        .require(card.cardId)
        .abilities
        .any(
          (ability) =>
              ability.energyRequired > card.attachedEnergy &&
              ability.energyRequired <= card.attachedEnergy + energy,
        )) {
      return true;
    }
    final opp = state.boardOf(seat.opponent);
    final most =
        _powerOf(state, instanceId) + energy * catalog.rules.attachedPower;
    return _canAttackThisTurn(state, card) &&
        [opp.leader, ...opp.characters].any(
          (target) =>
              state.canBeAttacked(target, catalog, attacker: card) &&
              _powerOf(state, target.instanceId) <= most,
        );
  }

  /// The card of [seat] that has Energy for an attack that it has not made.
  String? preparedAttacker(GameState state, PlayerSeat seat) {
    final board = state.boardOf(seat);
    for (final card in [board.leader, ...board.characters]) {
      if (card.attachedEnergy > 0 && _canAttackThisTurn(state, card)) {
        return card.instanceId;
      }
    }
    return null;
  }

  /// [known] keeps what is worked out about each card, so what gets Energy has
  /// to be removed from it.
  AttachEnergyAction? _chooseBestEnergyAttach(
    GameState state,
    PlayerSeat seat,
    List<GameAction> legal, [
    Map<String, int>? known,
  ]) {
    if (state.turnNumber < catalog.rules.firstAttackTurn ||
        state.boardOf(seat).activeEnergy <= 0) {
      return null;
    }
    final scores = known ?? <String, int>{};
    AttachEnergyAction? best;
    var bestScore = -1;
    for (final action in legal) {
      if (action is! AttachEnergyAction) {
        continue;
      }
      final score = scores[action.targetInstanceId] ??= _worthOfEnergy(
        state,
        seat,
        action.targetInstanceId,
        scores,
      );
      if (score > bestScore) {
        bestScore = score;
        best = action;
      }
    }
    return best;
  }

  /// How much one more Energy helps the card [instanceId], or -1 if it can't
  /// attack.
  int _worthOfEnergy(
    GameState state,
    PlayerSeat seat,
    String instanceId,
    Map<String, int> known,
  ) {
    final found = state.findInPlay(instanceId);
    if (found == null || !_canAttackThisTurn(state, found.$2)) {
      return -1;
    }
    final card = found.$2;
    final def = catalog.require(card.cardId);
    final opp = state.boardOf(seat.opponent);
    int powerOf(CardInstance card) =>
        state.effectivePower(seat.opponent, card, catalog);
    final oppLeaderPower = known['> leader'] ??= powerOf(opp.leader);
    final minTargetPower = known['> target'] ??= [
      oppLeaderPower,
      for (final char in opp.characters)
        if (char.rested) powerOf(char),
    ].reduce(min);
    final currentPower = state.effectivePower(seat, card, catalog);

    var score = 1000;
    // 1. Unlock [Energy xN] abilities on Leader or Characters first!
    for (final ability in def.abilities) {
      if ((ability.trigger == .whenAttacking ||
              ability.orTrigger == .whenAttacking ||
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
    return score;
  }

  DeclareAttackAction? _chooseBestAttack(
    GameState state,
    PlayerSeat seat,
    List<GameAction> legal,
  ) {
    final opp = state.boardOf(seat.opponent);
    DeclareAttackAction? best;
    var bestScore = -1;
    // Worked out for the first attack that needs it.
    bool? keepsBlockers;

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
      if (state.canBlock(attacker, catalog) &&
          (keepsBlockers ??= _holdsBack(state, seat))) {
        continue;
      }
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
          if (attackerDef
              .abilitiesFor(.whenAttacking)
              .any(
                (ability) => switch (ability.watch) {
                  null => true,
                  final watch => _matchesFilter(
                    state,
                    seat,
                    attacker,
                    watch,
                    sourceInstanceId: attacker.instanceId,
                  ),
                },
              )) {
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

  bool _canAttackThisTurn(GameState state, CardInstance card) =>
      state.canAttack(card, catalog);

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
        case MoveCardsEffect() || PlayCardEffect():
          if (_findsUse(state, seat, step, sourceInstanceId)) {
            anyBeneficial = true;
          }
        case SetEnergyActiveEffect():
          if (board.restedEnergy > 0) {
            anyBeneficial = true;
          }
        case ConditionalEffect() ||
            UseAbilityEffect() ||
            RevealFromHandEffect() ||
            TurnLifeEffect() ||
            ChooseOneEffect() ||
            MayDoEffect() ||
            SetBasePowerEffect() ||
            AtEndOfTurnEffect() ||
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
      state.boardOf(seat).characters.length < catalog.rules.maxCharacters &&
          _hasMatchingTarget(
            state,
            seat,
            target,
            effect: effect,
            sourceInstanceId: sourceInstanceId,
          ),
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

  // Novice Tier (Deterministic Simplified Play)
  int _ni(GameState s, int n) => (s.sequence + s.turnNumber).abs() % n;

  GameAction _chooseNoviceAction(
    GameState s,
    PlayerSeat seat,
    List<GameAction> legal,
  ) {
    final seed = s.sequence + s.turnNumber;
    if (s.pendingPrompt != null) return legal[_ni(s, legal.length)];
    if (s.battle case final b?) {
      if (b.step == .block) {
        final blk = legal
            .whereType<DeclareBlockerAction>()
            .where((a) => a.blockerInstanceId != null)
            .toList();
        return (blk.isNotEmpty && seed.isEven)
            ? blk[_ni(s, blk.length)]
            : (_findDeclineBlock(legal) ?? legal.last);
      }
      if (b.step == .counter) {
        // Deliberately skips counter power/waste optimization.
        final cnt = legal.whereType<PlayCounterCardAction>().toList();
        return (cnt.isNotEmpty && seed % 3 == 0)
            ? cnt[_ni(s, cnt.length)]
            : (_findPassCounter(legal) ?? legal.last);
      }
      return legal.last;
    }
    for (final list in [
      legal.whereType<PlayCardAction>().toList(),
      if (s.turnNumber >= catalog.rules.firstAttackTurn)
        legal.whereType<AttachEnergyAction>().toList(),
      legal.whereType<DeclareAttackAction>().toList(),
    ]) {
      if (list.isNotEmpty) return list[_ni(s, list.length)];
    }
    return legal.whereType<EndMainPhaseAction>().firstOrNull ?? legal.last;
  }

  // Tactical Tier (bounded lookahead, without a look at hidden cards)
  GameAction _chooseTacticalAction(
    GameState s,
    PlayerSeat seat,
    List<GameAction> legal,
  ) {
    final (cat, rid) = _searchCatalogFor(catalog);
    final ctx = _TacticalCtx(
      SoloBot(cat),
      GameEngine(cat, writesLog: false),
      rid,
      seat,
    );
    final r = ctx.redact(s);
    if (s.pendingPrompt case final p?) return ctx.prompt(s, r, p, legal);
    if (s.battle case final b?) return ctx.battle(r, b, legal);
    // Not the redacted state, because that has lost the deck list, which the
    // bot may know. See [_unseenCounters].
    return chooseLethal(s, seat, legal) ?? ctx.main(r, legal);
  }

  (CardCatalog, String) _searchCatalogFor(CardCatalog base) {
    if (_searchCatalogCache[base] case final hit?) return hit;
    var n = 0;
    while (base['$_redactedCardIdBase$n'] != null) {
      n++;
    }
    final id = '$_redactedCardIdBase$n';
    final hidden = CardDefinition(
      id: id,
      name: 'Hidden',
      type: .character,
      colors: const {.red},
      cost: 1,
      power: 0,
    );
    return _searchCatalogCache[base] = (base.withHidden(hidden), id);
  }
}

class _TacticalCtx {
  _TacticalCtx(this.bot, this.engine, this.rid, this.seat);

  /// Below every score. Not `-1 << 30`, which is a large positive number in
  /// JavaScript, so that the web app would find no move good enough.
  static const _lowest = -1000000000;
  static const _lifeCurve = [0, 22000, 34000, 43000, 49500, 54500];
  static const _kwBonus = <CardKeyword, int>{
    .doubleAttack: 2600,
    .banish: 2000,
    .evasive: 1800,
    .steadfast: 1500,
    .rushCharacters: 300,
    .attacksActive: 1200,
    .drawsAttacks: 800,
    .battleProof: 2000,
    .effectProof: 1500,
    .koProof: 1000,
    .restProof: 500,
    .cannotAttack: -2200,
    .cannotBlock: -300,
    .cannotBeRested: -2200,
    .silenced: -1500,
  };

  /// Those that count here. It asks for them very often.
  late final _bonuses = [
    for (final MapEntry(key: keyword, :value) in _kwBonus.entries)
      if (catalog.keywordsInUse.contains(keyword)) (keyword, value),
  ];
  final SoloBot bot;
  final GameEngine engine;
  final String rid;
  final PlayerSeat seat;
  int rem = SoloBot.maxLookaheadEvals;
  CardCatalog get catalog => bot.catalog;
  bool _take() => rem > 0 && (--rem >= 0);

  GameState redact(GameState s) {
    CardInstance hide(CardInstance c) =>
        CardInstance(instanceId: c.instanceId, cardId: rid);
    PlayerBoardState rb(PlayerBoardState b, bool hideH) => b.copyWith(
      hand: hideH ? [for (final c in b.hand) hide(c)] : b.hand,
      life: [
        for (final c in b.life)
          if (c.faceUp) c else hide(c),
      ],
      deck: [for (final c in b.deck) hide(c)],
    );
    return s.copyWith(
      p1: rb(s.p1, seat != .p1),
      p2: rb(s.p2, seat != .p2),
      rngState: 0,
      log: const [],
    );
  }

  GameAction prompt(
    GameState raw,
    GameState r,
    PendingPrompt p,
    List<GameAction> legal,
  ) => switch (p) {
    ChooseTurnOrderPrompt() => bot._chooseTurnOrder(raw, seat, legal),
    MulliganPrompt() => bot._chooseMulligan(raw, seat, legal),
    ConfirmAbilityPrompt(:final trigger) => bot._chooseToUse(r, seat, trigger),
    // As many as possible or none needs no look ahead.
    final ChooseOptionPrompt choice
        when choice.howMany || bot._guess(r, choice) != null =>
      bot._chooseOption(r, seat, choice),
    ChooseOptionPrompt() =>
      _pick(r, _uniq(legal, 8), _lowest, battle: false) ??
          bot._chooseOption(r, seat, p),
    ArrangeCardsPrompt() => bot._chooseArrangement(r, seat, p, legal),
    LifeTriggerPrompt(:final lifeCard) => bot._chooseLifeTrigger(
      r,
      seat,
      lifeCard,
      legal,
    ),
    final SelectFromRevealedPrompt prompt => bot._chooseRevealedCard(
      r,
      seat,
      prompt,
      legal,
    ),
    SelectTargetsPrompt() => _targets(r, p, legal),
  };

  GameAction _targets(
    GameState s,
    SelectTargetsPrompt p,
    List<GameAction> legal,
  ) {
    if (p.pendingEffect
        case DrawThenTrashEffect() ||
            MoveCardsEffect(target: TargetFilter(zone: .hand))) {
      final hand = {for (final c in s.boardOf(seat).hand) c.instanceId: c};
      int val(SelectTargetsAction x) => x.targetInstanceIds.fold<int>(
        0,
        (sum, id) => sum + (hand[id] == null ? 0 : _handVal(hand[id]!)),
      );
      return legal.whereType<SelectTargetsAction>().reduce(
        (a, b) => val(b) < val(a) ? b : a,
      );
    }
    if (legal.length == 1) return legal.first;
    final fb = bot._chooseTargets(s, seat, p, legal);
    // [_eval] takes about the same off for each card that is rested or gets such
    // a keyword, whatever it could do, so [Hindrance] knows better.
    final leavesItToHindrance = switch (p.pendingEffect) {
      RestTargetEffect() => true,
      GrantKeywordEffect(:final keyword) =>
        keyword.hinders && keyword != .staysRested,
      _ => false,
    };
    if (leavesItToHindrance) return fb;
    return _pick(s, _uniq([fb, ...legal], 8), _lowest, battle: false) ?? fb;
  }

  GameAction battle(GameState s, ActiveBattle b, List<GameAction> legal) {
    if (b.step == .block) {
      final dec = bot._findDeclineBlock(legal);
      return _pick(
            s,
            _uniq([?dec, ...legal.whereType<DeclareBlockerAction>()], 12),
            _lowest,
            battle: true,
          ) ??
          dec ??
          legal.last;
    }
    if (b.step != .counter) return legal.last;
    final pass = bot._findPassCounter(legal);
    final atk = s.findInPlay(b.attackerInstanceId);
    final tgt = s.findInPlay(b.targetInstanceId);
    if (atk == null || tgt == null) return pass ?? legal.last;
    final need =
        s.effectivePower(b.attackerSeat, atk.$2, catalog) -
        s.effectivePower(b.defenderSeat, tgt.$2, catalog) +
        1;
    if (need <= 0) return pass ?? legal.last;
    final hand = {for (final c in s.boardOf(seat).hand) c.instanceId: c};
    final singles = <(GameAction, int)>[];
    for (final a in legal.whereType<PlayCounterCardAction>()) {
      final card = hand[a.handInstanceId];
      if (card == null) continue;
      final d = catalog.require(card.cardId);
      final counter = s.counterOf(card, catalog);
      final bonus = counter > 0 || d.type != .event
          ? counter
          : bot._counterEventPowerBonus(d);
      if (bonus >= need) singles.add((a, -bonus));
    }
    if (singles.isEmpty) return bot._chooseCounter(s, seat, b, legal);
    return _pick(s, [?pass, ..._rank(singles, 7)], _lowest, battle: true) ??
        pass ??
        legal.last;
  }

  GameAction main(GameState s, List<GameAction> legal) {
    final base = _eval(s);
    final b = s.boardOf(seat);
    final play = _pick(s, _playCands(s, legal), base, battle: false);
    final waits = play is PlayCardAction && bot.canPlayAfterAttacks(s, play);
    if (play != null && !waits) return play;
    final spare =
        b.activeEnergy - (waits ? bot._energyForWaiting(s, seat, legal) : 0);
    final post = bot._chooseBestAbility(
      s,
      seat,
      legal,
      prePlayOnly: false,
      spareEnergy: waits ? spare : null,
    );
    if (post != null && _pick(s, [post], base, battle: false) != null) {
      return post;
    }
    if (s.turnNumber >= catalog.rules.firstAttackTurn && spare > 0) {
      final cands = _uniq([
        ?bot._chooseBestEnergyAttach(s, seat, legal),
        for (final a in legal.whereType<AttachEnergyAction>())
          if (a.amount == 1 && s.findInPlay(a.targetInstanceId) != null) a,
      ], 8);
      // One attack after the other, so that the rest of the Energy stays open.
      final ready = bot.preparedAttacker(s, seat);
      final att = _pick(
        s,
        [
          for (final a in cands)
            if (ready == null ||
                a is AttachEnergyAction && a.targetInstanceId == ready)
              a,
        ],
        base,
        battle: false,
      );
      if (att != null) return att;
      if (ready != null) {
        final own = [
          for (final a in _attackCands(s, legal))
            if (a is DeclareAttackAction && a.attackerInstanceId == ready) a,
        ];
        final atk = _pick(
          s,
          own,
          _eval(s, readyBonus: false),
          battle: true,
          readyBonus: false,
        );
        // Its Energy would be wasted without the attack.
        if (atk ?? own.firstOrNull case final a?) return a;
        final other = _pick(s, cands, base, battle: false);
        if (other != null) return other;
      }
    }
    // Exclude readiness bonuses so attacking is not penalized for resting.
    final atk = _pick(
      s,
      _attackCands(s, legal),
      _eval(s, readyBonus: false),
      battle: true,
      readyBonus: false,
    );
    return atk ??
        play ??
        legal.whereType<EndMainPhaseAction>().firstOrNull ??
        legal.last;
  }

  List<GameAction> _playCands(GameState s, List<GameAction> legal) {
    final b = s.boardOf(seat);
    final opp = s.boardOf(seat.opponent);
    final hand = {for (final c in b.hand) c.instanceId: c};
    final oppLP = s.effectivePower(seat.opponent, opp.leader, catalog);
    final lethal =
        opp.life.isEmpty &&
        s.turnNumber >= catalog.rules.firstAttackTurn &&
        [b.leader, ...b.characters].any(
          (c) =>
              bot._canAttackThisTurn(s, c) &&
              s.effectivePower(seat, c, catalog) +
                      b.activeEnergy * catalog.rules.attachedPower >=
                  oppLP,
        );
    final ranked = <(GameAction, int)>[
      if (bot._chooseBestAbility(s, seat, legal, prePlayOnly: true)
          case final p?)
        (p, 20000),
      if (bot._chooseBestCardPlay(s, seat, legal) case final best?)
        (best, 19000),
    ];
    for (final a in legal.whereType<PlayCardAction>()) {
      final c = hand[a.handInstanceId];
      if (c == null) continue;
      final d = catalog.require(c.cardId);
      final op = d.abilitiesFor(.onPlay);
      if ((d.type == .stage && b.stage != null) ||
          (d.type == .event &&
              (op.isEmpty ||
                  !bot._isAbilityWorthActivating(s, seat, c, op.first))) ||
          (lethal &&
              d.type == .character &&
              !catalog.rules.attacksWhenPlayed &&
              !d.hasKeyword(.rush) &&
              op.isEmpty)) {
        continue;
      }
      ranked.add((a, (d.cost ?? 0) * 1000 + (d.power ?? 0) ~/ 20));
    }
    return _rank(ranked, 8);
  }

  List<GameAction> _attackCands(GameState s, List<GameAction> legal) {
    final opp = s.boardOf(seat.opponent);
    final ranked = <(GameAction, int)>[
      if (bot._chooseBestAttack(s, seat, legal) case final b?) (b, 1000000),
    ];
    bool? keepsBlockers;
    for (final a in legal.whereType<DeclareAttackAction>()) {
      final atk = s.findInPlay(a.attackerInstanceId);
      final tgt = s.findInPlay(a.targetInstanceId);
      if (atk == null || tgt == null) continue;
      if (s.canBlock(atk.$2, catalog) &&
          (keepsBlockers ??= bot._holdsBack(s, seat))) {
        continue;
      }
      final atkP = s.effectivePower(seat, atk.$2, catalog);
      final tgtP = s.effectivePower(seat.opponent, tgt.$2, catalog);
      if (atkP < tgtP) continue;
      final isL = tgt.$2.instanceId == opp.leader.instanceId;
      ranked.add((
        a,
        isL ? (opp.life.isEmpty ? 500000 + atkP : 10000 + atkP) : 15000 + tgtP,
      ));
    }
    return _rank(ranked, 8);
  }

  GameAction? _pick(
    GameState s,
    List<GameAction> cands,
    int floor, {
    required bool battle,
    bool readyBonus = true,
  }) {
    GameAction? best;
    var bestScore = floor;
    for (final a in cands) {
      if (rem < (battle ? 3 : 1)) break;
      final after = _sim(s, a, battle: battle);
      if (after == null) continue;
      final sc = _eval(after, readyBonus: readyBonus);
      if (sc > bestScore) {
        bestScore = sc;
        best = a;
      }
    }
    return best;
  }

  GameState? _sim(GameState s, GameAction action, {required bool battle}) {
    if (!_take()) return null;
    GameState step(GameState st, PlayerSeat w, GameAction a) =>
        engine.applyAction(st, w, a).valueOrNull ?? st;
    final first = engine.applyAction(s, seat, action).valueOrNull;
    if (first == null || first.isGameOver) return first;
    var cur = first;
    // One choice of targets, and those that come before it: whether to use the
    // ability, what to pay, and which card to play.
    var more = true;
    while (more) {
      final p = cur.pendingPrompt;
      if (p?.player != seat && p is! ConfirmAbilityPrompt) break;
      switch (p) {
        case ConfirmAbilityPrompt(:final player, :final trigger) when _take():
          cur = step(cur, player, bot._chooseToUse(cur, player, trigger));
        case final ChooseOptionPrompt choice when _take():
          cur = step(cur, seat, bot._chooseOption(cur, seat, choice));
        case final ArrangeCardsPrompt arrange when _take():
          final all = engine.legalActions(cur, seat);
          cur = step(
            cur,
            seat,
            bot._chooseArrangement(cur, seat, arrange, all),
          );
        case SelectTargetsPrompt(:final pendingEffect) when _take():
          more =
              pendingEffect is MoveCardsEffect ||
              pendingEffect is ReturnEnergyEffect ||
              pendingEffect is RevealFromHandEffect ||
              pendingEffect is AttachEnergyEffect ||
              pendingEffect is ActivateEventEffect ||
              pendingEffect is PlayCardEffect;
          final pl = engine.legalActions(cur, seat);
          if (pl.isNotEmpty) {
            cur = step(cur, seat, bot._chooseTargets(cur, seat, p, pl));
          }
        case _:
          more = false;
      }
    }
    if (!battle || cur.isGameOver || cur.battle == null) return cur;
    final b = cur.battle!;
    if (b.step == .block && _take()) {
      final dl = engine.legalActions(cur, b.defenderSeat);
      final pick = b.defenderSeat == seat
          ? bot._findDeclineBlock(dl)
          : bot._chooseBlocker(cur, b.defenderSeat, b, dl);
      if (pick != null) cur = step(cur, b.defenderSeat, pick);
    }
    if (!cur.isGameOver && cur.battle?.step == .counter && _take()) {
      cur = step(cur, cur.battle!.defenderSeat, const PassCounterStepAction());
    }
    return cur;
  }

  int _eval(GameState s, {bool readyBonus = true}) {
    if (s.isGameOver) return s.winner == seat ? 1000000 : -1000000;
    final self = s.boardOf(seat);
    final opp = s.boardOf(seat.opponent);
    final selfLP = s.effectivePower(seat, self.leader, catalog);
    final oppLP = s.effectivePower(seat.opponent, opp.leader, catalog);
    final minR = opp.characters.where((c) => c.rested).fold<int>(oppLP, (m, c) {
      final p = s.effectivePower(seat.opponent, c, catalog);
      return p < m ? p : m;
    });
    int unit(PlayerSeat o, CardInstance c, bool isL) {
      bool kw(CardKeyword k) => s.hasKeyword(c, k, catalog);
      final d = catalog.require(c.cardId);
      final p = s.effectivePower(o, c, catalog);
      final lp = o == seat ? oppLP : selfLP;
      final mr = o == seat ? minR : selfLP;
      var v = isL ? 0 : 2000 + s.effectiveCost(c, catalog) * 450 + p ~/ 2;
      if (!isL) {
        if (c.rested) v -= 350;
        if (kw(.blocker)) {
          final life = s.boardOf(o).life.length;
          v += (life <= 3 ? 2800 : 1700) + (c.rested ? 0 : 700);
        }
        for (final (keyword, bonus) in _bonuses) {
          if (kw(keyword)) v += bonus;
        }
        if (c.rested && kw(.staysRested)) v -= 1500;
        if (kw(.rush) && c.turnPlayed == s.turnNumber && !c.rested) v += 1400;
      }
      final ready =
          readyBonus &&
          o == s.activePlayer &&
          !c.rested &&
          s.turnNumber >= catalog.rules.firstAttackTurn;
      if (ready && (isL || !s.waitsToAttack(c, catalog))) {
        v +=
            (isL ? 1000 : 600) +
            (p >= lp
                ? (isL ? 2600 : 2200) + (p >= lp + 2000 ? 1300 : 0)
                : (p >= mr ? 1500 : 0));
        if (d.abilities.any(
          (a) => a.energyRequired > 0 && c.attachedEnergy >= a.energyRequired,
        )) {
          v += 3200;
        }
      }
      return v;
    }

    var score =
        _lifeVal(self.life.length) -
        _lifeVal(opp.life.length) +
        self.hand.fold<int>(0, (t, c) => t + _handVal(c)) -
        opp.hand.length * 2800 +
        unit(seat, self.leader, true) -
        unit(opp.seat, opp.leader, true) +
        ((self.stage != null ? 1 : 0) - (opp.stage != null ? 1 : 0)) * 1800 +
        ((self.totalEnergy - self.energyDeck) -
                (opp.totalEnergy - opp.energyDeck)) *
            900;
    var ready = bot._canAttackThisTurn(s, self.leader) ? 1 : 0;
    for (final c in self.characters) {
      score += unit(seat, c, false);
      if (bot._canAttackThisTurn(s, c)) ready++;
    }
    var oppBlk = 0;
    for (final c in opp.characters) {
      score -= unit(opp.seat, c, false);
      if (s.canBlock(c, catalog)) oppBlk++;
    }
    if (ready > 0 && oppBlk == 0 && opp.characters.isNotEmpty) score += 400;
    if (self.life.length <= 3 && self.activeEnergy > 0 && opp.life.isNotEmpty) {
      for (final c in self.hand) {
        if (c.cardId == rid) continue;
        final d = catalog.require(c.cardId);
        if (d.type == .event &&
            bot._counterEventPowerBonus(d) > 0 &&
            s.effectiveCost(c, catalog) <= self.activeEnergy) {
          score += 900;
          break;
        }
      }
    }
    if (s.pendingPrompt is SelectFromRevealedPrompt &&
        s.pendingPrompt!.player == seat) {
      score += 2200;
    }
    // It was only taken where it is worth what it has cost.
    if (s.nextTurnOf == seat) score += 30000;
    if (opp.life.isEmpty && ready > oppBlk) score += 18000;
    if (self.life.isEmpty && oppBlk == 0) score -= 6000;
    if (self.deck.length <= 3) score -= (4 - self.deck.length) * 15000;
    return score;
  }

  int _lifeVal(int life) => life <= 0
      ? 0
      : (life < _lifeCurve.length
            ? _lifeCurve[life]
            : 54500 + (life - 5) * 4000);
  int _handVal(CardInstance c) => c.cardId == rid
      ? 2800
      : 2400 +
            (catalog.require(c.cardId).counter >= 2000
                ? 1400
                : (catalog.require(c.cardId).counter >= 1000 ? 700 : 0));
  List<GameAction> _rank(List<(GameAction, int)> r, int lim) => _uniq([
    for (final e in r..sort((a, b) => b.$2.compareTo(a.$2))) e.$1,
  ], lim);
  List<GameAction> _uniq(List<GameAction> xs, int lim) {
    final out = <GameAction>[];
    for (final x in xs) {
      if (!out.contains(x) && (out..add(x)).length >= lim) break;
    }
    return out;
  }
}
