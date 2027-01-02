part of '../game_engine.dart';

/// The abilities that something starts or replaces, and their order.
extension _Triggers on GameEngine {
  /// Why [ability] cannot trigger now, or `null` if it can.
  String? _whyNotTriggered(
    GameState state,
    PlayerSeat controller,
    CardInstance source,
    CardAbility ability,
  ) {
    if (ability.trigger != .onKO &&
        ability.trigger != .lifeTrigger &&
        ability.trigger != .onPlay &&
        source.attachedEnergy < ability.energyRequired) {
      return 'too little ${catalog.words.energy} is attached';
    }
    if (ability.oncePerTurn &&
        source.usedOncePerTurnAbilityIds.contains(ability.id)) {
      return 'it was used in this turn';
    }
    if (!state.conditionsMet(
      controller,
      ability.conditions,
      catalog,
      sourceInstanceId: source.instanceId,
    )) {
      return 'its conditions do not hold';
    }
    return _canPayCosts(state, controller, source, ability.costs)?.message;
  }

  /// Whether [ability] of [source] reacts to or replaces [event].
  bool _isAbout(
    CardAbility ability,
    PlayerSeat controller,
    CardInstance source,
    _Happening event,
  ) {
    if (event.whose != null && event.whose != controller ||
        event.count < ability.min ||
        (ability.trigger == .onCharacterLeft
            ? ability.toHand && !event.isInHand
            : ability.toHand != (event.toHandOf != null)) ||
        ability.from != null && ability.from != event.from) {
      return false;
    }
    if (ability.by.isNotEmpty &&
        !ability.by.any(
          (cause) => switch (cause) {
            .effect => event.effectOf != null,
            .ownEffect => event.effectOf == controller,
            .opponentEffect => event.effectOf == controller.opponent,
            .opponentCharacter =>
              event.characterOf == controller.opponent &&
                  event.effectOf == controller.opponent,
            .battle => event.inBattle,
            .ko => event.isKo,
          },
        )) {
      return false;
    }
    return switch (ability.watch) {
      final watch? when event.toHandOf != null => switch (watch.owner) {
        .self => event.toHandOf == controller,
        .opponent => event.toHandOf == controller.opponent,
        .any => true,
      },
      final watch? =>
        event.seen
            .findTargets(
              controller,
              watch,
              catalog,
              sourceInstanceId: source.instanceId,
            )
            .any(event.cards.contains),
      null =>
        event.whose != null ||
            ability.trigger == .onOpponentAttack ||
            event.cards.contains(source.instanceId),
    };
  }

  List<PendingTrigger> _collectCardTriggers(
    GameState state,
    PlayerSeat controller,
    CardInstance source,
    AbilityTrigger timing, [
    _Happening? event,
  ]) {
    final def = catalog.of(source);
    // Most cards have none, and nothing gave them one.
    if (!def.hasAbilityFor(timing) && state.keywordModifiers.isEmpty) {
      return const [];
    }
    final out = <PendingTrigger>[];
    final given = [
      for (final m in state.keywordModifiers)
        if (m.ability case final ability?
            when ability.trigger == timing &&
                m.targetInstanceId == source.instanceId)
          (ability, m.abilityCardId ?? source.cardId),
    ];
    // Most cards have none, and to ask who is silenced takes long.
    final hasOwn =
        def.hasAbilityFor(timing) &&
        !state.hasKeyword(source, .silenced, catalog);
    if (!hasOwn && given.isEmpty) {
      return out;
    }
    final isOff =
        timing == .onPlay && state.losesOnPlay(controller, def, catalog);
    final saves = timing.replaces ? event?.cards.single : null;
    for (final (printed, cardId) in [
      if (hasOwn)
        for (final ability in def.abilitiesFor(timing)) (ability, def.id),
      ...given,
    ]) {
      if (isOff) {
        _note(state, cardId, printed.id, 'an effect keeps it from happening');
        continue;
      }
      final ability = event == null ? printed : printed.about(event.cards);
      if (event == null
          ? ability.by.isEmpty
          : _isAbout(ability, controller, source, event)) {
        final why = _whyNotTriggered(state, controller, source, ability);
        if (why != null) {
          _note(state, cardId, ability.id, why);
          continue;
        }
        // Its other start is about the same event. A given one is another
        // ability, even with the same name.
        if (given.every((g) => !identical(g.$1, printed)) &&
            out.any((t) => t.abilityId == ability.id)) {
          continue;
        }
        out.add(
          PendingTrigger(
            controller: controller,
            sourceInstanceId: source.instanceId,
            sourceCardId: cardId,
            abilityId: ability.id,
            trigger: ability.trigger,
            effects: [
              for (final step in ability.effects)
                if (step case DrawCardsEffect(
                  :final count,
                  perTriggerCard: true,
                ))
                  DrawCardsEffect(count * (event?.count ?? 0))
                else
                  step,
            ],
            costs: ability.costs,
            conditions: ability.conditions,
            energyRequired: ability.energyRequired,
            oncePerTurn: ability.oncePerTurn,
            // A life trigger only gets here after its player said yes.
            optional: ability.optional && timing != .lifeTrigger,
            saves: saves,
          ),
        );
      }
    }
    return out;
  }

