import 'ability.dart';
import 'card_catalog.dart';
import 'game_rules.dart';
import 'game_state.dart';

/// What the continuous abilities in play do to each card at the moment.
class _Continuous {
  final power = <String, int>{};
  final cost = <String, int>{};
  final keywords = <String, Set<CardKeyword>>{};

  static final none = _Continuous();
}

/// Kept for each state, because it never changes and is asked many times.
final _continuousOf = Expando<(CardCatalog, _Continuous)>();

/// The rules that the server, the bot, and the table's display share.
extension MatchRules on MatchView {
  /// Finds a card instance currently in play (Leader, Character, or Stage).
  (PlayerSeat, CardInstance)? findInPlay(String instanceId) {
    for (final seat in PlayerSeat.values) {
      for (final card in cardsInPlay(seat)) {
        if (card.instanceId == instanceId) {
          return (seat, card);
        }
      }
    }
    return null;
  }

  /// The Leader, Characters, and Stage of [seat], in that order.
  List<CardInstance> cardsInPlay(PlayerSeat seat) {
    final board = boardOf(seat);
    return [board.leader, ...board.characters, ?board.stage];
  }

  /// Whether [card] has [keyword], printed or given by an effect.
  bool hasKeyword(CardInstance card, CardKeyword keyword, CardCatalog catalog) {
    if (catalog.require(card.cardId).hasKeyword(keyword)) {
      return true;
    }
    for (final mod in keywordModifiers) {
      if (mod.targetInstanceId == card.instanceId && mod.keyword == keyword) {
        return true;
      }
    }
    return _continuous(catalog).keywords[card.instanceId]?.contains(keyword) ??
        false;
  }

  /// Whether [card], in play, could declare an attack in this turn.
  bool canAttack(CardInstance card, CardCatalog catalog) =>
      turnNumber >= catalog.rules.firstAttackTurn &&
      !card.rested &&
      switch (catalog.require(card.cardId).type) {
        .leader => true,
        .character => !waitsToAttack(card, catalog),
        .event || .stage => false,
      };

  /// Whether [card] may not attack yet because it was played in this turn.
  bool waitsToAttack(CardInstance card, CardCatalog catalog) =>
      card.turnPlayed == turnNumber &&
      !catalog.rules.attacksWhenPlayed &&
      !hasKeyword(card, .rush, catalog);

  /// Whether an attack may aim at [card], if it is the opponent's.
  bool canBeAttacked(CardInstance card, CardCatalog catalog) =>
      switch (catalog.require(card.cardId).type) {
        .leader => catalog.rules.attackTargets.contains(AttackTarget.leader),
        .character => catalog.rules.attackTargets.contains(
          card.rested
              ? AttackTarget.restedCharacters
              : AttackTarget.activeCharacters,
        ),
        .event || .stage => false,
      };

  /// The keywords that effects give to [card] at the moment.
  Set<CardKeyword> grantedKeywords(CardInstance card, CardCatalog catalog) => {
    for (final mod in keywordModifiers)
      if (mod.targetInstanceId == card.instanceId) mod.keyword,
    ...?_continuous(catalog).keywords[card.instanceId],
  };

  /// Computes effective combat power of [card] owned by [owner].
  int effectivePower(
    PlayerSeat owner,
    CardInstance card,
    CardCatalog catalog,
  ) => _power(owner, card, catalog, _continuous(catalog));

  /// Computes effective Energy cost of [card] (clamped at >= 0).
  int effectiveCost(CardInstance card, CardCatalog catalog) =>
      _cost(card, catalog, _continuous(catalog));

  int _power(
    PlayerSeat owner,
    CardInstance card,
    CardCatalog catalog,
    _Continuous continuous,
  ) {
    var power = catalog.require(card.cardId).power ?? 0;
    if (owner == activePlayer || catalog.rules.attachedPowerAlways) {
      power += card.attachedEnergy * catalog.rules.attachedPower;
    }
    for (final mod in powerModifiers) {
      if (mod.targetInstanceId == card.instanceId) {
        power += mod.delta;
      }
    }
    if (battle case final battle?
        when battle.targetInstanceId == card.instanceId) {
      power += battle.counterPowerBonus;
    }
    return power + (continuous.power[card.instanceId] ?? 0);
  }

  int _cost(CardInstance card, CardCatalog catalog, _Continuous continuous) {
    var cost = catalog.require(card.cardId).cost ?? 0;
    for (final mod in costModifiers) {
      if (mod.targetInstanceId == card.instanceId) {
        cost += mod.delta;
      }
    }
    cost += continuous.cost[card.instanceId] ?? 0;
    return cost < 0 ? 0 : cost;
  }

  /// The IDs of the cards that match [filter] for an ability of [controller].
  /// Hidden cards never match.
  List<String> findTargets(
    PlayerSeat controller,
    TargetFilter filter,
    CardCatalog catalog, {
    required String sourceInstanceId,
  }) => _find(
    controller,
    filter,
    catalog,
    _continuous(catalog),
    sourceInstanceId,
  );

