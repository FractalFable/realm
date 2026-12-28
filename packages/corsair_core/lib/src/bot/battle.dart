part of '../solo_bot.dart';

/// When the bot blocks and counters.
extension _BotBattle on SoloBot {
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

  /// [legal] without the Blockers whose use loses the match at once.
  List<GameAction> _withoutLosingBlocks(
    List<GameAction> legal,
    GameState state,
    PlayerSeat seat,
  ) {
    if (!state
        .cardsInPlay(seat.opponent)
        .any((c) => catalog.require(c.cardId).hasAbilityFor(.onBlockerUsed))) {
      return legal;
    }
    final engine = GameEngine(catalog, writesLog: false);
    return [
      for (final action in legal)
        if (action is! DeclareBlockerAction ||
            engine.applyAction(state, seat, action).valueOrNull?.winner !=
                seat.opponent)
          action,
    ];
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

    // Saves the Character in another way, whatever it would take to win.
    final saver = legal
        .where((action) => _savesTarget(state, seat, battle, action))
        .firstOrNull;
    if (needed > maxWillingSpend) {
      return saver ?? passAction ?? legal.last;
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
        final bonus = _counterEventPowerBonus(
          def,
          battle: (state, battle, card.instanceId),
        );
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
      return saver ?? passAction ?? legal.last;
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

  /// The power that the Event [def] can give as a Counter.
  ///
  /// With [battle], only what its attacked card can get. Many Events help some
  /// cards only, such as those with one name.
  int _counterEventPowerBonus(
    CardDefinition def, {
    (GameState, ActiveBattle, String sourceInstanceId)? battle,
  }) {
    final abilities = def.abilitiesFor(.counter);
    if (abilities.isEmpty) {
      return 0;
    }
    var bonus = 0;
    for (final step in abilities.first.effects) {
      if (step is ModifyPowerEffect &&
          step.delta > 0 &&
          step.target.owner != .opponent &&
          (battle == null || _canHelpTarget(battle, step.target))) {
        bonus += step.delta;
      }
    }
    return bonus;
  }

  bool _canHelpTarget(
    (GameState, ActiveBattle, String sourceInstanceId) battle,
    TargetFilter filter,
  ) {
    final (state, ActiveBattle(:targetInstanceId), source) = battle;
    final found = state.findInPlay(targetInstanceId);
    if (found == null) {
      return false;
    }
    final (owner, card) = found;
    final isLeader = state.boardOf(owner).leader.instanceId == targetInstanceId;
    return switch (filter.zone) {
          .leader => isLeader,
          .character => !isLeader,
          .leaderOrCharacter || .field => true,
          _ => false,
        } &&
        state.matchesFilter(
          owner,
          card,
          filter,
          catalog,
          sourceInstanceId: source,
        );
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

  /// Whether [action] is an Event that gives an ability with which the attacked
  /// Character can stay, and that is worth both cards.
  bool _savesTarget(
    GameState state,
    PlayerSeat seat,
    ActiveBattle battle,
    GameAction action,
  ) {
    final board = state.boardOf(seat);
    final target = board.characters
        .where((card) => card.instanceId == battle.targetInstanceId)
        .firstOrNull;
    final card = _countering(board, action);
    if (target == null || card == null || !_givesAbility(card)) {
      return false;
    }
    final def = catalog.require(target.cardId);
    return board.hand.length >= 2 &&
        !state.leaderHas(seat, .givenAbility, catalog) &&
        state.effectivePower(seat, target, catalog) + (def.cost ?? 0) * 1200 >
            5000 + state.effectiveCost(card, catalog) * 500;
  }

  CardInstance? _countering(PlayerBoardState board, GameAction action) =>
      action is PlayCounterCardAction
      ? board.hand
            .where((card) => card.instanceId == action.handInstanceId)
            .firstOrNull
      : null;

  bool _givesAbility(CardInstance card) => catalog
      .require(card.cardId)
      .abilitiesFor(.counter)
      .any(
        (ability) => ability.effects.any(
          (step) => step is GrantKeywordEffect && step.ability != null,
        ),
      );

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
          _counterEventPowerBonus(
            def,
            battle: (state, battle, card.instanceId),
          ),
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
          _
              when _countering(state.boardOf(seat), action) != null &&
                  _givesAbility(_countering(state.boardOf(seat), action)!) =>
            needed > 0 && _savesTarget(state, seat, battle, action),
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
}

/// Whether the player under attack has already used a card for [battle].
bool _hasCountered(GameState state, ActiveBattle battle) =>
    battle.counterPowerBonus > 0 ||
    state.powerModifiers.any(
      (modifier) =>
          modifier.targetInstanceId == battle.targetInstanceId &&
          modifier.duration == .thisBattle,
    );