  List<PendingTrigger> _collectBoardTriggers(
    GameState state,
    PlayerSeat seat,
    AbilityTrigger timing, [
    _Happening? event,
  ]) {
    List<PendingTrigger>? found;
    for (final source in state.cardsInPlay(seat)) {
      final more = _collectCardTriggers(state, seat, source, timing, event);
      if (more.isNotEmpty) {
        (found ??= []).addAll(more);
      }
    }
    return found ?? const [];
  }

  /// Queues the abilities in play that react to [event] with [timing].
  GameState _react(GameState state, AbilityTrigger timing, _Happening event) =>
      state.isGameOver || !catalog.triggersInUse.contains(timing)
      ? state
      : _enqueueTriggers(state, [
          for (final seat in [state.activePlayer, state.activePlayer.opponent])
            ..._collectBoardTriggers(state, seat, timing, event),
        ]);

  GameState _reactToPlay(
    GameState state,
    PlayerSeat controller,
    CardInstance card, {
    required TargetZone from,
    PlayerSeat? effectOf,
    PlayerSeat? characterOf,
  }) {
    // What was put off before it left was about the card that it was then.
    List<PendingTrigger> detached(List<PendingTrigger> triggers) => [
      for (final t in triggers)
        if (t.delayed) t.withoutCard(card.instanceId) else t,
    ];
    var next = state.copyWith(
      atEndOfTurn: detached(state.atEndOfTurn),
      atOpponentsMain: detached(state.atOpponentsMain),
      battle: switch (state.battle) {
        final battle? when battle.atEnd.isNotEmpty => battle.copyWith(
          atEnd: detached(battle.atEnd),
        ),
        final battle => battle,
      },
      pendingTriggers: detached(state.pendingTriggers),
    );
    next = _enqueueTriggers(next, [
      for (final trigger in _collectCardTriggers(
        next,
        controller,
        card,
        .onPlay,
      ))
        // What reacts to an Event waits until the Event is done.
        if (catalog.of(card).type == .event) trigger.asNext else trigger,
    ]);
    return switch (catalog.of(card).type) {
      .character => _react(
        next,
        .onCharacterPlayed,
        _Happening(
          seen: next,
          cards: {card.instanceId},
          from: from,
          effectOf: effectOf,
          characterOf: characterOf,
        ),
      ),
      .event => _reactToEvent(next, controller, card),
      .stage || .leader => next,
    };
  }