  List<String> _find(
    PlayerSeat controller,
    TargetFilter filter,
    CardCatalog catalog,
    _Continuous continuous,
    String sourceInstanceId,
  ) {
    final seats = switch (filter.owner) {
      .self => [controller],
      .opponent => [controller.opponent],
      .any => [controller, controller.opponent],
    };
    // The two zones may overlap.
    return {
      for (final seat in seats)
        for (final zone in filter.zones)
          for (final card in _pool(boardOf(seat), zone))
            if (_matches(
              seat,
              card,
              filter,
              catalog,
              continuous,
              sourceInstanceId,
            ))
              card.instanceId,
    }.toList();
  }

  static List<CardInstance> _pool(BoardView board, TargetZone zone) =>
      switch (zone) {
        .leader => [board.leader],
        .character => board.characters,
        .leaderOrCharacter => [board.leader, ...board.characters],
        .field => [board.leader, ...board.characters, ?board.stage],
        .hand => board.knownHand,
        .trash => board.trash,
        .life => board is PlayerBoardState ? board.life : const [],
        .deckTop => board is PlayerBoardState ? board.deck : const [],
      };

  /// Whether [card] of [owner] matches [filter], apart from where it is.
  bool matchesFilter(
    PlayerSeat owner,
    CardInstance card,
    TargetFilter filter,
    CardCatalog catalog, {
    required String sourceInstanceId,
  }) => _matches(
    owner,
    card,
    filter,
    catalog,
    _continuous(catalog),
    sourceInstanceId,
  );

  bool _matches(
    PlayerSeat owner,
    CardInstance card,
    TargetFilter filter,
    CardCatalog catalog,
    _Continuous continuous,
    String sourceInstanceId,
  ) {
    if (filter.onlyIds case final ids?) {
      return ids.contains(card.instanceId);
    }
    final isSource = card.instanceId == sourceInstanceId;
    if (filter.excludeSelf && isSource || filter.onlySelf && !isSource) {
      return false;
    }
    if (filter.mustBeRested && !card.rested ||
        filter.mustBeActive && card.rested) {
      return false;
    }
    final def = catalog.require(card.cardId);
    if (filter.cardTypes.isNotEmpty && !filter.cardTypes.contains(def.type) ||
        filter.requiredColor != null &&
            !def.colors.contains(filter.requiredColor) ||
        filter.requiredTrait != null &&
            !def.traits.contains(filter.requiredTrait) ||
        filter.anyTraits.isNotEmpty &&
            !def.traits.any(filter.anyTraits.contains) ||
        filter.names.isNotEmpty && !filter.names.contains(def.name) ||
        filter.excludedNames.contains(def.name) ||
        filter.requiredAttribute != null &&
            !def.attributes.contains(filter.requiredAttribute) ||
        filter.hasLifeTrigger != null &&
            def.hasLifeTrigger != filter.hasLifeTrigger ||
        filter.withoutEffect && def.hasEffect ||
        filter.multicolored && def.colors.length < 2) {
      return false;
    }
    if (filter.traitContains case final text?
        when !def.traits.any((trait) => trait.contains(text))) {
      return false;
    }
    bool within(int? value, int? min, int? max) =>
        min == null && max == null || value != null && _within(value, min, max);
    if (!within(def.cost, filter.minBaseCost, filter.maxBaseCost) ||
        !within(def.power, filter.minBasePower, filter.maxBasePower)) {
      return false;
    }
    if (filter.requiredKeyword case final keyword?
        when !def.hasKeyword(keyword) &&
            !keywordModifiers.any(
              (m) =>
                  m.targetInstanceId == card.instanceId && m.keyword == keyword,
            ) &&
            !(continuous.keywords[card.instanceId]?.contains(keyword) ??
                false)) {
      return false;
    }
    if (filter.maxCost != null || filter.minCost != null) {
      if (def.type == .leader) {
        return false;
      }
      final cost = _cost(card, catalog, continuous);
      if (cost > (filter.maxCost ?? cost) || cost < (filter.minCost ?? cost)) {
        return false;
      }
    }
    if (filter.maxPower != null || filter.minPower != null) {
      final power = _power(owner, card, catalog, continuous);
      if (power > (filter.maxPower ?? power) ||
          power < (filter.minPower ?? power)) {
        return false;
      }
    }
    return true;
  }

  /// Whether all [conditions] of an ability of [controller] hold.
  bool conditionsMet(
    PlayerSeat controller,
    List<AbilityCondition> conditions,
    CardCatalog catalog, {
    required String sourceInstanceId,
  }) =>
      conditions.isEmpty ||
      _allMet(
        controller,
        conditions,
        catalog,
        _continuous(catalog),
        sourceInstanceId,
      );

