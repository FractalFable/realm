part of '../card_catalog.dart';

/// What an ability may not be, because the engine would play it wrong.
abstract final class _AbilityChecks {
  /// Refuses abilities that the engine could only play wrong.
  static void check(String cardId, CardType type, List<CardAbility> abilities) {
    final ids = <String>{};
    for (final ability in CardDefinition._eachStart(abilities)) {
      Never refuse(String problem) => throw ArgumentError.value(
        ability.id,
        'abilities',
        'Ability "${ability.id}" of card "$cardId" $problem',
      );
      if (ability.id == CardAbility.idOfRules) {
        refuse('needs another id, because that one stands for the rules.');
      }
      if (abilities.contains(ability) && !ids.add(ability.id)) {
        refuse('has the same id as another one of that card.');
      }
      for (final condition in CardDefinition._flatten([
        ...ability.conditions,
        for (final effect in CardDefinition.allSteps(ability.effects))
          if (effect is ConditionalEffect) ...effect.conditions,
      ])) {
        switch (condition) {
          case MatchingCardsCondition(:final filter) ||
                  OnlyMatchingCondition(:final filter)
              when filter.zones.any(
                (z) => z == .hand || z == .life || z == .deckTop,
              ):
            refuse('has a condition on cards that players cannot see.');
          case TurnCondition(min: null, max: null) ||
              CountCondition(min: null, max: null) ||
              CompareCountCondition(minDifference: null, maxDifference: null):
            refuse('has a condition without a limit.');
          case HappenedThisTurnCondition(
                what: .battledCharacter,
                :final owner,
                :final minBaseCost,
              )
              when type == .event ||
                  type == .stage ||
                  owner != .self ||
                  minBaseCost != 0:
            refuse('asks who the card itself has battled, and nothing else.');
          case HappenedThisTurnCondition(what: .lifeLost, minBaseCost: > 0):
            refuse('asks what a lost Life card costs, which nobody is told.');
          case AnyOfCondition(conditions: []):
            refuse('has a choice of conditions without any.');
          case PlayedThisTurnCondition()
              when type == .event ||
                  type == .leader ||
                  ability.effects.any(
                    (e) => CardDefinition._reach(e)?.$2.zone == .hand,
                  ) ||
                  ability.trigger == .onKO ||
                  ability.trigger == .counter ||
                  ability.trigger == .lifeTrigger:
            refuse('asks when the card was played, but it is not in play.');
          default:
            break;
        }
      }
      if ((type == .leader || type == .event) &&
          ability.costs.any((cost) => cost is TrashSelfCost)) {
        refuse('cannot be paid by trashing this card.');
      }
      if (bindingProblem(ability.toJson()) ??
              togetherProblem(ability.toJson()) ??
              _reactionProblem(type, ability)
          case final problem?) {
        refuse(problem);
      }
      if (ability.costs.any(
            (c) => switch (c) {
              RestEnergyCost(:final orMore) => orMore,
              CardsCost(:final orEnergy, :final orMore) => orEnergy && orMore,
              _ => false,
            },
          ) &&
          ability.costs.any(
            (c) => switch (c) {
              ReturnEnergyCost() || AttachEnergyCost() => true,
              RestEnergyCost(:final orMore) => !orMore,
              CardsCost(:final orEnergy) => orEnergy,
              _ => false,
            },
          )) {
        refuse('rests any number of Energy, and pays with Energy again.');
      }
      if (ability.costs.any(
        (c) =>
            c is CardsCost &&
            c.orMore &&
            (c.kind == .modifyPower ||
                c.target.zones.any((z) => z == .life || z == .deckTop)),
      )) {
        refuse('cannot have "orMore" with that cost.');
      }
      if (ability.costs.any(
        (c) => c is CardsCost && c.faceUp && !(c.to?.isLife ?? false),
      )) {
        refuse('can only have "faceUp" for cards that go to Life.');
      }
      if (ability.costs.any(
        (c) => switch (c) {
          RestEnergyCost(:final amount, orMore: true) => amount < 1,
          TrashFromHandCost(:final count, orMore: true) => count < 1,
          CardsCost(:final count, orMore: true) => count < 1,
          _ => false,
        },
      )) {
        refuse('cannot pay "orMore" than nothing.');
      }
      if (ability.costs.whereType<ReturnEnergyCost>().length > 1) {
        refuse('has two costs that return Energy.');
      }
      if (ability.costs.any(
        (c) => c is ReturnEnergyCost && c.orMore && c.activeOnly,
      )) {
        refuse('cannot have "orMore" together with "activeOnly".');
      }
      if (ability.costs.any((c) => c is ReturnEnergyCost && c.detaches) &&
          ability.costs.any(
            (c) =>
                c is TrashSelfCost ||
                c is CardsCost &&
                    c.kind != .restCards &&
                    c.kind != .modifyPower &&
                    c.target.zones.any((z) => z.isInPlay),
          )) {
        refuse('takes Energy from cards that could leave play to pay, too.');
      }
      if (ability.costs.any(
        (c) => c is ReturnEnergyCost && c.detaches && c.amount < 1,
      )) {
        refuse('takes no Energy from cards.');
      }
      final orEnergy = ability.costs.where((c) => c is CardsCost && c.orEnergy);
      if (orEnergy.length > 1 ||
          orEnergy.isNotEmpty &&
              ability.costs.any((c) => c is ReturnEnergyCost)) {
        refuse('has two costs that need the same Energy.');
      }
      if (ability.costs.any(
        (c) => c is CardsCost && c.orEnergy && c.kind != .restCards,
      )) {
        refuse('can only have "orEnergy" to rest cards.');
      }
      final attached = ability.costs.whereType<AttachEnergyCost>();
      if (attached.isNotEmpty) {
        final target = attached.first.step.target;
        if (target.owner == .any) {
          refuse('pays with Energy, so it needs one "owner".');
        }
        if (ability.costs.any((c) => c is RestSelfCost) &&
            [target, ...target.anyOf].any((f) => f.mustBeActive)) {
          refuse('attaches Energy to an active card, and rests itself to pay.');
        }
        if (ability.costs.any(
          (c) => switch (c) {
            AttachEnergyCost() => attached.length > 1,
            ReturnEnergyCost() => true,
            TrashSelfCost() => attached.first.step.from == .attachedEnergy,
            CardsCost(:final target) => target.zones.any((z) => z.isInPlay),
            _ => false,
          },
        )) {
          refuse(
            'attaches Energy as a cost, and has another cost that could '
            'take that Energy or the card away.',
          );
        }
        if (_effectProblem(abilities, ability, attached.single.step)
            case final problem?) {
          refuse(problem);
        }
      }
      if (ability.costs.any((c) => c is TurnLifeCost && c.orBottom) &&
          ability.costs.any(
            (c) => switch (c) {
              CardsCost(step: MoveCardsEffect(:final to)) => to.isLife,
              _ => false,
            },
          )) {
        refuse('turns a Life card to pay, and puts another one there.');
      }
      final paidFrom = <TargetZone>{};
      for (final cost in ability.costs) {
        final (step, zones) = switch (cost) {
          TrashFromHandCost() => (null, const {TargetZone.hand}),
          CardsCost(:final step) => (step, _placesOf(step.target)),
          TakeLifeCost() ||
          TrashLifeCost() ||
          TurnLifeCost() => (null, const {TargetZone.life}),
          _ => (null, const <TargetZone>{}),
        };
        for (final zone in zones) {
          // One choice could take the cards that the next one needs.
          if (!paidFrom.add(zone)) {
            refuse('has two costs that need cards from one place.');
          }
        }
        if (step != null) {
          if (_effectProblem(abilities, ability, step) case final problem?) {
            refuse(problem);
          }
          if (step.target.zones.contains(TargetZone.trash) &&
              !step.target.excludeSelf) {
            refuse('is paid from the trash, so it needs "excludeSelf".');
          }
          // Cards in play can be moved or rested for either player.
          if (step.target.owner != .self &&
              !((step is MoveCardsEffect ||
                      step is RestTargetEffect && !step.orEnergy) &&
                  _isInPlay(step.target))) {
            refuse("can only be paid with its player's own cards.");
          }
          if (step is ModifyPowerEffect &&
              (!_isInPlay(step.target) || step.duration == .continuous)) {
            refuse(
              'changes power as a cost, so the cards must be in play, and it '
              'needs an end.',
            );
          }
          if (step is RestTargetEffect &&
              (!step.target.mustBeActive || !_isInPlay(step.target))) {
            refuse(
              'rests cards as a cost, so they must be in play, and it needs '
              '"mustBeActive".',
            );
          }
        }
      }
      for (final cost in ability.costs) {
        if (cost case TrashFromHandCost(filter: final filter?)
            when filter.zone != .hand ||
                filter.orZone != null ||
                filter.owner != .self) {
          refuse("can only trash cards from its player's own hand.");
        }
      }
      for (final effect in CardDefinition.allSteps(ability.effects)) {
        if (_effectProblem(abilities, ability, effect) case final problem?) {
          refuse(problem);
        }
        if (effect case GrantKeywordEffect(ability: final given?)) {
          // It works as if it was printed on the Leader.
          check(cardId, .leader, [given]);
        }
      }
      if (ability.trigger == .continuous) {
        if (_continuousProblem(type, ability) case final problem?) {
          refuse('is continuous, so it $problem');
        }
      } else if (CardDefinition.allSteps(ability.effects).any(
        (e) =>
            CardDefinition._reach(e)?.$1 == .continuous || e is CardRuleEffect,
      )) {
        refuse('needs a duration for its effects.');
      }
    }
  }

