import 'ability.dart';
import 'card_catalog.dart';
import 'game_state.dart';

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
    return false;
  }

  /// The keywords that effects give to [card] at the moment.
  Set<CardKeyword> grantedKeywords(CardInstance card, CardCatalog catalog) => {
    for (final mod in keywordModifiers)
      if (mod.targetInstanceId == card.instanceId) mod.keyword,
  };

  /// Computes effective combat power of [card] owned by [owner].
  int effectivePower(PlayerSeat owner, CardInstance card, CardCatalog catalog) {
    var power = catalog.require(card.cardId).power ?? 0;
    if (owner == activePlayer) {
      power += card.attachedEnergy * 1000;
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
    return power;
  }

  /// Computes effective Energy cost of [card] (clamped at >= 0).
  int effectiveCost(CardInstance card, CardCatalog catalog) {
    var cost = catalog.require(card.cardId).cost ?? 0;
    for (final mod in costModifiers) {
      if (mod.targetInstanceId == card.instanceId) {
        cost += mod.delta;
      }
    }
    return cost < 0 ? 0 : cost;
  }

  /// The IDs of the cards that match [filter] for an ability of [controller].
  /// Hidden cards never match.
  List<String> findTargets(
    PlayerSeat controller,
    TargetFilter filter,
    CardCatalog catalog, {
    required String sourceInstanceId,
  }) {
    final seats = switch (filter.owner) {
      .self => [controller],
      .opponent => [controller.opponent],
      .any => [controller, controller.opponent],
    };
    return [
      for (final seat in seats)
        for (final card in _pool(boardOf(seat), filter.zone))
          if (matchesFilter(
            seat,
            card,
            filter,
            catalog,
            sourceInstanceId: sourceInstanceId,
          ))
            card.instanceId,
    ];
  }

  static List<CardInstance> _pool(BoardView board, TargetZone zone) =>
      switch (zone) {
        .leader => [board.leader],
        .character => board.characters,
        .leaderOrCharacter => [board.leader, ...board.characters],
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
  }) {
    if (filter.excludeSelf && card.instanceId == sourceInstanceId ||
        filter.mustBeRested && !card.rested ||
        filter.mustBeActive && card.rested) {
      return false;
    }
    final def = catalog.require(card.cardId);
    if (filter.cardTypes.isNotEmpty && !filter.cardTypes.contains(def.type) ||
        filter.requiredColor != null &&
            !def.colors.contains(filter.requiredColor) ||
        filter.requiredTrait != null &&
            !def.traits.contains(filter.requiredTrait)) {
      return false;
    }
    if (filter.maxCost case final maxCost?
        when def.type == .leader || effectiveCost(card, catalog) > maxCost) {
      return false;
    }
    if (filter.maxPower case final maxPower?
        when effectivePower(owner, card, catalog) > maxPower) {
      return false;
    }
    return true;
  }

  /// Whether all [conditions] of an ability of [controller] hold.
  bool conditionsMet(
    PlayerSeat controller,
    List<AbilityCondition> conditions,
    CardCatalog catalog,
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
    },
  );
}