  /// [state] in which a card can ask later if this happened to [card].
  GameState _remember(
    GameState state,
    TurnEvent what,
    PlayerSeat seat,
    CardInstance card,
  ) => !catalog.remembers.contains(what)
      ? state
      : state.copyWith(
          remembered: {
            ...state.remembered,
            (
              what: what,
              seat: seat,
              cardId: card.instanceId,
              cost: catalog.of(card).cost ?? 0,
            ),
          },
        );

  GameState _reactToEvent(
    GameState state,
    PlayerSeat controller,
    CardInstance card,
  ) => _react(
    _remember(state, .eventPlayed, controller, card),
    .onEventPlayed,
    _Happening(seen: state, cards: {card.instanceId}),
  );

  /// For the Characters that have left play between [before] and [after].
  GameState _reactToLeaving(
    GameState before,
    GameState after, {
    PlayerSeat? effectOf,
  }) => !catalog.triggersInUse.contains(AbilityTrigger.onCharacterLeft)
      ? after
      : [
          for (final seat in [
            before.activePlayer,
            before.activePlayer.opponent,
          ])
            for (final card in before.boardOf(seat).characters)
              if (after.findInPlay(card.instanceId) == null) card.instanceId,
        ].fold(
          after,
          (next, id) => _react(
            next,
            .onCharacterLeft,
            _Happening(
              seen: before,
              cards: {id},
              effectOf: effectOf,
              isInHand: PlayerSeat.values.any(
                (seat) => after
                    .boardOf(seat)
                    .hand
                    .any((card) => card.instanceId == id),
              ),
            ),
          ),
        );

  /// After the ability of a card has trashed those of [ids] that were in a hand.
  GameState _reactToHandTrashed(
    GameState before,
    GameState after,
    List<String> ids, {
    required String sourceInstanceId,
    required PlayerSeat effectOf,
  }) {
    var next = after;
    for (final seat in PlayerSeat.values) {
      final count = before
          .boardOf(seat)
          .hand
          .where((card) => ids.contains(card.instanceId))
          .length;
      if (count > 0) {
        if (catalog.remembersTrashedHands) {
          next = next.copyWith(handsTrashed: {...next.handsTrashed, seat});
        }
        next = _react(
          next,
          .onHandTrashed,
          _Happening(
            seen: after,
            cards: {sourceInstanceId},
            effectOf: effectOf,
            whose: seat,
            count: count,
          ),
        );
      }
    }
    return next;
  }

  PendingRemoval _removal(
    GameState state, {
    required PlayerSeat controller,
    required String sourceInstanceId,
    required String abilityId,
    required EffectStep effect,
    required List<String> targetIds,
    required List<EffectStep> remaining,
  }) => PendingRemoval(
    moved: state.moved,
    controller: controller,
    sourceInstanceId: sourceInstanceId,
    abilityId: abilityId,
    effect: effect,
    targetIds: targetIds,
    leaving: switch (effect) {
      // Nothing replaces what pays a cost.
      TargetedEffect(target: TargetFilter(onlyIds: _?)) => const {},
      KoTargetEffect() ||
      BounceToHandEffect() ||
      BottomDeckEffect() ||
      MoveCardsEffect() => {
        for (final id in targetIds)
          if (state.findInPlay(id) != null) id,
      },
      RestTargetEffect() => {
        for (final id in targetIds)
          if (state.findInPlay(id) case (_, final card)? when !card.rested) id,
      },
      _ => const {},
    },
    remainingEffects: remaining,
  );

  /// The damage that [effect] deals to [seat], or an attack without one.
  PendingRemoval _damage(
    GameState state,
    PlayerSeat seat, {
    required PlayerSeat controller,
    required String sourceInstanceId,
    required String abilityId,
    DealDamageEffect? effect,
    List<EffectStep> remaining = const [],
  }) {
    final leader = state.boardOf(seat).leader.instanceId;
    return PendingRemoval(
      moved: state.moved,
      controller: controller,
      sourceInstanceId: sourceInstanceId,
      abilityId: abilityId,
      effect: effect,
      targetIds: [leader],
      leaving: {leader},
      remainingEffects: remaining,
      isDamage: true,
    );
  }