  /// Triggers that one and the same event can have both.
  static const _overlapping = [
    {AbilityTrigger.onCharacterKo, AbilityTrigger.onCharacterLeft},
    {AbilityTrigger.onOpponentAttack, AbilityTrigger.onAttacked},
  ];

  static List<TargetZone> _partsOf(TargetZone zone) => switch (zone) {
    .leaderOrCharacter => const [.leader, .character],
    .field => const [.leader, .character, .field],
    _ => [zone],
  };

  /// Where the cards of [filter] can lie. Those in play have a place for each
  /// type; [TargetZone.field] stands for the stage.
  static Set<TargetZone> _placesOf(TargetFilter filter) => {
    for (final zone in filter.zones.expand(_partsOf))
      if (filter.cardTypes.isEmpty ||
          switch (zone) {
            .leader => filter.cardTypes.contains(CardType.leader),
            .character => filter.cardTypes.contains(CardType.character),
            .field => filter.cardTypes.contains(CardType.stage),
            _ => true,
          })
        zone,
  };

  static bool _isInPlay(TargetFilter target) =>
      target.zones.expand(_partsOf).every(_partsOf(TargetZone.field).contains);

  static bool _isPrintedOnly(TargetFilter filter) =>
      filter.zone == .deckTop &&
      filter.toJson().keys.every(
        const {
          'owner', 'zone', 'cardTypes', 'requiredTrait', 'requiredColor', //
          'anyTraits', 'names', 'excludedNames', 'requiredAttribute',
          'hasLifeTrigger', 'withoutEffect', 'traitContains', 'minBaseCost',
          'withoutCounter',
          'maxBaseCost', 'minBasePower', 'maxBasePower', 'multicolored',
          'anyOf',
        }.contains,
      ) &&
      filter.anyOf.every(_isPrintedOnly);

