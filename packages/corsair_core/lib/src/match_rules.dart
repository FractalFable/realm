import 'dart:math';

import 'ability.dart';
import 'card_catalog.dart';
import 'game_rules.dart';
import 'game_state.dart';

/// The order in which continuous abilities are added up.
enum _Stage { silencing, costs, others }

/// What the continuous abilities in play do to each card at the moment.
class _Continuous {
  _Continuous(this.catalog);

  final CardCatalog? catalog;
  final power = <String, int>{};
  final basePower = <String, int>{};
  final cost = <String, int>{};
  final counter = <String, int>{};
  final baseCounter = <String, int>{};
  final keywords = <String, Set<CardKeyword>>{};

  /// Keywords that are only about some other cards, as which player sees those.
  final against = <String, List<(CardKeyword, PlayerSeat, TargetFilter)>>{};

  static final none = _Continuous(null);
}

/// Notes about views that have no place for them.
final _notesOf = Expando<StateNotes>();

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
  bool hasKeyword(
    CardInstance card,
    CardKeyword keyword,
    CardCatalog catalog,
  ) => _hasKeyword(card, keyword, catalog, _continuous(catalog));

  bool _hasKeyword(
    CardInstance card,
    CardKeyword keyword,
    CardCatalog catalog,
    _Continuous continuous,
  ) =>
      _isGiven(card, keyword, continuous) ||
      catalog.require(card.cardId).hasKeyword(keyword) &&
          !_isGiven(card, .silenced, continuous);

  /// Like [hasKeyword], but a card that is not in play has only the keywords
  /// that it has by itself, whatever effects did to it when it was there.
  bool hasKeywordWhereItIs(
    CardInstance card,
    CardKeyword keyword,
    CardCatalog catalog,
  ) => _hasWhereItIs(card, keyword, catalog, _continuous(catalog));

  bool _hasWhereItIs(
    CardInstance card,
    CardKeyword keyword,
    CardCatalog catalog,
    _Continuous continuous,
  ) => findInPlay(card.instanceId) == null
      ? catalog.require(card.cardId).hasKeyword(keyword) ||
            (continuous.keywords[card.instanceId]?.contains(keyword) ?? false)
      : _hasKeyword(card, keyword, catalog, continuous);

  /// Whether an effect gives [keyword] to [card].
  bool _isGiven(
    CardInstance card,
    CardKeyword keyword,
    _Continuous continuous,
  ) {
    for (final mod in keywordModifiers) {
      if (mod.targetInstanceId == card.instanceId &&
          mod.keyword == keyword &&
          mod.against == null) {
        return true;
      }
    }
    return continuous.keywords[card.instanceId]?.contains(keyword) ?? false;
  }

  /// Whether [card] is not K.O.'d in the battle that is going on.
  bool isBattleProof(CardInstance card, CardCatalog catalog) {
    final continuous = _continuous(catalog);
    if (_hasKeyword(card, .battleProof, catalog, continuous)) {
      return true;
    }
    final foeId = card.instanceId == battle?.attackerInstanceId
        ? battle?.targetInstanceId
        : battle?.attackerInstanceId;
    final foe = foeId == null ? null : findInPlay(foeId);
    return foe != null &&
        _isAgainst(card, .battleProof, foe.$1, foe.$2, catalog);
  }

  /// Whether [card] has [keyword] only about some cards, and [other] of [owner]
  /// is one of those.
  bool _isAgainst(
    CardInstance card,
    CardKeyword keyword,
    PlayerSeat owner,
    CardInstance other,
    CardCatalog catalog,
  ) {
    final type = catalog.require(other.cardId).type;
    return [
      for (final mod in keywordModifiers)
        if (mod.targetInstanceId == card.instanceId)
          if (mod.against case final against?)
            (mod.keyword, mod.sourceSeat, against),
      ...?_continuous(catalog).against[card.instanceId],
    ].any(
      (one) =>
          one.$1 == keyword &&
          switch (one.$3.zone) {
            .leader => type == .leader,
            .character => type == .character,
            _ => type == .leader || type == .character,
          } &&
          _isMeant(one.$2, one.$3, owner, other, catalog),
    );
  }

  /// Whether [filter] of [controller] means [card] of [owner], wherever the
  /// card is.
  bool _isMeant(
    PlayerSeat controller,
    TargetFilter? filter,
    PlayerSeat owner,
    CardInstance card,
    CardCatalog catalog,
  ) =>
      filter != null &&
      switch (filter.owner) {
        .self => owner == controller,
        .opponent => owner != controller,
        .any => true,
      } &&
      _matches(
        owner,
        card,
        filter,
        catalog,
        _continuous(catalog),
        '',
        controller,
      );

  /// Whether an effect of [seat] may not do [what]. [sourceType] is that of the
  /// card with the effect, if it is known.
  bool forbidsEffect(
    PlayerSeat seat,
    Forbidden what, {
    required CardType? sourceType,
  }) => restrictions.any(
    (r) =>
        r.what == what &&
        r.sourceSeat == seat &&
        (r.cardTypes.isEmpty || r.cardTypes.contains(sourceType)),
  );

  /// Whether one choice with [filter] can take the cards [ids] together. Each
  /// has to match [filter] on its own, too.
  bool fitTogether(
    TargetFilter filter,
    Iterable<String> ids,
    CardCatalog catalog,
  ) {
    if (!filter.isAboutAll) {
      return true;
    }
    final names = <String>{};
    var cost = 0;
    var power = 0;
    for (final seat in PlayerSeat.values) {
      final board = boardOf(seat);
      for (final card in [
        ...cardsInPlay(seat),
        ...board.trash,
        ...board.knownHand,
      ]) {
        if (!ids.contains(card.instanceId)) {
          continue;
        }
        if (filter.differentNames &&
            !catalog.require(card.cardId).names.every(names.add)) {
          return false;
        }
        // Names are asked for while always-on effects are still counted.
        if (filter.maxTotalCost != null) {
          cost += effectiveCost(card, catalog);
        }
        if (filter.maxTotalPower != null) {
          power += effectivePower(seat, card, catalog);
        }
      }
    }
    return cost <= (filter.maxTotalCost ?? cost) &&
        power <= (filter.maxTotalPower ?? power);
  }

  /// What [card] adds as a Counter from the hand. An Event with an ability for
  /// that does what it says instead.
  int counterOf(CardInstance card, CardCatalog catalog) {
    final def = catalog.require(card.cardId);
    if (def.type == .event && def.abilitiesFor(.counter).isNotEmpty) {
      return 0;
    }
    final continuous = _continuous(catalog);
    final base = continuous.baseCounter[card.instanceId] ?? def.counter;
    return max(0, base + (continuous.counter[card.instanceId] ?? 0));
  }

  /// Whether nothing keeps [seat] from playing [card].
  bool mayPlay(
    PlayerSeat seat,
    CardInstance card,
    CardCatalog catalog, {
    required bool fromHand,
  }) => !restrictions.any(
    (r) =>
        r.what == .play &&
        (fromHand || !r.fromHand) &&
        _isMeant(r.sourceSeat, r.filter, seat, card, catalog),
  );

  /// The effects that make [card] of [seat] cheaper if they play it next.
  List<KeywordModifier> discountsOf(
    PlayerSeat seat,
    CardInstance card,
    CardCatalog catalog,
  ) => [
    for (final mod in keywordModifiers)
      if (mod.keyword == .cheaperNextPlay &&
          mod.targetInstanceId == boardOf(seat).leader.instanceId &&
          catalog.require(card.cardId).type != .event &&
          _isMeant(mod.sourceSeat, mod.against, seat, card, catalog))
        mod,
  ];

  /// What [seat] pays to play [card] from the hand.
  ///
  /// The cost of the card stays as it is for effects that ask for it.
  int playCost(PlayerSeat seat, CardInstance card, CardCatalog catalog) =>
      switch (discountsOf(seat, card, catalog)) {
        [] => effectiveCost(card, catalog),
        final discounts => max(
          0,
          discounts.fold(
            unlimitedCost(card, catalog),
            (cost, mod) => cost - (mod.count ?? 0),
          ),
        ),
      };

  /// Whether the Leader of [seat] has [keyword], one that
  /// [CardKeyword.isOfLeader].
  bool leaderHas(PlayerSeat seat, CardKeyword keyword, CardCatalog catalog) =>
      catalog.keywordsInUse.contains(keyword) &&
      hasKeyword(boardOf(seat).leader, keyword, catalog);

  /// Whether nothing happens when [seat] plays [card] and it has an ability
  /// for that. Events are not meant.
  bool losesOnPlay(PlayerSeat seat, CardDefinition card, CardCatalog catalog) =>
      card.type != .event && leaderHas(seat, .noOnPlay, catalog);

  /// How many rested Energy of [seat] stay so in their next refresh.
  int energyKeptRested(PlayerSeat seat) => min(
    boardOf(seat).restedEnergy,
    _counted(boardOf(seat).leader, .energyStaysRested),
  );

  /// How many rested Energy of [seat] an effect can still keep from the next
  /// refresh.
  int energyToKeep(PlayerSeat seat) =>
      boardOf(seat).restedEnergy - energyKeptRested(seat);

  /// How many cards from their hand a player trashes to attack with [card].
  int attackPrice(CardInstance card) => _counted(card, .paysToAttack);

  int _counted(CardInstance card, CardKeyword keyword) => keywordModifiers.fold(
    0,
    (sum, mod) =>
        mod.keyword == keyword && mod.targetInstanceId == card.instanceId
        ? sum + (mod.count ?? 0)
        : sum,
  );

  bool _canPayAttack(CardInstance card) => switch (attackPrice(card)) {
    0 => true,
    final price => switch (findInPlay(card.instanceId)) {
      (final owner, _) => boardOf(owner).handCount >= price,
      null => false,
    },
  };

  /// Whether [card], in play, could declare an attack in this turn.
  bool canAttack(CardInstance card, CardCatalog catalog) =>
      _canPayAttack(card) &&
      turnNumber >= catalog.rules.firstAttackTurn &&
      !card.rested &&
      !hasKeyword(card, .cannotAttack, catalog) &&
      !hasKeyword(card, .cannotBeRested, catalog) &&
      switch (catalog.require(card.cardId).type) {
        .leader => true,
        .character => !waitsToAttack(card, catalog),
        .event || .stage => false,
      };

  /// Whether [card] may not attack yet because it was played in this turn.
  bool waitsToAttack(CardInstance card, CardCatalog catalog) =>
      card.turnPlayed == turnNumber &&
      !catalog.rules.attacksWhenPlayed &&
      !hasKeyword(card, .rush, catalog) &&
      !hasKeyword(card, .rushCharacters, catalog);

  /// Whether an attack of [attacker] may aim at [card], if it is the
  /// opponent's.
  bool canBeAttacked(
    CardInstance card,
    CardCatalog catalog, {
    required CardInstance attacker,
  }) {
    final targets = catalog.rules.attackTargets;
    if (findInPlay(card.instanceId) case (final owner, _)
        when _isAgainst(attacker, .cannotAttack, owner, card, catalog)) {
      return false;
    }
    if (!hasKeyword(card, .drawsAttacks, catalog) &&
        findInPlay(card.instanceId) != null &&
        cardsInPlay(findInPlay(card.instanceId)!.$1)
            .any((other) => hasKeyword(other, .drawsAttacks, catalog))) {
      return false;
    }
    return switch (catalog.require(card.cardId).type) {
      .leader =>
        targets.contains(AttackTarget.leader) &&
            (attacker.turnPlayed != turnNumber ||
                catalog.rules.attacksWhenPlayed ||
                catalog.require(attacker.cardId).type == .leader ||
                hasKeyword(attacker, .rush, catalog)),
      .character when card.rested => targets.contains(
        AttackTarget.restedCharacters,
      ),
      .character =>
        targets.contains(AttackTarget.activeCharacters) ||
            hasKeyword(attacker, .attacksActive, catalog),
      .event || .stage => false,
    };
  }

  /// Whether [card], in play, could block an attack on another card, if the
  /// attacker can be blocked.
  bool canBlock(CardInstance card, CardCatalog catalog) =>
      !card.rested &&
      hasKeyword(card, .blocker, catalog) &&
      !hasKeyword(card, .cannotBlock, catalog) &&
      !hasKeyword(card, .cannotBeRested, catalog) &&
      switch (findInPlay(card.instanceId)) {
        (final owner, _) => !restrictions.any(
          (r) =>
              r.what == .block &&
              _isMeant(r.sourceSeat, r.filter, owner, card, catalog),
        ),
        null => true,
      };

  /// Whether the Character [card] can block for its player as things stand: an
  /// attack that can still be blocked, or else the next one. An attack on the card itself
  /// it cannot, and some attackers nobody can.
  bool isBlocker(CardInstance card, CardCatalog catalog) {
    if (catalog.require(card.cardId).type != .character ||
        !canBlock(card, catalog)) {
      return false;
    }
    final battle = this.battle;
    if (battle == null ||
        // Too late for this attack, but not for the next one.
        battle.step != .attack && battle.step != .block ||
        findInPlay(card.instanceId)?.$1 != battle.defenderSeat) {
      return true;
    }
    final attacker = findInPlay(battle.attackerInstanceId)?.$2;
    return card.instanceId != battle.targetInstanceId &&
        !(attacker != null && hasKeyword(attacker, .evasive, catalog));
  }

  /// Whether a keyword keeps [card] of [owner] from what [effect] of
  /// [controller] would do to it. The effect is that of the card
  /// [sourceInstanceId].
  bool resists(
    PlayerSeat owner,
    CardInstance card,
    EffectStep effect,
    PlayerSeat controller,
    CardCatalog catalog, {
    required String sourceInstanceId,
  }) => switch (effect) {
    RestTargetEffect() =>
      hasKeyword(card, .cannotBeRested, catalog) ||
          owner != controller && hasKeyword(card, .restProof, catalog),
    KoTargetEffect() || KoAllEffect() =>
      owner != controller &&
              (hasKeyword(card, .effectProof, catalog) ||
                  hasKeyword(card, .koProof, catalog)) ||
          switch (_anywhere(sourceInstanceId)) {
            final source? => _isAgainst(
              card,
              .koProof,
              controller,
              source,
              catalog,
            ),
            null => false,
          },
    BounceToHandEffect() || BottomDeckEffect() || MoveCardsEffect() =>
      owner != controller && hasKeyword(card, .effectProof, catalog),
    _ => false,
  };

  /// The keywords that effects give to [card] at the moment.
  Set<CardKeyword> grantedKeywords(CardInstance card, CardCatalog catalog) => {
    for (final mod in keywordModifiers)
      if (mod.targetInstanceId == card.instanceId && mod.against == null)
        mod.keyword,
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

  /// Whether what an effect did to the card [targetId] counts for [card]. Once
  /// a card has left play, it is a new one, and nothing of that is left.
  bool _reaches(String targetId, CardInstance card) =>
      targetId == card.instanceId && findInPlay(targetId) != null;

  int _power(
    PlayerSeat owner,
    CardInstance card,
    CardCatalog catalog,
    _Continuous continuous,
  ) {
    var power = _basePower(card, catalog, continuous) ?? 0;
    if (owner == activePlayer || catalog.rules.attachedPowerAlways) {
      power += card.attachedEnergy * catalog.rules.attachedPower;
    }
    for (final mod in powerModifiers) {
      if (!mod.isBase && _reaches(mod.targetInstanceId, card)) {
        power += mod.delta;
      }
    }
    if (battle case final battle?
        when _reaches(battle.targetInstanceId, card)) {
      power += battle.counterPowerBonus;
    }
    return power + (continuous.power[card.instanceId] ?? 0);
  }

  /// The printed power of [card], or the highest one that an effect puts in
  /// its place.
  int? _basePower(
    CardInstance card,
    CardCatalog catalog,
    _Continuous continuous,
  ) {
    var base = continuous.basePower[card.instanceId];
    for (final mod in powerModifiers) {
      if (mod.isBase &&
          mod.delta > (base ?? mod.delta - 1) &&
          _reaches(mod.targetInstanceId, card)) {
        base = mod.delta;
      }
    }
    return base ?? catalog.require(card.cardId).power;
  }

  /// The power that [card] has before anything adds to it, if it has one.
  int? basePower(CardInstance card, CardCatalog catalog) =>
      _basePower(card, catalog, _continuous(catalog));

  /// How often something counts that is [per] an amount.
  int timesOf(
    PlayerSeat controller,
    Per per,
    CardCatalog catalog, {
    required String sourceInstanceId,
  }) =>
      _times(controller, per, catalog, _continuous(catalog), sourceInstanceId);

  int _times(
    PlayerSeat controller,
    Per per,
    CardCatalog catalog,
    _Continuous continuous,
    String sourceInstanceId,
  ) {
    if (per.known != null) {
      // Until the engine knows it, that much is likely.
      return 1;
    }
    if (per.times case final times?) {
      return times;
    }
    final count = switch (per.filter) {
      final filter? => _countApart(
        _find(controller, filter, catalog, continuous, sourceInstanceId),
        filter,
        catalog,
      ),
      null => _countOf(controller, per.of!, per.owner, catalog, continuous),
    };
    return count ~/ per.every;
  }

  /// The power that [effect] of [controller] gives, or `null` if it is that of
  /// a card that is not there.
  int? basePowerOf(
    PlayerSeat controller,
    SetBasePowerEffect effect,
    CardCatalog catalog, {
    required String sourceInstanceId,
  }) => _basePowerOf(
    controller,
    effect,
    catalog,
    _continuous(catalog),
    sourceInstanceId,
  );

  int? _basePowerOf(
    PlayerSeat controller,
    SetBasePowerEffect effect,
    CardCatalog catalog,
    _Continuous continuous,
    String sourceInstanceId,
  ) {
    final sameAs = effect.sameAs;
    if (sameAs == null) {
      return effect.power;
    }
    int? highest;
    for (final id in _find(
      controller,
      sameAs,
      catalog,
      continuous,
      sourceInstanceId,
    )) {
      if (findInPlay(id) case (final owner, final card)
          when catalog.require(card.cardId).power != null) {
        final power = effect.ofBase
            ? _basePower(card, catalog, continuous) ?? 0
            : _power(owner, card, catalog, continuous);
        highest = max(highest ?? power, power);
      }
    }
    return highest;
  }

  int _cost(CardInstance card, CardCatalog catalog, _Continuous continuous) =>
      max(0, _unlimitedCost(card, catalog, continuous));

  /// What [card] would cost if a cost could be less than nothing.
  int unlimitedCost(CardInstance card, CardCatalog catalog) =>
      _unlimitedCost(card, catalog, _continuous(catalog));

  int _unlimitedCost(
    CardInstance card,
    CardCatalog catalog,
    _Continuous continuous,
  ) {
    var cost = catalog.require(card.cardId).cost ?? 0;
    for (final mod in costModifiers) {
      if (_reaches(mod.targetInstanceId, card)) {
        cost += mod.delta;
      }
    }
    return cost + (continuous.cost[card.instanceId] ?? 0);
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
              controller,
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

  /// Whether an effect with [filter] could choose the Leader or Character
  /// [instanceId]. Whose card it is has to fit already.
  bool isChoosable(
    String instanceId,
    TargetFilter filter,
    CardCatalog catalog, {
    required String sourceInstanceId,
  }) {
    final found = findInPlay(instanceId);
    if (found == null) {
      return false;
    }
    final (owner, card) = found;
    final isLeader = boardOf(owner).leader.instanceId == instanceId;
    return switch (filter.zone) {
          .leader => isLeader,
          .character => !isLeader,
          .leaderOrCharacter || .field => true,
          _ => false,
        } &&
        matchesFilter(
          owner,
          card,
          filter,
          catalog,
          sourceInstanceId: sourceInstanceId,
        );
  }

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
    filter.owner == .opponent ? owner.opponent : owner,
  );

  bool _matches(
    PlayerSeat owner,
    CardInstance card,
    TargetFilter filter,
    CardCatalog catalog,
    _Continuous continuous,
    String sourceInstanceId,
    PlayerSeat controller,
  ) {
    if (filter.onlyIds case final ids?) {
      return ids.contains(card.instanceId);
    }
    if (filter.chosen ||
        filter.paid ||
        filter.namedAsPaid ||
        filter.excludedIds.contains(card.instanceId) ||
        !(filter.chosenIds?.contains(card.instanceId) ?? true)) {
      return false;
    }
    if (filter.inBattleWithSelf &&
        battle?.opposite(sourceInstanceId) != card.instanceId) {
      return false;
    }
    if (filter.triggerCard ||
        filter.attacking && battle?.attackerInstanceId != card.instanceId ||
        filter.attacked && battle?.targetInstanceId != card.instanceId) {
      return false;
    }
    final isSource = card.instanceId == sourceInstanceId;
    if (filter.excludeSelf && isSource || filter.onlySelf && !isSource) {
      return false;
    }
    if (filter.mustBeRested && !card.rested ||
        filter.mustBeActive && card.rested ||
        card.attachedEnergy < filter.minAttachedEnergy) {
      return false;
    }
    final def = catalog.require(card.cardId);
    final asksForAttribute =
        filter.requiredAttribute != null || filter.withoutAttribute != null;
    if (!def.fits(
      filter,
      moreAttributes: {
        if (asksForAttribute)
          for (final mod in keywordModifiers)
            if (_reaches(mod.targetInstanceId, card)) ?mod.attribute,
      },
    )) {
      return false;
    }
    if (filter.costIsAttachedEnergy &&
        (def.type == .leader ||
            _cost(card, catalog, continuous) != card.attachedEnergy)) {
      return false;
    }
    final power = _basePower(card, catalog, continuous);
    if (filter.minBasePower != null &&
            (power == null || power < filter.minBasePower!) ||
        filter.maxBasePower != null &&
            (power == null || power > filter.maxBasePower!)) {
      return false;
    }
    if (filter.requiredKeyword case final keyword?
        when !_hasWhereItIs(card, keyword, catalog, continuous)) {
      return false;
    }
    if (filter.withoutKeyword case final keyword?
        when _hasWhereItIs(card, keyword, catalog, continuous)) {
      return false;
    }
    if (filter.anyOf.isNotEmpty &&
        !filter.anyOf.any(
          (one) => _matches(
            owner,
            card,
            one,
            catalog,
            continuous,
            sourceInstanceId,
            controller,
          ),
        )) {
      return false;
    }
    if (filter.maxCostOf case final number?
        when def.type == .leader ||
            _cost(card, catalog, continuous) >
                _countOf(
                  controller,
                  number.of,
                  number.owner,
                  catalog,
                  continuous,
                )) {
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

  /// The card [id], if it is not hidden. An ability can go on after its card
  /// has gone somewhere else to pay for it.
  CardInstance? _anywhere(String id) {
    for (final seat in PlayerSeat.values) {
      final board = boardOf(seat);
      for (final zone in const [
        TargetZone.field,
        TargetZone.trash,
        TargetZone.hand,
        TargetZone.life,
        TargetZone.deckTop,
      ]) {
        for (final card in _pool(board, zone)) {
          if (card.instanceId == id) {
            return card;
          }
        }
      }
    }
    return null;
  }

  (PlayerSeat, CardInstance)? _inTrash(String id) {
    for (final seat in PlayerSeat.values) {
      for (final card in boardOf(seat).trash) {
        if (card.instanceId == id) {
          return (seat, card);
        }
      }
    }
    return null;
  }

  /// How many of [ids] there are, or how many with different names if [filter]
  /// asks for that.
  int _countApart(List<String> ids, TargetFilter filter, CardCatalog catalog) {
    if (!filter.differentNames) {
      return ids.length;
    }
    // One with several names could keep others from counting.
    int names(String id) => switch (findInPlay(id) ?? _inTrash(id)) {
      (_, final card) => catalog.require(card.cardId).names.length,
      null => 1,
    };
    final apart = <String>[];
    for (final id in [...ids]..sort((a, b) => names(a).compareTo(names(b)))) {
      if (fitTogether(filter, [...apart, id], catalog)) {
        apart.add(id);
      }
    }
    return apart.length;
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
      HandTrashedThisTurnCondition() => handsTrashed.contains(controller),
      HappenedThisTurnCondition(
        :final what,
        :final owner,
        :final minBaseCost,
      ) =>
        remembered.any(
          (m) =>
              m.what == what &&
              (what == .battledCharacter
                  ? m.cardId == sourceInstanceId
                  : m.cost >= minBaseCost &&
                        (owner == .any ||
                            (m.seat == controller) == (owner == .self))),
        ),
      PlayedThisTurnCondition() =>
        findInPlay(sourceInstanceId)?.$2.turnPlayed == turnNumber,
      TurnCondition(:final min, :final max) => _within(turnNumber, min, max),
      CountCondition(:final of, :final owner, :final min, :final max) =>
        _within(_countOf(controller, of, owner, catalog, continuous), min, max),
      CompareCountCondition(
        :final of,
        :final minDifference,
        :final maxDifference,
      ) =>
        _within(
          _count(controller, of, catalog, continuous) -
              _count(controller.opponent, of, catalog, continuous),
          minDifference,
          maxDifference,
        ),
      MatchingCardsCondition(:final filter, :final min, :final max) => _within(
        _countApart(
          _find(controller, filter, catalog, continuous, sourceInstanceId),
          filter,
          catalog,
        ),
        min,
        max,
      ),
      OnlyMatchingCondition(:final filter, :final all) => switch (_find(
        controller,
        all,
        catalog,
        continuous,
        sourceInstanceId,
      ).length) {
        0 => false,
        final count =>
          count ==
              _find(
                controller,
                filter,
                catalog,
                continuous,
                sourceInstanceId,
              ).length,
      },
      AnyOfCondition(:final conditions) => conditions.any(
        (c) => _allMet(controller, [c], catalog, continuous, sourceInstanceId),
      ),
    },
  );

  static bool _silences(EffectStep effect) =>
      effect is GrantKeywordEffect && effect.keyword == .silenced;

  static bool _within(int value, int? min, int? max) =>
      value >= (min ?? value) && value <= (max ?? value);

  int _countOf(
    PlayerSeat controller,
    Countable of,
    TargetOwner owner,
    CardCatalog catalog,
    _Continuous continuous,
  ) => [
    if (owner != .opponent) controller,
    if (owner != .self) controller.opponent,
  ].fold(0, (sum, seat) => sum + _count(seat, of, catalog, continuous));

  int _count(
    PlayerSeat seat,
    Countable of,
    CardCatalog catalog,
    _Continuous continuous,
  ) {
    final board = boardOf(seat);
    return switch (of) {
      .life => board.lifeCount,
      .faceUpLife => board.lifeFaceUp.where((up) => up).length,
      .restedCards =>
        cardsInPlay(seat).where((card) => card.rested).length +
            board.restedEnergy,
      .hand => board.handCount,
      .deck => board.deckCount,
      .trash => board.trash.length,
      .characters => board.characters.length,
      .lifeAndHand => board.lifeCount + board.handCount,
      .characterCost => board.characters.fold(
        0,
        (sum, card) => sum + _cost(card, catalog, continuous),
      ),
      .energy =>
        board.activeEnergy +
            board.restedEnergy +
            _count(seat, .attachedEnergy, catalog, continuous),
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
  /// Their conditions and filters see power and keywords as they are without
  /// any continuous ability, so that no two can depend on each other. They do
  /// see costs that others change, because cards ask for a cost that only such
  /// an ability can reach. What changes costs in play sees no other change.
  _Continuous _continuous(CardCatalog catalog) {
    final notes = switch (this) {
      final GameState state => state.notes,
      _ => _notesOf[this] ??= StateNotes(),
    };
    if (notes.continuous case final _Continuous known
        when identical(known.catalog, catalog)) {
      return known;
    }
    if (!catalog.hasContinuousAbilities) {
      return _Continuous.none;
    }
    final result = _Continuous(catalog);
    // First who is silenced, because the abilities of those do not count. Then
    // the costs in play, which the others may ask for.
    var seen = _Continuous.none;
    for (final stage in _Stage.values) {
      for (final seat in PlayerSeat.values) {
        for (final card in cardsInPlay(seat)) {
          if (stage == .silencing || !_isGiven(card, .silenced, result)) {
            _addContinuous(result, seat, card, catalog, seen, stage);
          }
        }
        for (final card
            in stage == .others
                ? boardOf(seat).knownHand
                : const <CardInstance>[]) {
          _addContinuous(
            result,
            seat,
            card,
            catalog,
            seen,
            stage,
            inHand: true,
          );
        }
      }
      if (stage == .costs && result.cost.isNotEmpty) {
        seen = _Continuous(catalog)..cost.addAll(result.cost);
      }
    }
    notes.continuous = result;
    return result;
  }

  void _addContinuous(
    _Continuous result,
    PlayerSeat seat,
    CardInstance card,
    CardCatalog catalog,
    _Continuous seen,
    _Stage stage, {
    bool inHand = false,
  }) {
    final silencing = stage == .silencing;
    bool isNow(EffectStep effect) =>
        silencing ||
        inHand ||
        (effect is ModifyCostEffect) == (stage == .costs);
    for (final ability in catalog.require(card.cardId).abilities) {
      if (ability.trigger != .continuous ||
          silencing != ability.effects.any(_silences) ||
          silencing && _isGiven(card, .silenced, _Continuous.none) ||
          !ability.effects.any(isNow) ||
          card.attachedEnergy < ability.energyRequired ||
          !_allMet(seat, ability.conditions, catalog, seen, card.instanceId)) {
        continue;
      }
      for (final effect in ability.effects) {
        final target = switch (effect) {
          ModifyPowerEffect(:final target) ||
          SetBasePowerEffect(:final target) ||
          ModifyCostEffect(:final target) ||
          ModifyCounterEffect(:final target) ||
          GrantKeywordEffect(:final target) => target,
          _ => null,
        };
        if (target == null ||
            !isNow(effect) ||
            inHand && !(target.zone == .hand && target.onlySelf)) {
          continue;
        }
        final base = switch (effect) {
          SetBasePowerEffect() => _basePowerOf(
            seat,
            effect,
            catalog,
            seen,
            card.instanceId,
          ),
          _ => null,
        };
        final times = switch (effect) {
          ModifyPowerEffect(:final per?) || ModifyCostEffect(:final per?) =>
            _times(seat, per, catalog, seen, card.instanceId),
          _ => 1,
        };
        for (final id in _find(seat, target, catalog, seen, card.instanceId)) {
          switch (effect) {
            case ModifyPowerEffect(:final delta):
              result.power[id] = (result.power[id] ?? 0) + delta * times;
            case SetBasePowerEffect():
              if (base != null) {
                result.basePower[id] = max(result.basePower[id] ?? base, base);
              }
            case ModifyCostEffect(:final delta):
              result.cost[id] = (result.cost[id] ?? 0) + delta * times;
            case ModifyCounterEffect(:final delta, :final value):
              result.counter[id] = (result.counter[id] ?? 0) + delta;
              if (value != null) {
                result.baseCounter[id] = max(
                  result.baseCounter[id] ?? value,
                  value,
                );
              }
            case GrantKeywordEffect(:final keyword, :final against?):
              (result.against[id] ??= []).add((keyword, seat, against));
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