  /// [state] with [removal] waiting, or `null` if nothing can replace it.
  GameState? _offerInstead(GameState state, PendingRemoval removal) {
    // What a replacement removes is part of what it replaces, so it does not
    // answer that again.
    final part = state.pendingRemovals.fold(
      removal,
      (part, whole) => part.offering(whole.offered),
    );
    return _replacementFor(state, part) == null
        ? null
        : state.copyWith(pendingRemovals: [...state.pendingRemovals, part]);
  }

  /// The next ability that can replace how a card leaves play, for all cards
  /// that it is about. Those of the card itself come first, then those of the
  /// turn player.
  PendingTrigger? _replacementFor(GameState state, PendingRemoval removal) {
    if (!catalog.triggersInUse.any(removal.replacements.contains)) {
      return null;
    }
    final savedBy = removal.isDamage
        ? null
        : removal.effect == null
        ? CardKeyword.battleProof
        : removal.isKo
        ? CardKeyword.steadfast
        : null;

    /// What can replace that the card [id] leaves.
    List<PendingTrigger> replacing(String id) {
      final card = removal.leaving.contains(id)
          ? state.findInPlay(id)?.$2
          : null;
      if (card == null ||
          // It may have paid for another one.
          removal.effect is RestTargetEffect && card.rested ||
          _isSaved(state, card, savedBy)) {
        return const [];
      }
      final event = _Happening(
        seen: state,
        cards: {id},
        effectOf: removal.effect == null ? null : removal.controller,
        characterOf: removal.effect == null
            ? null
            : _characterBehind(
                state,
                removal.sourceInstanceId,
                removal.abilityId,
              ),
        whose: removal.isDamage ? state.findInPlay(id)?.$1 : null,
        inBattle: removal.effect == null,
        isKo: removal.isKo,
      );
      final all = [
        for (final seat in [state.activePlayer, state.activePlayer.opponent])
          for (final timing in removal.replacements)
            ..._collectBoardTriggers(state, seat, timing, event),
      ];
      return [
        for (final trigger in [
          ...all.where((t) => t.sourceInstanceId == id),
          ...all.where((t) => t.sourceInstanceId != id),
        ])
          if (!removal.offered.contains(_replacementKey(id, trigger))) trigger,
      ];
    }

    for (final (i, id) in removal.targetIds.indexed) {
      if (replacing(id).firstOrNull case final trigger?) {
        // Once is enough for all that leave together.
        return trigger.savingToo([
          for (final other in removal.targetIds.skip(i + 1))
            if (replacing(other).any(trigger.doesTheSameAs)) other,
        ]);
      }
    }
    return null;
  }

  String _replacementKey(String saved, PendingTrigger trigger) =>
      PendingRemoval.keyOf(saved, trigger.sourceInstanceId, trigger.abilityId);

  /// Offers the next replacement for the removal that comes first, or removes
  /// the cards if there is none left.
  GameState _resolveRemoval(GameState state) {
    final removal = state.pendingRemovals.last;
    final others = state.pendingRemovals.sublist(
      0,
      state.pendingRemovals.length - 1,
    );
    if (_replacementFor(state, removal) case final trigger?) {
      return _resolveTrigger(
        state.copyWith(
          pendingRemovals: [
            ...others,
            removal.offering([
              for (final id in trigger.allSaved) _replacementKey(id, trigger),
            ]),
          ],
        ),
        trigger,
        ask: trigger.optional,
      );
    }
    final ids = [
      for (final id in removal.targetIds)
        // It may have paid for another one.
        if (!removal.leaving.contains(id) || state.findInPlay(id) != null) id,
    ];
    final next = state.copyWith(pendingRemovals: others, moved: removal.moved);
    if (removal.isDamage) {
      return switch (removal.effect) {
        final DealDamageEffect damage => _executeEffectQueue(
          next,
          controller: removal.controller,
          sourceInstanceId: removal.sourceInstanceId,
          abilityId: removal.abilityId,
          effects: [
            if (ids.isNotEmpty) damage.certain(),
            ...removal.remainingEffects,
          ],
        ),
        _ => ids.isEmpty ? next : _hitLeader(next),
      };
    }
    if (removal.effect case final effect?) {
      return _executeEffectQueue(
        _applyTargetedEffect(
          next,
          controller: removal.controller,
          sourceInstanceId: removal.sourceInstanceId,
          abilityId: removal.abilityId,
          effect: effect,
          targetIds: ids,
        ),
        controller: removal.controller,
        sourceInstanceId: removal.sourceInstanceId,
        abilityId: removal.abilityId,
        effects: removal.remainingEffects,
      );
    }
    return _koInBattle(next, ids);
  }