  bool _allMet(
    PlayerSeat controller,
    List<AbilityCondition> conditions,
    CardCatalog catalog,
    _Continuous continuous,
    String sourceInstanceId,
  ) => conditions.every(
    (condition) => switch (condition) {
      LifeAtMostCondition(:final count) =>
        boardOf(controller).lifeCount <= count,
      HandAtMostCondition(:final count) =>
        boardOf(controller).handCount <= count,
      ControlsTraitCondition(:final trait, :final minCount) =>
        cardsInPlay(controller)
                .where((c) => catalog.require(c.cardId).traits.contains(trait))
                .length >=
            minCount,
      OpponentCharactersAtLeastCondition(:final count) =>
        boardOf(controller.opponent).characters.length >= count,
      YourTurnCondition() => activePlayer == controller,
      OpponentTurnCondition() => activePlayer != controller,
      PlayedThisTurnCondition() =>
        findInPlay(sourceInstanceId)?.$2.turnPlayed == turnNumber,
      TurnCondition(:final min, :final max) => _within(turnNumber, min, max),
      CountCondition(:final of, :final owner, :final min, :final max) =>
        _within(
          switch (owner) {
            .self => _count(controller, of),
            .opponent => _count(controller.opponent, of),
            .any => _count(controller, of) + _count(controller.opponent, of),
          },
          min,
          max,
        ),
      CompareCountCondition(
        :final of,
        :final minDifference,
        :final maxDifference,
      ) =>
        _within(
          _count(controller, of) - _count(controller.opponent, of),
          minDifference,
          maxDifference,
        ),
      MatchingCardsCondition(:final filter, :final min, :final max) => _within(
        _find(controller, filter, catalog, continuous, sourceInstanceId).length,
        min,
        max,
      ),
      AnyOfCondition(:final conditions) => conditions.any(
        (c) => _allMet(controller, [c], catalog, continuous, sourceInstanceId),
      ),
    },
  );

  static bool _within(int value, int? min, int? max) =>
      value >= (min ?? value) && value <= (max ?? value);

  int _count(PlayerSeat seat, Countable of) {
    final board = boardOf(seat);
    return switch (of) {
      .life => board.lifeCount,
      .hand => board.handCount,
      .deck => board.deckCount,
      .trash => board.trash.length,
      .characters => board.characters.length,
      .energy =>
        board.activeEnergy + board.restedEnergy + _count(seat, .attachedEnergy),
      .attachedEnergy => [
        board.leader,
        ...board.characters,
      ].fold<int>(0, (sum, c) => sum + c.attachedEnergy),
      .activeEnergy => board.activeEnergy,
      .restedEnergy => board.restedEnergy,
    };
  }

  /// Adds up the continuous abilities of the cards in play, and of cards in
  /// hand that change their own cost.
  ///
  /// Their conditions and filters see power, cost, and keywords as they are
  /// without any continuous ability, so that no two can depend on each other.
  _Continuous _continuous(CardCatalog catalog) {
    if (!catalog.hasContinuousAbilities) {
      return _Continuous.none;
    }
    if (_continuousOf[this] case (final known, final result)
        when identical(known, catalog)) {
      return result;
    }
    final result = _Continuous();
    for (final seat in PlayerSeat.values) {
      for (final card in cardsInPlay(seat)) {
        _addContinuous(result, seat, card, catalog, inHand: false);
      }
      for (final card in boardOf(seat).knownHand) {
        _addContinuous(result, seat, card, catalog, inHand: true);
      }
    }
    _continuousOf[this] = (catalog, result);
    return result;
  }

  void _addContinuous(
    _Continuous result,
    PlayerSeat seat,
    CardInstance card,
    CardCatalog catalog, {
    required bool inHand,
  }) {
    for (final ability in catalog.require(card.cardId).abilities) {
      if (ability.trigger != .continuous ||
          card.attachedEnergy < ability.energyRequired ||
          !_allMet(
            seat,
            ability.conditions,
            catalog,
            _Continuous.none,
            card.instanceId,
          )) {
        continue;
      }
      for (final effect in ability.effects) {
        final target = switch (effect) {
          ModifyPowerEffect(:final target) ||
          ModifyCostEffect(:final target) ||
          GrantKeywordEffect(:final target) => target,
          _ => null,
        };
        if (target == null ||
            inHand && !(target.zone == .hand && target.onlySelf)) {
          continue;
        }
        for (final id in _find(
          seat,
          target,
          catalog,
          _Continuous.none,
          card.instanceId,
        )) {
          switch (effect) {
            case ModifyPowerEffect(:final delta):
              result.power[id] = (result.power[id] ?? 0) + delta;
            case ModifyCostEffect(:final delta):
              result.cost[id] = (result.cost[id] ?? 0) + delta;
            case GrantKeywordEffect(:final keyword):
              (result.keywords[id] ??= {}).add(keyword);
            default:
              break;
          }
        }
      }
    }
  }
}
