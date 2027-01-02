part of '../game_engine.dart';

/// What happens once a player has answered a question.
extension _Prompts on GameEngine {
  EngineResult<GameState> _applyPromptAction(
    GameState state,
    PlayerSeat actor,
    PendingPrompt prompt,
    GameAction action,
  ) {
    if (prompt.player != actor) {
      return const EngineErr(
        RuleError(
          code: .notYourTurn,
          message: 'Waiting on the other player to answer a prompt.',
        ),
      );
    }

    return switch ((prompt, action)) {
      (ChooseTurnOrderPrompt(), ChooseTurnOrderAction(:final goFirst)) =>
        EngineOk(
          _startWith(state, actor, first: goFirst ? actor : actor.opponent),
        ),
      (MulliganPrompt(), MulliganAction(:final keepHand)) => _resolveMulligan(
        state,
        actor,
        keepHand: keepHand,
      ),
      (
        LifeTriggerPrompt(:final lifeCard, :final effectOf),
        ResolveLifeTriggerAction(:final activateTrigger),
      ) =>
        _resolveLifeTrigger(
          state,
          actor,
          lifeCard,
          activateTrigger: activateTrigger,
          effectOf: effectOf,
        ),
      (
        final SelectTargetsPrompt p,
        SelectTargetsAction(:final targetInstanceIds),
      ) =>
        _resolveSelectTargets(state, actor, p, targetInstanceIds),
      (
        final ConfirmAbilityPrompt p,
        ConfirmAbilityAction(:final use, :final index, :final all),
      )
          when use
              ? !all &&
                    (index == null
                        ? p.canRefuse
                        : index >= 0 && index <= p.others.length)
              : index == null && (all ? p.canRefuseAny : p.canRefuse) =>
        EngineOk(_resolveConfirm(state, p, use ? index ?? 0 : null, all: all)),
      (
        ChooseOptionPrompt(:final spots?, :final targetId?, :final then),
        ChooseOptionAction(:final index, :final spot),
      )
          when index >= 0 &&
              index < spots.length &&
              (spot == null || spot == spots[index]) =>
        EngineOk(
          _goOn(
            _bumpSeq(state)
                .withBoard(
                  actor,
                  state.boardOf(actor).moved(targetId, spots[index]),
                )
                .copyWith(clearPrompt: true),
            then,
          ),
        ),
      (
        ChooseOptionPrompt(
          :final labels,
          :final controller,
          :final sourceInstanceId,
          :final abilityId,
          :final options,
          :final remainingEffects,
          :final targetId,
        ),
        ChooseOptionAction(:final index),
      )
          when index >= 0 && index < options.length =>
        EngineOk(
          _executeEffectQueue(
            _appendLog(
              _bumpSeq(state).copyWith(clearPrompt: true),
              actor: actor,
              type: 'optionChosen',
              kind: 'ability',
              // It can name a card that the other player does not see.
              message: '',
              hidden:
                  '${actor.name.toUpperCase()} chose "${labels[index]}"'
                  '${_forCard(state, targetId)}.',
              hiddenFor: actor,
            ),
            controller: controller,
            sourceInstanceId: sourceInstanceId,
            abilityId: abilityId,
            effects: [...options[index], ...remainingEffects],
          ),
        ),
      (final ArrangeCardsPrompt p, final ArrangeCardsAction arranged) =>
        _resolveArrange(state, p, arranged),
      (
        final SelectFromRevealedPrompt p,
        SelectRevealedCardAction(:final chosenInstanceId),
      ) =>
        _resolveSelectRevealed(state, actor, p, chosenInstanceId),
      (
        final SelectFromRevealedPrompt p,
        SelectRevealedCardsAction(:final chosenInstanceIds),
      ) =>
        _resolveSelectRevealed(
          state,
          actor,
          p,
          chosenInstanceIds.firstOrNull,
          followedBy: chosenInstanceIds.skip(1).toList(),
        ),
      _ => const EngineErr(
        RuleError(
          code: .promptRequired,
          message: 'You must resolve the active prompt first.',
        ),
      ),
    };
  }

