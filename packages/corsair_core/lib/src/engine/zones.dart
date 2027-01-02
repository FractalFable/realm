part of '../game_engine.dart';

/// Cards that go from one place to another.
extension _Zones on GameEngine {
  /// What is left to ask after [effect] has put all of [ids] at the bottom of a
  /// deck at once: each owner of different cards says in which order they are.
  List<ArrangeCardsEffect> _toOrder(
    GameState state,
    PlayerSeat controller,
    TargetedEffect effect,
    List<String> ids,
  ) {
    if (effect is! BottomDeckEffect &&
        !(effect is MoveCardsEffect && effect.to == .deckBottom)) {
      return const [];
    }
    return [
      for (final owner in const [TargetOwner.self, TargetOwner.opponent])
        if (state
                .boardOf(owner == .self ? controller : controller.opponent)
                .deck
                .reversed
                .takeWhile((card) => ids.contains(card.instanceId))
                .toList()
            case final cards
            when {for (final card in cards) card.cardId}.length > 1)
          ArrangeCardsEffect(count: cards.length, owner: owner, atBottom: true),
    ];
  }

  /// The steps that put all of [ids] on the top or all at the bottom of a deck,
  /// as the player says afterwards, and in their order. `null` if [effect] does
  /// something else, or there is only one card. Each goes to its owner's deck.
  List<EffectStep>? _atOneEnd(
    GameState state,
    EffectStep effect,
    List<String> ids,
  ) =>
      effect is! MoveCardsEffect ||
          effect.to != .deckTopOrBottom ||
          ids.length < 2 ||
          state.splitsEnds
      ? null
      : [
          for (final step in effect.eachOf(ids.reversed.toList()))
            step.placedAt(.deckTop),
          for (final owner in const [TargetOwner.self, TargetOwner.opponent])
            ArrangeCardsEffect(
              among: ids,
              owner: owner,
              byOpponent: effect.byOpponent,
            ),
        ];

  /// Moves the next cards of a pile of [owner], as many as there are.
  GameState _movePile(
    GameState state,
    PlayerSeat controller,
    PlayerSeat owner,
    MoveCardsEffect step,
  ) {
    var board = state.boardOf(owner);
    final isLife = step.target.zone == .life;
    final pile = isLife ? board.life : board.deck;
    final count = min(step.maxTargets, pile.length);
    final start = step.fromBottom ? pile.length - count : 0;
    final cards = pile.sublist(start, start + count);
    final rest = [...pile]..removeRange(start, start + count);
    board = isLife ? board.copyWith(life: rest) : board.copyWith(deck: rest);
    CardDestination placeOf(CardInstance card) => isLife && step.to == .hand
        ? _handFromLife(state, owner, card)
        : step.to;
    board = _putAll(board, cards, placeOf, faceUp: step.faceUp);
    final isOpen = cards.every(
      (card) =>
          card.faceUp ||
          placeOf(card) == .trash ||
          step.faceUp && step.to.isLife,
    );
    final next = _appendLog(
      state.withBoard(owner, board).copyWith(moved: state.moved + count),
      actor: controller,
      type: 'cardsMoved',
      kind: isLife ? 'life' : 'ability',
      message:
          '${owner.name.toUpperCase()} moved $count '
          '${isLife ? catalog.words.life : 'deck'} card${count == 1 ? '' : 's'} to '
          '${{for (final card in cards) _nameOf(placeOf(card))}.join(' and ')}'
          '${isOpen ? ': ${_namesOf(cards)}' : ''}.',
      hidden: isOpen
          ? null
          : '${owner.name.toUpperCase()} moved ${_namesOf(cards)} from '
                '${isLife ? catalog.words.life : 'the deck'} to '
                '${{for (final card in cards) _nameOf(placeOf(card))}.join(' and ')}.',
      hiddenFor: step.to == .hand ? owner : null,
      // Whose deck it was is where they are now.
      targetInstanceIds: [
        if (!isLife && step.to == .trash)
          for (final card in cards) card.instanceId,
      ],
      revealed: [if (!isLife && step.to == .trash) ...cards],
      explained: {for (final card in cards) card.instanceId},
    );
    if (!isLife || step.to.isLife) {
      return next;
    }
    final lost = _reactToLifeLost(state, next, cards, effectOf: controller);
    return step.to == .hand && cards.any((card) => placeOf(card) == .hand)
        ? _reactToLifeInHand(lost, owner, effectOf: controller)
        : lost;
  }