  static String? _effectProblem(
    List<CardAbility> abilities,
    CardAbility ability,
    EffectStep effect,
  ) {
    bool only(TargetFilter target, Set<TargetZone> zones) =>
        target.zones.every(zones.contains);
    return switch (effect) {
      TargetedEffect(:final minTargets, :final maxTargets)
          when minTargets < 0 || maxTargets < 1 || minTargets > maxTargets =>
        'has an effect with a wrong number of targets.',
      KoTargetEffect(:final target) ||
      KoAllEffect(:final target) ||
      BounceToHandEffect(:final target) ||
      BottomDeckEffect(:final target)
          when !only(target, const {.character, .leaderOrCharacter}) =>
        'can only do that to Characters; use moveCards for other cards.',
      ModifyPowerEffect(per: Per(:final every)) ||
      ModifyCostEffect(
        per: Per(:final every),
      ) when every < 1 => 'counts something "per" less than one.',
      ModifyPowerEffect(per: Per(:final filter?)) ||
      ModifyCostEffect(per: Per(:final filter?))
          when filter.zones.any(
            (z) => z == .hand || z == .life || z == .deckTop,
          ) =>
        'counts cards that players cannot see.',
      ModifyPowerEffect(isPerTarget: true, duration: .continuous) ||
      ModifyCostEffect(per: Per(known: .attachedToTarget)) ||
      DrawCardsEffect(per: Per(known: .attachedToTarget)) ||
      DrawThenTrashEffect(
        per: Per(known: .attachedToTarget),
      ) => 'can only use "attachedToTarget" to change power for a while.',
      ReturnEnergyEffect(downToOpponent: true, :final orMore) when orMore =>
        'cannot have "orMore" together with "downTo".',
      PutOffEffect(:final effects)
          when effects.isEmpty ||
              CardDefinition.allSteps(effects)
                  .any((e) => e is PutOffEffect || e is UseAbilityEffect) =>
        'cannot put that off.',
      PutOffEffect(at: .atEndOfBattle)
          when !CardDefinition._eachStart([ability]).every(
            (a) => const {
              AbilityTrigger.whenAttacking,
              AbilityTrigger.onOpponentAttack,
              AbilityTrigger.onAttacked,
              AbilityTrigger.onBlock,
              AbilityTrigger.onBattle,
              AbilityTrigger.counter,
            }.contains(a.trigger),
          ) =>
        'puts something off until the end of a battle that there is not.',
      OpponentDoesEffect(:final effects)
          when effects.isEmpty ||
              CardDefinition.allSteps(effects).any(
                (e) =>
                    e is PutOffEffect ||
                    e is OpponentDoesEffect ||
                    e is UseAbilityEffect ||
                    e is TargetedEffect && e.target.onlySelf,
              ) =>
        'lets the opponent do what only its own player can.',
      UseLifeTriggerEffect(:final target)
          when target.owner != .self || !only(target, const {.hand}) =>
        "can only use the life trigger of a card in its player's own hand.",
      SearchTopDeckEffect(orTrash: true, :final lookCount, :final play)
          when lookCount != null || !play =>
        'can only have "orTrash" to play cards of the whole deck.',
      SearchTopDeckEffect(:final filter, :final play)
          when filter.differentNames && !play =>
        'can only ask for different names of cards that it plays.',
      ReturnEnergyEffect(detaches: true) =>
        'can take Energy from cards only as a cost.',
      DealDamageEffect(isCertain: true) =>
        'has "isCertain", which only the engine sets.',
      AlsoNamedEffect(:final names) when names.isEmpty => 'has no names.',
      GuessTopDeckEffect(:final owner, :final effects, :final cost)
          when owner == .any || effects.isEmpty || cost != null =>
        'needs one "owner" and "effects". Only the engine sets the "cost".',
      ModifyCounterEffect(delta: 0, value: null) =>
        'needs a "delta" or a "value" for the Counter.',
      ModifyCounterEffect(:final target)
          when target.zone != .hand || ability.trigger != .continuous =>
        'changes a Counter, so it is "continuous", and the "target" is in the '
            'hand.',
      PayOrMoreEffect() ||
      RestEnergyCardsEffect(orMore: true) => 'has a part of the engine.',
      CountedEffect(upTo: true, :final count) when count < 1 =>
        'has "upTo", so it needs a "count" of one or more.',
      DrawCardsEffect(
        upTo: true,
        :final per,
        :final upToHand,
        :final perTriggerCard,
      )
          when per != null || upToHand != null || perTriggerCard =>
        'cannot have "upTo" together with "per", "upToHand", or '
            '"perTriggerCard".',
      AttachEnergyEffect(upTo: true, minTargets: > 0) =>
        'cannot have "minTargets" together with "upTo", which allows none.',
      WithTargetEffect(:final target, :final effects)
          when effects.isEmpty ||
              target.zones.any(
                (z) => z == .hand || z == .life || z == .deckTop,
              ) =>
        'needs "effects", and cards that both players see.',
      SearchTopDeckEffect(lookCount: null, :final rest)
          when rest != .deckBottom =>
        'shuffles the rest into the deck, so it cannot have "rest".',
      FaceUpLifeEffect(:final to)
          when !const {
            CardDestination.trash,
            CardDestination.deckTop,
            CardDestination.deckBottom,
          }.contains(to) =>
        'can only put these Life cards in the trash or the deck.',
      EnergyDeckEffect(:final size) when size < 1 =>
        'needs one or more Energy cards.',
      DeckLimitEffect(:final filter) when !_isPrintedOnly(filter) =>
        'can only look at what is printed on the cards of a deck.',
      GrantKeywordEffect(:final attribute, :final keyword, :final duration)
          when (attribute != null) != (keyword == .moreAttributes) ||
              attribute != null && duration == .continuous =>
        'needs "attribute" for "moreAttributes", for a while, and for no other '
            'keyword.',
      GrantKeywordEffect(:final keyword, :final target)
          when keyword.isOfLeader && !only(target, const {.leader}) =>
        'gives a keyword that only a Leader can have.',
      GrantKeywordEffect(:final keyword, :final target)
          when keyword == .notPlayedByEffects &&
              !(only(target, const {.hand}) && target.onlySelf) =>
        'can only keep itself from being played by effects, in hand.',
      GrantKeywordEffect(:final keyword, :final count, :final duration)
          when keyword.isCounted != (count != null) ||
              count != null && (count < 1 || duration == .continuous) =>
        'needs a "count" for this keyword, for a while, or cannot have one.',
      GrantKeywordEffect(:final keyword, :final ability, :final duration)
          when (keyword == .givenAbility) != (ability != null) ||
              ability != null &&
                  (duration == .continuous ||
                      ability.trigger != .insteadOfKo) =>
        'needs an "ability" for "givenAbility", for a while. It can only be '
            'about what happens instead of a K.O.',
      GrantKeywordEffect(orEnergy: true, :final keyword, :final target)
          when keyword != .staysRested ||
              target.owner == .any ||
              effect.allTargets ||
              effect.duration == .continuous =>
        'can only have "orEnergy" with "staysRested", for one owner, and '
            'without "allTargets".',
      GrantKeywordEffect(keyword: .cheaperNextPlay, :final against)
          when effect.target.owner != .self ||
              against == null ||
              against.cardTypes.contains(CardType.event) ||
              !only(against, const {.hand}) ||
              against.owner != .self ||
              against.onlySelf =>
        'needs its own Leader, and to say "against" which cards in hand are '
            'cheaper. Events are not played in this way.',
      GrantKeywordEffect(keyword: .cheaperNextPlay) => null,
      GrantKeywordEffect(against: _?, :final keyword)
          when !const {
            CardKeyword.battleProof,
            CardKeyword.koProof,
            CardKeyword.cannotAttack,
          }.contains(keyword) =>
        'can only have "against" with "battleProof", "koProof", or '
            '"cannotAttack".',
      GrantKeywordEffect(:final against?)
          when !only(against, const {
                .leader,
                .character,
                .leaderOrCharacter,
              }) ||
              against.cardTypes.contains(CardType.event) ||
              against.cardTypes.contains(CardType.stage) =>
        'is "against" cards that are not a Leader or a Character.',
      ForbidEffect(duration: .continuous) =>
        'forbids something without an end.',
      ForbidEffect(what: .play, :final filter?)
          when !only(filter, const {.hand}) || filter.onlySelf =>
        'forbids to play cards, so its "filter" needs the zone "hand".',
      ForbidEffect(what: .block, :final filter?)
          when !only(filter, const {.character}) || filter.onlySelf =>
        'forbids to block, so its "filter" needs the zone "character".',
      RestTargetEffect(:final target, orEnergy: true)
          when target.owner == .any || effect.allTargets =>
        'has "orEnergy", so it needs one owner, and no "allTargets".',
      RestEnergyCardsEffect(owner: .any) || ReturnEnergyEffect(owner: .any) =>
        'does something to Energy, so it needs one owner.',
      TrashDownToEffect(:final count, :final owner)
          when count < 0 || owner == .any =>
        'needs one owner, and how many cards are left.',
      ReturnEnergyEffect(orMore: true, activeOnly: true) =>
        'cannot have "orMore" together with "activeOnly".',
      DrawCardsEffect(owner: .any) ||
      AddEnergyEffect(owner: .any) => 'needs one owner.',
      DrawCardsEffect(
        :final upToHand,
        :final perTriggerCard,
        :final owner,
        :final per,
      )
          when (upToHand != null || perTriggerCard) &&
              (owner != .self || per != null) =>
        'cannot have "owner" or "per" together with "upToHand" or '
            '"perTriggerCard".',
      DrawCardsEffect(per: Per(:final every)) ||
      DrawThenTrashEffect(
        per: Per(:final every),
      ) when every < 1 => 'counts something "per" less than one.',
      DrawCardsEffect(per: Per(:final filter?)) ||
      DrawThenTrashEffect(per: Per(:final filter?))
          when filter.zones.any(
            (z) => z == .hand || z == .life || z == .deckTop,
          ) =>
        'counts cards that players cannot see.',
      ModifyPowerEffect(value: _?, :final duration) ||
      ModifyCostEffect(value: _?, :final duration)
          when duration == .continuous =>
        'sets a number at one moment, so it cannot be "continuous".',
      MoveCardsEffect(to: .deckShuffled) when effect.fromPile =>
        'cannot shuffle the cards of a pile into the deck.',
      DrawCardsEffect(:final upToHand?, :final perTriggerCard)
          when perTriggerCard || upToHand < 1 =>
        'can only draw up to one or more cards, and not for each card, too.',
      SetBasePowerEffect(:final sameAs?)
          when !_isInPlay(sameAs) ||
              sameAs.cardTypes.contains(CardType.stage) =>
        'takes the power of a card that has none.',
      RevealFromHandEffect(:final target)
          when target.owner != .self || !only(target, const {.hand}) =>
        "can only show cards from its player's own hand.",
      SearchTopDeckEffect(:final maxPicks, :final rest)
          when maxPicks < 1 ||
              !const {
                CardDestination.deckTop,
                CardDestination.deckBottom,
                CardDestination.trash,
                CardDestination.deckTopOrBottom,
              }.contains(rest) =>
        'searches in a way that is not possible.',
      SearchTopDeckEffect(:final to, :final faceUp)
          when to != .hand && to != .trash && to != .lifeTop ||
              faceUp && to != .lifeTop =>
        'can only take cards to the hand, to play, to the trash, or to '
            '"lifeTop", and only there "faceUp".',
      AttachRestedEnergyEffect(
        :final count,
        :final maxTargets,
        :final target,
        :final allTargets,
        :final upTo,
      )
          when count < 1 ||
              maxTargets < 1 ||
              !const {
                TargetZone.leader,
                TargetZone.character,
              }.containsAll(_placesOf(target)) ||
              (maxTargets > 1 || allTargets || upTo) && target.owner != .self =>
        "gives Energy to its player's own cards, one or more to each Leader or "
            'Character.',
      SearchTopDeckEffect(play: false, rested: true) =>
        'can only have "rested" for cards that come into play.',
      RevealTopDeckEffect(:final to?)
          when to.ends != null || to == .deckTop || to == .deckShuffled =>
        'cannot move a revealed card there.',
      ArrangeCardsEffect(atBottom: true) =>
        'has "atBottom", which only the engine sets.',
      ArrangeCardsEffect(
        life: false,
        :final owner,
        :final count,
        :final staysOnTop,
      )
          when owner == .any ||
              owner == .opponent && (count != 1 || !staysOnTop) =>
        "can only arrange its player's own deck, or look at the top card of "
            'the other one with "count" 1 and "to" "deckTop".',
      DealDamageEffect(:final owner, :final count)
          when owner == .any || count < 1 =>
        'needs one owner, and one or more damage.',
      RevealHandEffect(
        :final owner,
        :final count,
        :final filter,
        :final effects,
      )
          when owner == .any ||
              count != null && count < 1 ||
              (filter == null) != effects.isEmpty =>
        'needs one owner, and a "filter" together with "effects".',
      SwapBasePowerEffect(:final first, :final second, :final duration)
          when duration == .continuous ||
              !_isInPlay(first) ||
              !_isInPlay(second) =>
        'swaps the power of two cards in play, so it needs a duration.',
      ArrangeCardsEffect(firstToDeck: true, :final owner) when owner != .self =>
        "can only put one of its player's own Life cards on the deck.",
      ArrangeCardsEffect(:final count?) when count < 1 => 'arranges no cards.',
      AttachEnergyEffect(targetId: _?) ||
      AttachEnergyEffect(sourceId: _?) ||
      AttachEnergyEffect(isRest: true) =>
        'has "targetId", "sourceId", or "isRest", which only the engine sets.',
      MoveCardsEffect(fromBottom: true) || TurnLifeEffect(fromBottom: true) =>
        'has "fromBottom", which only the engine sets.',
      AttachEnergyEffect(
        :final target,
        :final count,
        :final from,
        :final owner,
        :final minTargets,
      )
          when count < 1 ||
              minTargets < 0 ||
              minTargets > 1 ||
              target.owner != owner ||
              !only(target, const {.leader, .character, .leaderOrCharacter}) ||
              !const {
                null,
                Countable.activeEnergy,
                Countable.restedEnergy,
                Countable.attachedEnergy,
              }.contains(from) =>
        'can only attach Energy to a Leader or Character of its player.',
      RedirectAttackEffect(:final target)
          when target.owner != .self ||
              !only(target, const {.leader, .character, .leaderOrCharacter}) =>
        "can only turn an attack to its player's own Leader or Characters.",
      ActivateEventEffect(:final target)
          when target.owner != .self || !only(target, const {.hand, .trash}) =>
        "can only use Events from its player's own hand or trash.",
      RevealTopDeckEffect(life: true, :final effects) when effects.isEmpty =>
        'shows a Life card, but has no "effects".',
      TurnLifeEffect(all: true, orBottom: true) =>
        'turns all Life cards, so it cannot have "orBottom".',
      MoveCardsEffect(
        byChance: true,
        :final target,
        :final to,
        :final allTargets,
      )
          when target.owner == .any ||
              target.toJson().length > 2 ||
              target.zone != .hand ||
              to.ends != null ||
              allTargets =>
        'can only take cards of one hand by chance, whatever they are, and '
            'put them in one place.',
      MoveCardsEffect(chosenId: _?) =>
        'has "chosenId", which only the engine sets.',
      MoveCardsEffect(:final faceUp, :final to) when faceUp && !to.isLife =>
        'can only have "faceUp" for cards that go to Life.',
      MoveCardsEffect(:final target, :final byOpponent)
          when byOpponent && target.owner != .opponent =>
        'lets the opponent choose among cards that are not theirs.',
      MoveCardsEffect(
        :final target,
        :final to,
        :final minTargets,
        :final maxTargets,
        :final byOpponent,
        :final allTargets,
      )
          when effect.fromPile =>
        target.owner == .any || target.toJson().length > 2
            ? 'takes the next cards of a pile, so its target can only be an '
                  '"owner" and a "zone".'
            : minTargets != 0 && minTargets != maxTargets
            ? 'takes the next cards of a pile, so "minTargets" is 0 or the same '
                  'as "maxTargets".'
            : byOpponent || allTargets || target.zone == .life && to.isLife
            ? 'cannot move the cards of a pile that way.'
            : null,
      MoveCardsEffect(orBottom: true) =>
        'can only have "orBottom" for the cards of a pile.',
      MoveCardsEffect(
        :final target,
        :final to,
        :final byOpponent,
        :final byChance,
        :final allTargets,
      )
          when !only(target, const {.hand, .trash, .character, .field}) ||
              target.zones.contains(TargetZone.hand) &&
                  target.owner != .self &&
                  !byOpponent &&
                  !byChance &&
                  // A whole hand needs no look at it, unless the player then
                  // puts its cards in order.
                  !(allTargets &&
                      target.toJson().length == 2 &&
                      to != .deckTopOrBottom) =>
        'cannot move cards from that zone.',
      ChooseOneEffect(:final options)
          when options.length < 2 ||
              {for (final option in options) option.label}.length <
                  options.length =>
        'needs two or more options with different labels.',
      MayDoEffect(:final effects) when effects.isEmpty =>
        'has nothing that its player may do.',
      MayDoEffect(:final effects, isStrict: true) when !_areApart(effects) =>
        'has "ifDone" or "otherwise", so the effects before it cannot need the '
            'same things.',
      MayDoEffect(:final effects, isStrict: true)
          when effects.any(
            (e) =>
                switch (e) {
                  TargetedEffect(:final minTargets) ||
                  AttachEnergyEffect(:final minTargets) => minTargets == 0,
                  _ => false,
                } ||
                e is CountedEffect && e.upTo,
          ) =>
        'has "ifDone" or "otherwise", so what comes before it needs '
            '"minTargets", and no "upTo".',
      MayDoEffect(:final effects, isStrict: true)
          when effects.any((e) => _needs(e).isEmpty) =>
        'has "ifDone" or "otherwise" after an effect that cannot tell if it is done.',
      TurnLifeEffect(:final count) when count < 1 => 'turns no Life cards.',
      PlayCardEffect(:final target, :final chosenId)
          when chosenId != null ||
              target.owner != .self ||
              !only(target, const {.hand, .trash}) &&
                  !(target.chosen &&
                      (only(target, const {.life}) ||
                          only(target, const {.deckTop}))) =>
        "can play cards only from its player's own hand or trash, or the one "
            'that "revealTopLife" or "revealTopDeck" shows.',
      UseAbilityEffect(:final trigger)
          when trigger == ability.trigger ||
              trigger == .continuous ||
              trigger == .lifeTrigger ||
              trigger.replaces ||
              trigger.needsWatch ||
              trigger.counts ||
              // The card has left play by then.
              (ability.trigger == .onKO || ability.trigger == .lifeTrigger) &&
                  trigger != .onPlay &&
                  trigger != .counter ||
              !CardDefinition._eachStart(abilities)
                  .any((a) => a.trigger == trigger) ||
              CardDefinition._eachStart(abilities).any(
                (a) =>
                    a.trigger == trigger &&
                    (CardDefinition.allSteps(a.effects)
                            .any((e) => e is UseAbilityEffect) ||
                        !a.oncePerTurn && _usesTrashedEvent(a)),
              ) =>
        'cannot use an ability with that trigger.',
      ConditionalEffect(:final conditions) when conditions.isEmpty =>
        'has a condition that is missing.',
      _ => null,
    };
  }