  /// [state] after the rest of an effect that had to wait.
  GameState _goOn(GameState state, PendingTrigger? rest) => rest == null
      ? state
      : _executeEffectQueue(
          state,
          controller: rest.controller,
          sourceInstanceId: rest.sourceInstanceId,
          abilityId: rest.abilityId,
          effects: rest.effects,
        );

  /// Uses the ability [index] of [prompt], or none if it is `null`: then the
  /// player says no to the first one, or to [all] that are optional.
  GameState _resolveConfirm(
    GameState state,
    ConfirmAbilityPrompt prompt,
    int? index, {
    required bool all,
  }) {
    final next = _bumpSeq(state).copyWith(clearPrompt: true);
    final ConfirmAbilityPrompt(:trigger, :others) = prompt;
    if (index != null) {
      final used = index == 0 ? trigger : others[index - 1];
      return _resolveTrigger(
        index == 0
            ? next
            : next.copyWith(
                pendingTriggers: [
                  trigger,
                  for (final t in next.pendingTriggers)
                    if (!identical(t, used)) t,
                ],
              ),
        used,
      );
    }
    final refused = [
      if (prompt.canRefuse) trigger,
      if (all)
        for (final t in others)
          if (t.optional) t,
    ];
    return refused.fold(
      next.copyWith(
        pendingTriggers: [
          if (!prompt.canRefuse) trigger,
          for (final t in next.pendingTriggers)
            if (!refused.any((r) => identical(r, t))) t,
        ],
      ),
      _declined,
    );
  }

  GameState _startWith(
    GameState state,
    PlayerSeat decider, {
    required PlayerSeat first,
  }) {
    var next = _bumpSeq(state).copyWith(
      firstPlayer: first,
      activePlayer: first,
      phase: .mulligan,
      clearPrompt: true,
    );
    next = _appendLog(
      next,
      actor: decider,
      type: 'turnOrderChosen',
      kind: 'matchLifecycle',
      message: '${first.name.toUpperCase()} will go first.',
    );
    next = _react(
      next,
      .onGameStart,
      _Happening(
        seen: next,
        cards: {next.p1.leader.instanceId, next.p2.leader.instanceId},
      ),
    );
    return next.pendingTriggers.isEmpty ? _dealHands(next) : next;
  }

  GameState _dealHands(GameState state) {
    final first = state.firstPlayer;
    var next = _drawCards(
      state,
      first,
      _rules.openingHand,
      checkDeckOut: false,
    );
    next = _drawCards(
      next,
      first.opponent,
      _rules.openingHand + _rules.extraCardsForSecond,
      checkDeckOut: false,
    );
    return _rules.canMulligan
        ? next.copyWith(pendingPrompt: MulliganPrompt(player: first))
        : _dealLifeAndStart(next);
  }

  EngineResult<GameState> _resolveMulligan(
    GameState state,
    PlayerSeat actor, {
    required bool keepHand,
  }) {
    var next = _bumpSeq(state);
    if (!keepHand) {
      final board = next.boardOf(actor);
      final combined = [...board.deck, ...board.hand];
      final (shuffled, rng) = SeededRng(next.rngState).shuffle(combined);
      final newHand = shuffled.sublist(0, board.hand.length);
      final remainingDeck = shuffled.sublist(board.hand.length);
      next = next
          .withBoard(
            actor,
            board.withoutShown.copyWith(deck: remainingDeck, hand: newHand),
          )
          .copyWith(rngState: rng.state);
    }
    next = _appendLog(
      next,
      actor: actor,
      type: 'mulligan',
      kind: 'matchLifecycle',
      message:
          '${actor.name.toUpperCase()} ${keepHand ? 'kept the' : 'drew a new'} opening hand.',
      hidden: keepHand
          ? '${actor.name.toUpperCase()} kept the opening hand: '
                '${_namesOf(next.boardOf(actor).hand)}.'
          : '${actor.name.toUpperCase()} put back '
                '${_namesOf(state.boardOf(actor).hand)}, and drew '
                '${_namesOf(next.boardOf(actor).hand)}.',
      hiddenFor: actor,
      explained: {
        for (final card in next.boardOf(actor).hand) card.instanceId,
        for (final card in state.boardOf(actor).hand) card.instanceId,
      },
    );

    if (actor == next.firstPlayer) {
      return EngineOk(
        next.copyWith(pendingPrompt: MulliganPrompt(player: actor.opponent)),
      );
    }

    return EngineOk(_dealLifeAndStart(next.copyWith(clearPrompt: true)));
  }