  /// [board] with [cards] of one pile where [placeOf] says. The top card stays
  /// above the others.
  PlayerBoardState _putAll(
    PlayerBoardState board,
    List<CardInstance> cards,
    CardDestination Function(CardInstance card) placeOf, {
    bool faceUp = false,
  }) {
    bool isOnTop(CardInstance card) => switch (placeOf(card)) {
      .deckTop || .lifeTop => true,
      _ => false,
    };
    return [
      ...cards.where((card) => !isOnTop(card)),
      ...cards.reversed.where(isOnTop),
    ].fold(
      board,
      (board, card) => _put(board, card, placeOf(card), faceUp: faceUp),
    );
  }

  /// [board] with [card] as a new card in another place. Everybody knows the
  /// card if it [wasShown] before.
  PlayerBoardState _put(
    PlayerBoardState board,
    CardInstance card,
    CardDestination to, {
    bool faceUp = false,
    bool? wasShown,
  }) {
    final moved = card.copyWith(
      attachedEnergy: 0,
      rested: false,
      turnPlayed: 0,
      faceUp: faceUp && to.isLife,
      usedOncePerTurnAbilityIds: const {},
    );
    return switch (to) {
      .hand => board.copyWith(
        hand: [...board.hand, moved],
        shownInHand: wasShown ?? card.faceUp
            ? [...board.shownInHand, card.cardId]
            : null,
      ),
      .trash => board.copyWith(trash: [...board.trash, moved]),
      .deckTop ||
      .deckTopOrBottom => board.copyWith(deck: [moved, ...board.deck]),
      .deckBottom ||
      .deckShuffled => board.copyWith(deck: [...board.deck, moved]),
      .lifeTop ||
      .lifeTopOrBottom => board.copyWith(life: [moved, ...board.life]),
      .lifeBottom => board.copyWith(life: [...board.life, moved]),
    };
  }

  /// [state] without [card] in the hand, trash, Life, or play area of [owner].
  GameState _take(GameState state, PlayerSeat owner, CardInstance card) {
    final b = state.boardOf(owner);
    // `null` where it is not, so that this place stays as it is.
    List<CardInstance>? without(List<CardInstance> cards) {
      for (var i = 0; i < cards.length; i++) {
        if (cards[i].instanceId == card.instanceId) {
          return [
            for (final c in cards)
              if (c.instanceId != card.instanceId) c,
          ];
        }
      }
      return null;
    }

    return state.withBoard(
      owner,
      b.copyWith(
        hand: without(b.hand),
        trash: without(b.trash),
        life: without(b.life),
        deck: without(b.deck),
        characters: without(b.characters),
        clearStage: b.stage?.instanceId == card.instanceId,
        restedEnergy: b.restedEnergy + card.attachedEnergy,
      ),
    );
  }

  GameState _moveCards(
    GameState state,
    List<String> targetIds,
    CardDestination to, {
    bool faceUp = false,
  }) {
    var next = state;
    // The card that is chosen first ends on top.
    for (final id
        in to == .deckTop || to == .lifeTop ? targetIds.reversed : targetIds) {
      final found = _findCard(next, id);
      if (found == null) {
        continue;
      }
      final (owner, card) = found;
      final before = next.boardOf(owner);
      next = _take(next, owner, card);
      final after = _put(
        next.boardOf(owner),
        card,
        to,
        faceUp: faceUp,
        wasShown:
            card.faceUp ||
            before.trash.contains(card) ||
            before.inPlay.contains(card),
      );
      final isSeen = to == .hand || to == .trash || faceUp && to.isLife;
      next = next.withBoard(
        owner,
        // It can be any card of the hand.
        !isSeen && before.hand.contains(card) ? after.withoutShown : after,
      );
      if (to == .deckShuffled) {
        final board = next.boardOf(owner);
        final (deck, rng) = SeededRng(next.rngState).shuffle(board.deck);
        next = next
            .withBoard(owner, board.copyWith(deck: deck))
            .copyWith(rngState: rng.state);
      }
    }
    return next;
  }