  /// What [effect] uses up or changes to be done in full: zones, or
  /// [Countable.energy]. Empty if nobody can tell that it is done.
  static Set<Object> _needs(EffectStep effect) => switch (effect) {
    RestTargetEffect(orEnergy: true, :final target) => {
      ...target.zones.expand(_partsOf),
      Countable.energy,
    },
    MoveCardsEffect(:final target, :final to) when to.isLife => {
      ...target.zones.expand(_partsOf),
      TargetZone.life,
    },
    // Its own effects may need anything.
    WithTargetEffect() => const {},
    SwapBasePowerEffect() => const {},
    TargetedEffect(:final target) => target.zones.expand(_partsOf).toSet(),
    // Nobody knows before how much that will be.
    DrawThenTrashEffect(per: _?) || DrawCardsEffect(per: _?) => const {},
    DrawThenTrashEffect() => const {TargetZone.hand, TargetZone.deckTop},
    ReturnEnergyEffect() || RestEnergyCardsEffect() => const {Countable.energy},
    AttachEnergyEffect(:final target) => {
      ...target.zones.expand(_partsOf),
      Countable.energy,
    },
    DrawCardsEffect() => const {TargetZone.deckTop},
    RecoverLifeFromDeckEffect() => const {TargetZone.deckTop, TargetZone.life},
    TurnLifeEffect() => const {TargetZone.life},
    DealDamageEffect() => const {TargetZone.life, TargetZone.hand},
    _ => const {},
  };