  GameState _dealLifeAndStart(GameState state) {
    var next = _dealInitialLife(state, state.firstPlayer);
    next = _dealInitialLife(next, next.firstPlayer.opponent);
    return _startTurn(next, next.firstPlayer, turnNumber: 1);
  }

  String _nameOf(CardDestination to) => switch (to) {
    .hand => 'hand',
    .trash => catalog.words.trash,
    .deckTop || .deckBottom || .deckTopOrBottom || .deckShuffled => 'deck',
    .lifeTop || .lifeBottom || .lifeTopOrBottom => catalog.words.life,
  };

  EngineResult<GameState> _resolveLifeTrigger(
    GameState state,
    PlayerSeat defender,
    CardInstance lifeCard, {
    required bool activateTrigger,
    PlayerSeat? effectOf,
  }) {
    var next = _bumpSeq(state).copyWith(clearPrompt: true);
    final board = next.boardOf(defender);
    final def = catalog.of(lifeCard);

    if (!activateTrigger) {
      final to = _handFromLife(next, defender, lifeCard);
      next = next.withBoard(defender, _put(board, lifeCard, to));
      next = _appendLog(
        next,
        actor: defender,
        type: 'lifeAddedToHand',
        kind: 'life',
        message:
            '${defender.name.toUpperCase()} added the ${catalog.words.life} '
            'card to ${_nameOf(to)}.',
        hidden: to == .hand
            ? '${defender.name.toUpperCase()} added ${def.nameWithId} from '
                  '${catalog.words.life} to hand.'
            : null,
        hiddenFor: defender,
        explained: {if (to == .hand) lifeCard.instanceId},
      );
      return EngineOk(
        to == .hand
            ? _reactToLifeInHand(next, defender, effectOf: effectOf)
            : next,
      );
    }

    // Activate Trigger: trash the Life card and execute its lifeTrigger effects.
    next = next.withBoard(
      defender,
      board.copyWith(
        trash: [
          ...board.trash,
          ..._faceDown([lifeCard]),
        ],
      ),
    );
    next = _appendLog(
      next,
      actor: defender,
      type: 'lifeTriggerActivated',
      kind: 'ability',
      sourceInstanceId: lifeCard.instanceId,
      message:
          '${defender.name.toUpperCase()} used the '
          '[${catalog.words.trigger}] of ${def.nameWithId}.',
      revealed: [lifeCard],
      explained: {lifeCard.instanceId},
    );
    final triggers = _collectCardTriggers(
      next,
      defender,
      lifeCard,
      .lifeTrigger,
    );
    // It comes before what reacts to the damage.
    return EngineOk(
      _react(
        next.copyWith(
          pendingTriggers: [
            for (final trigger in triggers) trigger.asNext,
            ...next.pendingTriggers,
          ],
        ),
        .onLifeTriggerUsed,
        _Happening(seen: next, cards: {lifeCard.instanceId}),
      ),
    );
  }