  /// Where [card] comes from if [effect] plays it. A search and a Life card
  /// go through the hand, but do not come from there.
  TargetZone _originOf(
    GameState state,
    PlayerSeat controller,
    CardInstance card,
    PlayCardEffect effect,
    String sourceInstanceId,
    String? abilityId,
  ) => abilityId != null && _isLifeTrigger(card, sourceInstanceId, abilityId)
      ? .life
      : effect.target.zone == .deckTop || effect.target.zone == .life
      ? effect.target.zone
      : state.boardOf(controller).hand.contains(card)
      ? .hand
      : .trash;

  bool _canPutIntoPlay(
    GameState state,
    PlayerSeat controller,
    CardInstance card, {
    required bool fromHand,
    int others = 0,
  }) =>
      state.mayPlay(controller, card, catalog, fromHand: fromHand) &&
      !(fromHand &&
          state.hasKeywordWhereItIs(card, .notPlayedByEffects, catalog)) &&
      switch (catalog.of(card).type) {
        .character =>
          _rules.fullBoard == .replace ||
              state.boardOf(controller).characters.length + others <
                  _rules.maxCharacters,
        .stage => true,
        .leader || .event => false,
      };

  GameState _playWithoutCost(
    GameState state,
    PlayerSeat controller,
    CardInstance card, {
    required bool rested,
    required TargetZone from,
    PlayerSeat? characterOf,
  }) {
    var next = _take(state, controller, card);
    if (state.boardOf(controller).life.contains(card)) {
      next = _reactToLifeLost(state, next, [card], effectOf: controller);
    }
    final b = next.boardOf(controller);
    final played = card.copyWith(
      faceUp: false,
      turnPlayed: next.turnNumber,
      rested:
          rested ||
          catalog.of(card).type == .character &&
              next.leaderHas(controller, .playsRested, catalog),
      attachedEnergy: 0,
      usedOncePerTurnAbilityIds: const {},
    );
    final def = catalog.of(card);
    next = next.withBoard(
      controller,
      def.type == .stage
          ? b.copyWith(
              stage: played,
              trash: [...b.trash, ?b.stage?.copyWith(rested: false)],
            )
          : b.copyWith(characters: [...b.characters, played]),
    );
    if (def.type == .character) {
      next = _leaveSpotOpen(next, controller, played.instanceId);
    }
    next = _appendLog(
      next,
      actor: controller,
      type: 'cardPlayed',
      kind: 'play',
      sourceInstanceId: played.instanceId,
      message:
          '${controller.name.toUpperCase()} played ${def.nameWithId}'
          '${switch (from) {
            .hand => ' from hand',
            .trash => ' from ${catalog.words.trash}',
            .life => ' from ${catalog.words.life}',
            .deckTop => ' from the deck',
            _ => '',
          }}.',
      explained: {card.instanceId},
    );
    next = _asNewCard(next, played);
    return _reactToPlay(
      next,
      controller,
      played,
      from: from,
      effectOf: controller,
      characterOf: characterOf,
    );
  }

  /// Has [player] asked where the Character [id] goes, which an effect has just
  /// played, if they choose such things.
  GameState _leaveSpotOpen(GameState state, PlayerSeat player, String id) =>
      state.choosersPlace && state.choosers.contains(player)
      ? state.copyWith(unplaced: [...state.unplaced, id])
      : state;

  /// Asks where the first of [GameState.unplaced] goes, if there is a choice, and
  /// [then] goes on.
  GameState _askForSpot(GameState state, {PendingTrigger? then}) {
    final [id, ...others] = state.unplaced;
    final next = state.copyWith(unplaced: others);
    for (final player in state.choosers) {
      final board = state.boardOf(player);
      final index = board.characters.indexWhere((c) => c.instanceId == id);
      if (index < 0) continue;
      final own = board.characterSpots[index];
      // Of a board without a limit, those that the table shows.
      final last = board.characterSpots.fold(0, max);
      final count = min(_rules.maxCharacters, max(last + 2, 8));
      final spots = [
        for (var spot = 0; spot < count; spot++)
          if (spot != own)
            // Those that wait for their own spots make room.
            if (board.characterOn(spot) case final there
                when there == null || others.contains(there.instanceId))
              spot,
        own,
      ];
      if (spots.length < 2) return next;
      return next.copyWith(
        pendingPrompt: ChooseOptionPrompt(
          player: player,
          controller: player,
          sourceInstanceId: id,
          abilityId: 'spot',
          labels: [for (final spot in spots) 'Place ${spot + 1}'],
          targetId: id,
          spots: List.unmodifiable(spots),
          then: then,
        ),
      );
    }
    return next;
  }

  /// [state] in which [card], just played, has nothing left of the power, cost,
  /// and keywords that effects gave it when it was in play before, and has not
  /// battled.
  GameState _asNewCard(GameState state, CardInstance card) => state.copyWith(
    powerModifiers: [
      for (final m in state.powerModifiers)
        if (m.targetInstanceId != card.instanceId) m,
    ],
    costModifiers: [
      for (final m in state.costModifiers)
        if (m.targetInstanceId != card.instanceId) m,
    ],
    keywordModifiers: [
      for (final m in state.keywordModifiers)
        if (m.targetInstanceId != card.instanceId) m,
    ],
    remembered: {
      for (final memory in state.remembered)
        if (memory.what != .battledCharacter ||
            memory.cardId != card.instanceId)
          memory,
    },
  );

  GameState _returnCardsFromTrashToHand(
    GameState state,
    List<String> targetIds,
  ) {
    var next = state;
    for (final id in targetIds) {
      for (final seat in PlayerSeat.values) {
        final b = next.boardOf(seat);
        final idx = b.trash.indexWhere((c) => c.instanceId == id);
        if (idx == -1) {
          continue;
        }
        final trash = List<CardInstance>.of(b.trash);
        final card = trash.removeAt(idx);
        next = next.withBoard(
          seat,
          b.copyWith(
            trash: trash,
            hand: [...b.hand, card],
            shownInHand: [...b.shownInHand, card.cardId],
          ),
        );
        break;
      }
    }
    return next;
  }

  GameState _playCharactersFromTrash(
    GameState state,
    PlayerSeat controller,
    List<String> targetIds, {
    PlayerSeat? characterOf,
  }) {
    var next = state;
    for (final id in targetIds) {
      final b = next.boardOf(controller);
      if (b.characters.length >= _rules.maxCharacters) {
        break;
      }
      final idx = b.trash.indexWhere((c) => c.instanceId == id);
      if (idx == -1) {
        continue;
      }
      final trash = List<CardInstance>.of(b.trash);
      final card = trash.removeAt(idx);
      final played = card.copyWith(
        turnPlayed: next.turnNumber,
        rested: next.leaderHas(controller, .playsRested, catalog),
        attachedEnergy: 0,
        usedOncePerTurnAbilityIds: const {},
      );
      next = next.withBoard(
        controller,
        b.copyWith(trash: trash, characters: [...b.characters, played]),
      );
      next = _leaveSpotOpen(next, controller, id);
      next = _appendLog(
        next,
        actor: controller,
        type: 'cardPlayed',
        kind: 'play',
        sourceInstanceId: played.instanceId,
        message:
            '${controller.name.toUpperCase()} played ${catalog.of(played).nameWithId} from ${catalog.words.trash}.',
        explained: {played.instanceId},
      );
      next = _asNewCard(next, played);
      next = _reactToPlay(
        next,
        controller,
        played,
        from: .trash,
        effectOf: controller,
        characterOf: characterOf,
      );
    }
    return next;
  }

  GameState _trashCardsFromHand(
    GameState state,
    PlayerSeat controller,
    List<String> targetIds,
  ) {
    final ids = targetIds.toSet();
    final b = state.boardOf(controller);
    final kept = <CardInstance>[];
    final trashed = <CardInstance>[];
    for (final c in b.hand) {
      if (ids.contains(c.instanceId)) {
        trashed.add(c);
      } else {
        kept.add(c);
      }
    }
    if (trashed.isEmpty) {
      return state;
    }
    return state.withBoard(
      controller,
      b.copyWith(hand: kept, trash: [...b.trash, ...trashed]),
    );
  }

  /// [state] with a card in play rested, for an attack or by an effect.
  GameState _rest(
    GameState state,
    PlayerSeat owner,
    String instanceId, {
    PlayerSeat? effectOf,
    PlayerSeat? characterOf,
  }) {
    if (state.findInPlay(instanceId)?.$2.rested ?? true) {
      return state;
    }
    final next = _updateInPlayCard(
      state,
      owner,
      instanceId,
      (card) => card.copyWith(rested: true),
    );
    return _react(
      next,
      .onRested,
      _Happening(
        seen: next,
        cards: {instanceId},
        effectOf: effectOf,
        characterOf: characterOf,
        inBattle: effectOf == null,
      ),
    );
  }

  /// K.O.s multiple characters simultaneously, queuing their `onKO` triggers
  /// ordered by turn player first, then original board position.
  bool _isSaved(GameState state, CardInstance card, CardKeyword? savedBy) =>
      switch (savedBy) {
        null => false,
        .battleProof => state.isBattleProof(card, catalog),
        _ => state.hasKeyword(card, savedBy, catalog),
      };

  GameState _koCharactersBatch(
    GameState state,
    List<String> targetIds, {
    CardKeyword? savedBy,
    PlayerSeat? effectOf,
    bool inBattle = false,
  }) {
    final victims = <(PlayerSeat seat, int pos, CardInstance card)>[];
    final seen = <String>{};
    for (final id in targetIds) {
      if (!seen.add(id)) {
        continue;
      }
      final found = state.findInPlay(id);
      if (found == null) {
        continue;
      }
      final (seat, card) = found;
      final def = catalog.of(card);
      if (def.type != .character) {
        continue;
      }
      if (_isSaved(state, card, savedBy)) {
        continue;
      }
      victims.add((seat, _boardPosition(state, seat, id), card));
    }
    if (victims.isEmpty) {
      return state;
    }
    victims.sort((a, b) {
      final aActive = a.$1 == state.activePlayer ? 0 : 1;
      final bActive = b.$1 == state.activePlayer ? 0 : 1;
      if (aActive != bActive) {
        return aActive.compareTo(bActive);
      }
      return a.$2.compareTo(b.$2);
    });
    var next = state;
    for (final (seat, _, card) in victims) {
      next = _removeCharacterToTrash(next, seat, card.instanceId);
      next = _remember(next, .characterKo, seat, card);
      next = _appendLog(
        next,
        actor: seat,
        type: 'characterKo',
        kind: 'ko',
        targetInstanceIds: [card.instanceId],
        message:
            "${seat.name.toUpperCase()}'s ${catalog.of(card).nameWithId} "
            "was K.O.'d.",
        explained: {card.instanceId},
      );
    }
    _Happening ko(CardInstance card) => _Happening(
      seen: state,
      cards: {card.instanceId},
      effectOf: effectOf,
      inBattle: inBattle,
      isKo: true,
    );
    final queued = <PendingTrigger>[
      for (final (seat, _, card) in victims)
        if (!state.hasKeyword(card, .silenced, catalog))
          ..._collectCardTriggers(next, seat, card, .onKO, ko(card)),
    ];
    next = _enqueueTriggers(next, queued);
    for (final (_, _, card) in victims) {
      next = _react(next, .onCharacterKo, ko(card));
      next = _react(next, .onCharacterLeft, ko(card));
    }
    return next;
  }

  GameState _removeCharacterToTrash(
    GameState state,
    PlayerSeat owner,
    String characterInstanceId,
  ) {
    final board = state.boardOf(owner);
    final idx = board.characters.indexWhere(
      (c) => c.instanceId == characterInstanceId,
    );
    if (idx == -1) {
      return state;
    }
    final chars = List<CardInstance>.of(board.characters);
    final removed = chars.removeAt(idx);
    return state.withBoard(
      owner,
      board.copyWith(
        characters: chars,
        restedEnergy: board.restedEnergy + removed.attachedEnergy,
        trash: [
          ...board.trash,
          removed.copyWith(attachedEnergy: 0, rested: false),
        ],
      ),
    );
  }

  GameState _moveCharacterToZone(
    GameState state,
    PlayerSeat owner,
    String characterInstanceId, {
    required bool toBottomDeck,
  }) {
    final board = state.boardOf(owner);
    final idx = board.characters.indexWhere(
      (c) => c.instanceId == characterInstanceId,
    );
    if (idx == -1) {
      return state;
    }
    final chars = List<CardInstance>.of(board.characters);
    final removed = chars.removeAt(idx);
    final reset = removed.copyWith(
      attachedEnergy: 0,
      rested: false,
      turnPlayed: 0,
      usedOncePerTurnAbilityIds: const {},
    );
    return state.withBoard(
      owner,
      board.copyWith(
        characters: chars,
        restedEnergy: board.restedEnergy + removed.attachedEnergy,
        hand: toBottomDeck ? board.hand : [...board.hand, reset],
        shownInHand: toBottomDeck ? null : [...board.shownInHand, reset.cardId],
        deck: toBottomDeck ? [...board.deck, reset] : board.deck,
      ),
    );
  }

  GameState _updateInPlayCard(
    GameState state,
    PlayerSeat owner,
    String instanceId,
    CardInstance Function(CardInstance card) transform,
  ) {
    final board = state.boardOf(owner);
    if (board.leader.instanceId == instanceId) {
      return state.withBoard(
        owner,
        board.copyWith(leader: transform(board.leader)),
      );
    }
    if (board.stage?.instanceId == instanceId) {
      return state.withBoard(
        owner,
        board.copyWith(stage: transform(board.stage!)),
      );
    }
    final idx = board.characters.indexWhere((c) => c.instanceId == instanceId);
    if (idx == -1) {
      return state;
    }
    final chars = List<CardInstance>.of(board.characters);
    chars[idx] = transform(chars[idx]);
    return state.withBoard(owner, board.copyWith(characters: chars));
  }

  GameState _drawCards(
    GameState state,
    PlayerSeat seat,
    int count, {
    bool checkDeckOut = true,
    PlayerSeat? effectOf,
  }) {
    if (count <= 0) {
      return state;
    }
    final board = state.boardOf(seat);
    final actual = count > board.deck.length ? board.deck.length : count;
    final drawn = board.deck.sublist(0, actual);
    final remaining = board.deck.sublist(actual);
    var next = state.withBoard(
      seat,
      board.copyWith(deck: remaining, hand: [...board.hand, ...drawn]),
    );
    if (effectOf != null) {
      next = next.copyWith(moved: actual);
    }
    final failed =
        _emptyDeckOf(state, seat) == .losesOnDraw && count > board.deck.length;
    if (checkDeckOut && (failed || _isDeckOut(next, seat))) {
      return _deckOut(next, seat);
    }
    return effectOf != null && actual > 0
        ? _react(
            next,
            .onDraw,
            _Happening(
              seen: next,
              cards: const {},
              effectOf: effectOf,
              whose: seat,
              count: actual,
            ),
          )
        : next;
  }

  EmptyDeck _emptyDeckOf(GameState state, PlayerSeat seat) =>
      catalog.emptyDeckOf(catalog.require(state.boardOf(seat).leader.cardId));

  /// Whether the match is over because the deck of [seat] is empty.
  bool _isDeckOut(GameState state, PlayerSeat seat) =>
      state.boardOf(seat).deck.isEmpty &&
      switch (_emptyDeckOf(state, seat)) {
        .losesAtOnce || .wins => true,
        .losesOnDraw || .losesAtEndOfTurn || .nothing => false,
      };

  /// Ends the match because of the empty deck of [seat].
  GameState _deckOut(GameState state, PlayerSeat seat) => _finishMatch(
    state,
    winner: _emptyDeckOf(state, seat) == .wins ? seat : seat.opponent,
    reason: .deckOut,
    actor: seat,
    message: '${seat.name.toUpperCase()} ran out of cards in deck!',
  );
}