  int _boardPosition(GameState state, PlayerSeat seat, String instanceId) {
    final board = state.boardOf(seat);
    if (board.leader.instanceId == instanceId) {
      return 0;
    }
    final charIdx = board.characters.indexWhere(
      (c) => c.instanceId == instanceId,
    );
    if (charIdx != -1) {
      return charIdx + 1;
    }
    if (board.stage?.instanceId == instanceId) {
      return 100;
    }
    return 999;
  }

  GameState _enqueueTriggers(GameState state, List<PendingTrigger> triggers) =>
      triggers.isEmpty
      ? state
      : state.copyWith(
          pendingTriggers: [...state.pendingTriggers, ...triggers],
        );

  /// Those that wait at the same time for one player come in the order that this
  /// player likes, if it can make a difference.
  GameState _resolveNextTrigger(GameState state) {
    final waiting = state.pendingTriggers;
    final first = waiting.first;
    final together = first.isNext
        ? const <PendingTrigger>[]
        : [
            for (final t in waiting.takeWhile(
              (t) => t.controller == first.controller && !t.isNext,
            ))
              if (_whySkipped(state, t) == null) t,
          ];
    if (_orderMatters(together)) {
      return state.copyWith(
        pendingTriggers: [
          for (final t in waiting)
            if (!identical(t, together.first)) t,
        ],
        pendingPrompt: ConfirmAbilityPrompt(
          together.first,
          others: List.unmodifiable(together.skip(1)),
        ),
      );
    }
    // Another one may still make those possible that are not.
    final next = together.firstOrNull ?? first;
    return _resolveTrigger(
      state.copyWith(
        pendingTriggers: [
          for (final t in waiting)
            if (!identical(t, next)) t,
        ],
      ),
      next,
      ask: next.optional,
    );
  }

  /// Whether a player has to be asked for the order of [triggers]. Not if they
  /// all are the same, or do nothing but to draw cards and to gain Energy.
  bool _orderMatters(List<PendingTrigger> triggers) {
    if (triggers.length < 2) {
      return false;
    }
    if (triggers.any((t) => t.optional)) {
      return true;
    }
    final first = triggers.first;
    if (triggers.every(
      (t) =>
          t.sourceCardId == first.sourceCardId &&
          t.abilityId == first.abilityId,
    )) {
      return false;
    }
    // Active or rested matters if only one is left.
    final gained = <bool>{};
    return !triggers.every(
      (t) =>
          t.costs.isEmpty &&
          t.conditions.isEmpty &&
          t.effects.every(
            (step) => switch (step) {
              DrawCardsEffect(:final upTo, :final upToHand, :final per) =>
                !upTo && upToHand == null && per == null,
              AddEnergyEffect(:final active, :final upTo) =>
                !upTo && (gained..add(active)).length == 1,
              _ => false,
            },
          ),
    );
  }