  EngineResult<GameState> _resolveSelectTargets(
    GameState state,
    PlayerSeat actor,
    SelectTargetsPrompt prompt,
    List<String> chosenIds,
  ) {
    final unique = chosenIds.toSet();
    if (unique.length != chosenIds.length ||
        chosenIds.length < prompt.minTargets ||
        chosenIds.length > prompt.maxTargets ||
        !chosenIds.every(prompt.candidateInstanceIds.contains) ||
        switch (prompt.pendingEffect) {
          // This is about who makes room.
          PlayCardEffect(chosenId: _?) => false,
          TargetedEffect(:final target) => !state.fitTogether(
            target,
            chosenIds,
            catalog,
          ),
          _ => false,
        }) {
      return const EngineErr(
        RuleError(
          code: .invalidTarget,
          message: 'Selected targets do not match prompt constraints.',
        ),
      );
    }

    final effect = prompt.pendingEffect;
    final controller = prompt.controller;
    final toPlay = switch (effect) {
      PlayCardEffect(chosenId: null) => effect.eachOf(
        chosenIds,
        bind: (steps, ids) => _withChosen(state, steps, ids),
      ),
      WithTargetEffect(:final effects) => _withChosen(
        state,
        effects,
        chosenIds,
      ),
      PayOrMoreEffect(:final cost) => [cost.paidWith(chosenIds)],
      MoveCardsEffect(:final to) when to.ends != null =>
        _atOneEnd(state, effect, chosenIds) ?? effect.eachOf(chosenIds),
      SwapBasePowerEffect(firstId: null) => [
        for (final id in chosenIds) effect.from(id),
      ],
      AttachRestedEnergyEffect(upTo: true) => [
        for (final id in chosenIds) effect.to(id),
      ],
      AttachEnergyEffect(targetId: null) => [
        for (final id in chosenIds) effect.to(id),
      ],
      AttachEnergyEffect(:final targetId?) => [
        for (final id in chosenIds) effect.to(targetId, sourceId: id),
        // The player stops here.
        if (chosenIds.isEmpty) effect.to(targetId, count: 0),
      ],
      _ => const <EffectStep>[],
    };
    var next = _bumpSeq(state).copyWith(clearPrompt: true);
    if (toPlay.isEmpty && effect is! WithTargetEffect) {
      final waiting = _offerInstead(
        next,
        _removal(
          next,
          controller: controller,
          sourceInstanceId: prompt.sourceInstanceId,
          abilityId: prompt.abilityId,
          effect: effect,
          targetIds: chosenIds,
          remaining: prompt.remainingEffects,
        ),
      );
      if (waiting != null) {
        return EngineOk(waiting);
      }
      next = _applyTargetedEffect(
        next,
        controller: controller,
        sourceInstanceId: prompt.sourceInstanceId,
        abilityId: prompt.abilityId,
        effect: effect,
        targetIds: chosenIds,
      );
    }
    if (next.isGameOver) {
      return EngineOk(next);
    }
    next = _executeEffectQueue(
      next,
      controller: controller,
      sourceInstanceId: prompt.sourceInstanceId,
      abilityId: prompt.abilityId,
      effects: [
        ...toPlay,
        ...effect is PayOrMoreEffect
            ? _withPaid(state, prompt.remainingEffects, chosenIds)
            : prompt.remainingEffects,
      ],
    );
    return EngineOk(next);
  }

  EngineResult<GameState> _resolveArrange(
    GameState state,
    ArrangeCardsPrompt prompt,
    ArrangeCardsAction arranged,
  ) {
    final byId = {for (final card in prompt.cards) card.instanceId: card};
    final ids = [...arranged.top, ...arranged.bottom];
    if (ids.length != byId.length ||
        ids.toSet().length != ids.length ||
        !ids.every(byId.containsKey) ||
        !prompt.toBottom && arranged.bottom.isNotEmpty ||
        !state.splitsEnds &&
            arranged.top.isNotEmpty &&
            arranged.bottom.isNotEmpty) {
      return const EngineErr(
        RuleError(
          code: .invalidPromptResponse,
          message:
              'Every card needs one place, and all of them go to the same end.',
        ),
      );
    }
    EngineResult<GameState> done(GameState next) => EngineOk(
      _executeEffectQueue(
        next,
        controller: prompt.controller ?? prompt.player,
        sourceInstanceId: prompt.sourceInstanceId,
        abilityId: prompt.abilityId,
        effects: prompt.remainingEffects,
      ),
    );
    final board = state.boardOf(prompt.owner);
    final order = [for (final id in arranged.top) byId[id]!];
    if (prompt.atBottom) {
      final who = prompt.player.name.toUpperCase();
      return done(
        _appendLog(
          _bumpSeq(state)
              .copyWith(clearPrompt: true)
              .withBoard(
                prompt.owner,
                board.copyWith(
                  deck: [
                    ...board.deck.take(board.deck.length - order.length),
                    ...order,
                  ],
                ),
              ),
          actor: prompt.player,
          type: 'cardsArranged',
          kind: 'ability',
          message:
              '$who ordered the ${order.length} cards at the bottom of the '
              'deck.',
          hidden:
              '$who ordered the cards at the bottom of the deck. The last one '
              'is at the end: ${_namesOf(order)}.',
          hiddenFor: prompt.player,
        ),
      );
    }
    if (prompt.firstToDeck) {
      return done(_firstToDeck(state, prompt, order));
    }
    final pile = [
      ...order,
      ...(prompt.life ? board.life : board.deck).skip(prompt.cards.length),
      for (final id in arranged.bottom) byId[id]!,
    ];
    final next = _appendLog(
      _bumpSeq(state)
          .copyWith(clearPrompt: true)
          .withBoard(
            prompt.owner,
            prompt.life
                ? board.copyWith(life: pile)
                : board.copyWith(deck: pile),
          ),
      actor: prompt.player,
      type: 'cardsArranged',
      kind: 'ability',
      message:
          '${prompt.player.name.toUpperCase()} looked at ${ids.length} '
          '${prompt.life ? catalog.words.life : 'deck'} '
          'card${ids.length == 1 ? '' : 's'} of '
          '${prompt.owner.name.toUpperCase()} and put '
          '${arranged.bottom.length} at the bottom.',
      hidden:
          '${prompt.player.name.toUpperCase()} looked at the '
          '${prompt.life ? catalog.words.life : 'deck'} of '
          '${prompt.owner.name.toUpperCase()}'
          '${arranged.top.isEmpty ? '' : '. From the top: ${_namesOf([for (final id in arranged.top) byId[id]!])}'}'
          '${arranged.bottom.isEmpty ? '' : '. At the bottom: ${_namesOf([for (final id in arranged.bottom) byId[id]!])}'}.',
      hiddenFor: prompt.player,
    );
    return done(next);
  }