  /// Whether each of [effects] leaves alone what the others need.
  static bool _areApart(List<EffectStep> effects) {
    final needed = <Object>{};
    return effects.every((e) => _needs(e).every(needed.add));
  }

  static bool _usesTrashedEvent(CardAbility ability) =>
      CardDefinition.allSteps(ability.effects).any(
        (e) =>
            e is ActivateEventEffect &&
            e.target.zones.contains(TargetZone.trash),
      );

  static String? _reactionProblem(CardType type, CardAbility ability) {
    final trigger = ability.trigger;
    if (ability.orTrigger case final or?
        when or == trigger && ability.orBy.isEmpty ||
            !or.canBeOneOfTwo ||
            !trigger.canBeOneOfTwo ||
            _overlapping.any((o) => o.contains(or) && o.contains(trigger))) {
      return 'cannot have "orTrigger" with these two triggers.';
    }
    if (ability.orWatch != null && ability.orTrigger == null) {
      return 'has "orWatch" without "orTrigger".';
    }
    if (ability.orBy.isNotEmpty && ability.orTrigger == null) {
      return 'has "orBy" without "orTrigger".';
    }
    if (trigger == .onGameStart &&
        (type != .leader ||
            ability.optional ||
            ability.oncePerTurn ||
            ability.costs.isNotEmpty ||
            ability.conditions.isNotEmpty ||
            ability.energyRequired > 0 ||
            ability.effects.any(
              (e) =>
                  e is! SearchTopDeckEffect ||
                  !e.play ||
                  e.lookCount != null ||
                  e.ifNone.isNotEmpty,
            ))) {
      return 'can only put cards from the deck of a Leader into play then.';
    }
    // The Event is back in the trash at once, so what it sets off could use it
    // again without an end.
    if (_usesTrashedEvent(ability) &&
        (type == .event ||
            !ability.oncePerTurn &&
                (trigger != .onPlay || ability.orTrigger != null))) {
      return 'uses an Event from the trash, so it cannot be on an Event, and '
          'has to be "onPlay" or "oncePerTurn".';
    }
    if (type == .event &&
        trigger.index >= AbilityTrigger.onOpponentAttack.index) {
      return 'never happens, because an Event is not in play.';
    }
    if (trigger.needsWatch && ability.watch == null) {
      return 'has to say with "watch" which cards it is about.';
    }
    if (ability.watch case final watch?) {
      if (!trigger.canWatch) {
        return 'cannot have "watch" with that trigger.';
      }
      final seen = switch (trigger) {
        .onEventPlayed || .onLifeTriggerUsed => const {TargetZone.trash},
        .onLifeLost => const {TargetZone.life},
        // An Event with an effect is in the trash by then.
        .onHandTrashed => const {
          TargetZone.leader,
          TargetZone.character,
          TargetZone.field,
          TargetZone.trash,
        },
        .onCharacterKo ||
        .onCharacterLeft ||
        .onBlockerUsed ||
        .onCharacterPlayed => const {TargetZone.character, TargetZone.field},
        _ => const {TargetZone.leader, TargetZone.character, TargetZone.field},
      };
      if (!watch.zones.expand(_partsOf).any(seen.contains)) {
        return 'watches a zone in which that never happens.';
      }
      if (trigger == .onCharacterLeft && watch.onlySelf) {
        return 'cannot react to its own card once that has left play.';
      }
      if (trigger == .onLifeLost && watch.toJson().length > 2) {
        return 'can only watch whose Life it is, because the cards are hidden.';
      }
    }
    if (mentionsTriggerCard(ability.toJson()) &&
        (!trigger.canWatch ||
            trigger == .onLifeLost ||
            ability.watch != null &&
                mentionsTriggerCard(ability.watch!.toJson()))) {
      return 'has no "triggerCard" with that trigger.';
    }
    if (ability.by.isNotEmpty && !trigger.canAskCause) {
      return 'cannot have "by" with that trigger.';
    }
    if (ability.by.contains(AbilityCause.opponentCharacter) &&
        !trigger.replaces &&
        trigger != .onRested &&
        trigger != .onCharacterPlayed) {
      return 'cannot ask for a Character of the opponent with that trigger.';
    }
    if (ability.toHand &&
        trigger != .onLifeLost &&
        trigger != .onCharacterLeft) {
      return 'cannot have "to" with that trigger.';
    }
    if (ability.from != null && trigger != .onCharacterPlayed) {
      return 'cannot have "from" with that trigger.';
    }
    if (ability.min < 1 || ability.min > 1 && !trigger.counts) {
      return 'cannot have that "min".';
    }
    bool counted(EffectStep e) => e is DrawCardsEffect && e.perTriggerCard;
    if (CardDefinition.allSteps(ability.effects).any(counted) &&
        (!trigger.counts ||
            CardDefinition.allSteps(ability.effects).where(counted).length !=
                ability.effects.where(counted).length)) {
      return 'has nothing that "perTriggerCard" could count.';
    }
    return null;
  }

