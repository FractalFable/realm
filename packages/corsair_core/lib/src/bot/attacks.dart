part of '../solo_bot.dart';

/// Whom the bot attacks, and what Energy it gives for it.
extension _BotAttacks on SoloBot {
  int _powerOf(GameState state, String instanceId) {
    final (seat, card) = state.findInPlay(instanceId)!;
    return state.effectivePower(seat, card, catalog);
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
      // Cards from the hand are worth more than most attacks.
      if (state.attackPrice(attacker) > 0 &&
          !(targetIsLeader && opp.life.length <= 1)) {
        continue;
      }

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
}

/// From here on, going for the win beats any other plan for the turn.
const _likelyLethal = 0.5;