  /// Puts the first of [order], all Life cards of a player, on their deck, and
  /// the others back.
  GameState _firstToDeck(
    GameState state,
    ArrangeCardsPrompt prompt,
    List<CardInstance> order,
  ) {
    final before = _bumpSeq(state).copyWith(clearPrompt: true);
    final board = before.boardOf(prompt.owner);
    final who = prompt.player.name.toUpperCase();
    final after = _appendLog(
      before.withBoard(
        prompt.owner,
        board.copyWith(
          life: order.sublist(1),
          deck: [
            ..._faceDown([order.first]),
            ...board.deck,
          ],
        ),
      ),
      actor: prompt.player,
      type: 'cardsArranged',
      kind: 'ability',
      message:
          '$who looked at all ${catalog.words.life} cards and put one on top '
          'of the deck.',
      hidden:
          '$who put ${_namesOf([order.first])} from ${catalog.words.life} on '
          'top of the deck'
          '${order.length < 2 ? '' : '. From the top of ${catalog.words.life}: ${_namesOf(order.sublist(1))}'}.',
      hiddenFor: prompt.player,
    );
    return _reactToLifeLost(before, after, [
      order.first,
    ], effectOf: prompt.controller ?? prompt.player);
  }

  /// Takes one card, and then those that it is [followedBy]. Without that, the
  /// match asks whether the player wants another one. The last one writes what
  /// happened, also to those that the same answer has taken [earlier].
  EngineResult<GameState> _resolveSelectRevealed(
    GameState state,
    PlayerSeat actor,
    SelectFromRevealedPrompt prompt,
    String? chosenInstanceId, {
    List<String>? followedBy,
    List<CardInstance> earlier = const [],
  }) {
    if (chosenInstanceId != null &&
        !prompt.eligibleInstanceIds.contains(chosenInstanceId)) {
      return const EngineErr(
        RuleError(
          code: .invalidPromptResponse,
          message: 'Chosen card is not eligible for this search effect.',
        ),
      );
    }

    var next = _bumpSeq(state).copyWith(clearPrompt: true);
    final board = next.boardOf(actor);
    CardInstance? picked;
    final others = <CardInstance>[];
    for (final card in prompt.revealedCards) {
      if (card.instanceId == chosenInstanceId) {
        picked = card;
      } else {
        others.add(card);
      }
    }
    final search = prompt.search;
    // Those are still in the trash, and never come to the deck.
    bool isInTrash(CardInstance card) => board.trash.contains(card);
    final effects = [
      if (picked != null && search != null && search.play)
        PlayCardEffect(
          target: TargetFilter(
            owner: .self,
            zone: isInTrash(picked) ? .trash : .deckTop,
          ),
          chosenId: picked.instanceId,
          rested: search.rested,
        ),
      if (picked == null &&
          search != null &&
          prompt.picksLeft == search.maxPicks)
        ...search.ifNone,
      ...prompt.remainingEffects,
    ];
    final toPlay = {?picked, ...board.hand, ...board.trash}.where(
      (card) => effects.any(
        (e) => e is PlayCardEffect && e.chosenId == card.instanceId,
      ),
    );
    final coming = toPlay
        .where((card) => catalog.of(card).type == .character)
        .length;
    final taken = {
      if (search != null && search.filter.differentNames)
        for (final card in toPlay) ...catalog.of(card).names,
    };
    final eligible = [
      for (final card in others)
        if (prompt.eligibleInstanceIds.contains(card.instanceId) &&
            !catalog.of(card).names.any(taken.contains) &&
            (search == null ||
                !search.play ||
                _canPutIntoPlay(
                  state,
                  actor,
                  card,
                  fromHand: false,
                  others: coming,
                )))
          card.instanceId,
    ];
    final canGoOn =
        picked != null && prompt.picksLeft > 1 && eligible.isNotEmpty;
    final goesOn = canGoOn && (followedBy == null || followedBy.isNotEmpty);
    if (!goesOn && followedBy != null && followedBy.isNotEmpty) {
      return const EngineErr(
        RuleError(
          code: .invalidPromptResponse,
          message: 'These cards cannot be taken together.',
        ),
      );
    }
    final rest = [
      if (!goesOn)
        for (final card in others)
          if (!isInTrash(card)) card,
    ];
    final to = search?.rest ?? .deckBottom;
    final toHand = search == null || search.to == .hand;
    final intoLife = !toHand && search.to.isLife;
    // The opponent does not see which one goes face down to Life. They see one
    // for the hand only to know that it fits, so not where every card does.
    final isSecret =
        picked != null &&
        search != null &&
        (intoLife
            ? !search.faceUp
            : toHand &&
                  !search.reveal &&
                  search.filter.isWithoutLimits &&
                  search.filter.cardTypes.isEmpty);
    next = next.withBoard(
      actor,
      board.copyWith(
        hand: picked == null || !toHand || isInTrash(picked)
            ? board.hand
            : [...board.hand, picked],
        shownInHand: picked == null || !toHand || isInTrash(picked) || isSecret
            ? null
            : [...board.shownInHand, picked.cardId],
        deck: [
          if (to == .deckTop || to == .deckTopOrBottom) ...rest,
          ...board.deck,
          if (to == .deckBottom) ...rest,
        ],
        trash: [...board.trash, if (to == .trash) ...rest],
      ),
    );
    if (picked != null && !toHand) {
      final b = _put(
        next.boardOf(actor),
        picked,
        search.to,
        faceUp: search.faceUp,
      );
      // The first pick stays above the others.
      final above = search.maxPicks - prompt.picksLeft;
      next = next.withBoard(
        actor,
        search.to == .lifeTop && above > 0
            ? b.copyWith(
                life: [
                  ...b.life.sublist(1, above + 1),
                  b.life.first,
                  ...b.life.sublist(above + 1),
                ],
              )
            : b,
      );
    }
    final all = [...earlier, ?picked];
    final isMore = all.length > 1;
    SelectFromRevealedPrompt? more;
    if (goesOn) {
      final room = prompt.room;
      more = SelectFromRevealedPrompt(
        player: actor,
        sourceInstanceId: prompt.sourceInstanceId,
        abilityId: prompt.abilityId,
        revealedCards: others,
        eligibleInstanceIds: eligible,
        picksLeft: prompt.picksLeft - 1,
        differentNames: prompt.differentNames,
        room: room != null && catalog.of(picked).type == .character
            ? room - 1
            : room,
        search: search,
        remainingEffects: effects,
      );
      if (followedBy != null) {
        return _resolveSelectRevealed(
          // All of it is one step of the match.
          next.copyWith(sequence: state.sequence),
          actor,
          more,
          followedBy.first,
          followedBy: followedBy.sublist(1),
          earlier: all,
        );
      }
    }
    // Cards that go to the trash have an entry of their own.
    final where = goesOn
        ? ''
        : search != null && search.lookCount == null
        ? 'shuffled the deck'
        : rest.isEmpty || to == .trash
        ? ''
        : 'put ${rest.length} card${rest.length == 1 ? '' : 's'} ${switch (to) {
            .deckTop => 'on top of the deck',
            .deckBottom => 'at the bottom of the deck',
            _ => 'back',
          }}';
    String resolved(String cards) =>
        '${actor.name.toUpperCase()} '
        '${picked == null
            ? 'took none of them'
            : intoLife
            ? 'added $cards to ${catalog.words.life}'
            : !toHand
            ? 'put $cards into ${catalog.words.trash}'
            : isSecret
            ? 'added $cards to hand'
            : 'revealed $cards${search != null && search.play ? '' : ' and added ${isMore ? 'them' : 'it'} to hand'}'}'
        '${where.isEmpty
            ? ''
            : picked == null
            ? ' and '
            : ', and '}$where.';
    next = _appendLog(
      next,
      actor: actor,
      type: 'searchResolved',
      kind: 'search',
      sourceInstanceId: prompt.sourceInstanceId,
      message: resolved(
        !isSecret
            ? _namesOf(all)
            : isMore
            ? '${all.length} cards'
            : 'a card',
      ),
      hidden: isSecret ? resolved(_namesOf(all)) : null,
      hiddenFor: actor,
      // Everywhere else, both players see it where it goes.
      revealed: [if (toHand && !isSecret) ...all],
      explained: {
        for (final card in all) card.instanceId,
        if (to != .trash)
          for (final card in rest) card.instanceId,
      },
    );
    if (more != null) {
      return EngineOk(next.copyWith(pendingPrompt: more));
    }

    if (_isDeckOut(next, actor)) {
      return EngineOk(_deckOut(next, actor));
    }
    if (search != null && search.lookCount == null) {
      final b = next.boardOf(actor);
      final (shuffled, rng) = SeededRng(next.rngState).shuffle(b.deck);
      next = next
          .withBoard(actor, b.copyWith(deck: shuffled))
          .copyWith(rngState: rng.state);
    }

    // The cards that it plays come before the rest finds its place.
    final played = effects
        .takeWhile((e) => e is PlayCardEffect && e.chosenId != null)
        .length;
    next = _executeEffectQueue(
      next,
      controller: actor,
      sourceInstanceId: prompt.sourceInstanceId,
      abilityId: prompt.abilityId,
      effects: [
        ...effects.take(played),
        if (to == .deckTopOrBottom && rest.isNotEmpty)
          ArrangeCardsEffect(count: rest.length),
        if (to == .deckBottom &&
            (search == null || search.lookCount != null) &&
            next.choosersOrder &&
            next.choosers.contains(actor) &&
            {for (final card in rest) card.cardId}.length > 1)
          ArrangeCardsEffect(count: rest.length, atBottom: true),
        ...effects.skip(played),
      ],
    );
    return EngineOk(next);
  }
}

/// Some of the many answers. If the cards can go to the bottom: all of them
/// there, and each two of up to five as the first ones on top. If not, each as
/// the first one.
List<ArrangeCardsAction> _arrangements(ArrangeCardsPrompt prompt) {
  final ids = [for (final card in prompt.cards) card.instanceId];
  List<String> startingWith(List<String> first) => [
    ...first,
    ...ids.where((id) => !first.contains(id)),
  ];
  return [
    ArrangeCardsAction(top: ids),
    if (prompt.toBottom) ArrangeCardsAction(top: const [], bottom: ids),
    if (prompt.toBottom && ids.length <= 5) ...[
      for (final (i, id) in ids.indexed)
        for (final (j, next) in ids.indexed)
          if (i != j && (i != 0 || j != 1))
            ArrangeCardsAction(top: startingWith([id, next])),
    ] else
      for (final id in ids.skip(1)) ArrangeCardsAction(top: startingWith([id])),
  ];
}