  static String? _continuousProblem(CardType type, CardAbility ability) {
    if (ability.costs.isNotEmpty || ability.oncePerTurn || ability.optional) {
      return 'cannot have costs or limits.';
    }
    for (final effect in ability.effects) {
      if (effect is CardRuleEffect) {
        final leaders = effect is! AlsoNamedEffect;
        if (effect is! AnyNumberInDeckEffect && leaders && type != .leader) {
          return 'is a rule that only a Leader can have.';
        }
        if (ability.conditions.isNotEmpty || ability.energyRequired > 0) {
          return 'is a rule of the card, so it cannot have conditions.';
        }
        continue;
      }
      final reach = CardDefinition._reach(effect);
      if (reach == null || reach.$1 != .continuous) {
        return 'can only change power or cost, give keywords, or change '
            'rules of the card, without a duration.';
      }
      final target = reach.$2;
      if (target.onlySelf && target.owner == .opponent) {
        return 'cannot mean itself among the cards of the opponent.';
      }
      if (target.zone == .hand) {
        final isKept =
            effect is GrantKeywordEffect &&
            effect.keyword == .notPlayedByEffects;
        if (effect is! ModifyCostEffect &&
                effect is! ModifyCounterEffect &&
                !isKept ||
            target.orZone != null) {
          return 'can change nothing in hand but the cost and the Counter.';
        }
        if (target.onlySelf
            ? type == .leader || ability.energyRequired > 0
            : type == .event || target.owner != .self) {
          return "can only change itself, or the cards in its player's hand "
              'while it is in play.';
        }
        continue;
      }
      final reachable = switch (target.zone) {
        .leader => !target.onlySelf || type == .leader,
        .character => !target.onlySelf || type == .character,
        .leaderOrCharacter => !target.onlySelf || type != .stage,
        .field => true,
        .hand || .trash || .life || .deckTop => false,
      };
      if (!reachable || target.orZone != null || type == .event) {
        return 'cannot reach these cards.';
      }
    }
    return null;
  }
}