  /// Why nothing would come of [trigger] now, or `null` if something would.
  String? _whySkipped(GameState state, PendingTrigger trigger) {
    final inPlay = state.findInPlay(trigger.sourceInstanceId);
    final requiresInPlay =
        !trigger.delayed &&
        trigger.trigger != .onKO &&
        trigger.trigger != .lifeTrigger &&
        trigger.trigger != .counter &&
        trigger.trigger != .onPlay;
    if (requiresInPlay && inPlay == null) {
      return 'it has left play';
    }
    final source = inPlay?.$2 ?? _sourceOutOfPlay(trigger);
    if (requiresInPlay && source.attachedEnergy < trigger.energyRequired) {
      return 'too little ${catalog.words.energy} is attached';
    }
    if (inPlay != null &&
        !trigger.delayed &&
        // Another card gave it.
        trigger.sourceCardId == source.cardId &&
        state.hasKeyword(source, .silenced, catalog)) {
      return 'it is silenced';
    }
    if (trigger.oncePerTurn &&
        source.usedOncePerTurnAbilityIds.contains(trigger.abilityId)) {
      return 'it was used in this turn';
    }
    if (!state.conditionsMet(
      trigger.controller,
      trigger.conditions,
      catalog,
      sourceInstanceId: source.instanceId,
    )) {
      return 'its conditions no longer hold';
    }
    return _canPayCosts(state, trigger.controller, source, trigger.costs) !=
            null
        ? 'its cost can no longer be paid'
        : null;
  }

  CardInstance _sourceOutOfPlay(PendingTrigger trigger) => CardInstance(
    instanceId: trigger.sourceInstanceId,
    cardId: trigger.sourceCardId,
  );

  GameState _resolveTrigger(
    GameState state,
    PendingTrigger trigger, {
    bool ask = false,
  }) {
    var next = state;
    if (_whySkipped(next, trigger) case final why?) {
      _note(next, trigger.sourceCardId, trigger.abilityId, why);
      return next;
    }
    final inPlay = next.findInPlay(trigger.sourceInstanceId);
    final source = inPlay?.$2 ?? _sourceOutOfPlay(trigger);
    if (ask) {
      return next.copyWith(pendingPrompt: ConfirmAbilityPrompt(trigger));
    }
    if (trigger.saves != null) {
      final waiting = next.pendingRemovals;
      next = next.copyWith(
        pendingRemovals: [
          ...waiting.take(waiting.length - 1),
          waiting.last.sparing(trigger.allSaved),
        ],
      );
    }
    if (trigger.oncePerTurn && inPlay != null) {
      next = _updateInPlayCard(
        next,
        trigger.controller,
        source.instanceId,
        (c) => c.copyWith(
          usedOncePerTurnAbilityIds: {
            ...c.usedOncePerTurnAbilityIds,
            trigger.abilityId,
          },
        ),
      );
    }
    final chosen = _chosenCosts(
      next,
      trigger.controller,
      source,
      trigger.costs,
      effects: trigger.effects,
    );
    next = _payCosts(next, trigger.controller, source, trigger.costs);
    final isPublic =
        inPlay != null ||
        next.p1.trash.any((c) => c.instanceId == source.instanceId) ||
        next.p2.trash.any((c) => c.instanceId == source.instanceId);
    next = _appendLog(
      next,
      actor: trigger.controller,
      type: 'abilityTriggered',
      kind: 'ability',
      sourceInstanceId: isPublic ? source.instanceId : null,
      message: isPublic
          ? '${_abilityNameOf(trigger.trigger)} of ${catalog.require(trigger.sourceCardId).nameWithId} happened.'
          : '${trigger.controller.name.toUpperCase()} used an ability.',
      hidden: isPublic
          ? null
          : '${_abilityNameOf(trigger.trigger)} of '
                '${catalog.of(source).nameWithId} happened.',
      hiddenFor: trigger.controller,
      abilityId: isPublic ? trigger.abilityId : null,
    );
    return _executeEffectQueue(
      next,
      controller: trigger.controller,
      sourceInstanceId: trigger.sourceInstanceId,
      abilityId: trigger.abilityId,
      effects: [...chosen, ...trigger.effects],
    );
  }
}
