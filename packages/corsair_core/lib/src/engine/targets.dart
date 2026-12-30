part of '../game_engine.dart';

/// Which cards an effect or a cost can take.
extension _Targets on GameEngine {
  /// The cards that [effect] can do something to.
  List<String> _candidates(
    MatchView state,
    PlayerSeat controller,
    TargetedEffect effect,
    String sourceInstanceId,
  ) {
    var found = state.findTargets(
      controller,
      effect.target,
      catalog,
      sourceInstanceId: sourceInstanceId,
    );
    if (effect.target.isAboutAll) {
      found = [
        for (final id in found)
          if (state.fitTogether(effect.target, [id], catalog)) id,
      ];
    }
    // A cost was checked before anything was paid.
    if (effect.target.onlyIds == null) {
      found = [
        for (final id in found)
          if (state.findInPlay(id) case (final owner, final card)
              when state.resists(
                owner,
                card,
                effect,
                controller,
                catalog,
                sourceInstanceId: sourceInstanceId,
              ))
            ...const <String>[]
          else
            id,
      ];
    }
    return switch (effect) {
      KoTargetEffect() => [
        for (final id in found)
          if (state.findInPlay(id) case (_, final card)
              when catalog.of(card).type == .character &&
                  (effect.target.onlyIds != null ||
                      !state.hasKeyword(card, .steadfast, catalog)))
            id,
      ],
      SwapBasePowerEffect(:final firstId) => [
        for (final id in found)
          if (id != firstId && _hasPower(state, id))
            if (firstId != null ||
                state
                    .findTargets(
                      controller,
                      effect.second,
                      catalog,
                      sourceInstanceId: sourceInstanceId,
                    )
                    .any((other) => other != id && _hasPower(state, other)))
              id,
      ],
      RedirectAttackEffect() => [
        if (state.battle case final battle?
            when battle.defenderSeat == controller && battle.step != .damage)
          for (final id in found)
            if (id != battle.targetInstanceId) id,
      ],
      ActivateEventEffect() => [
        for (final (card, inHand) in [
          for (final card in state.boardOf(controller).knownHand) (card, true),
          for (final card in state.boardOf(controller).trash) (card, false),
        ])
          if (found.contains(card.instanceId) &&
              catalog.of(card).type == .event &&
              catalog.of(card).abilitiesFor(.onPlay).isNotEmpty &&
              state.mayPlay(controller, card, catalog, fromHand: inHand))
            card.instanceId,
      ],
      // A Leader never moves.
      MoveCardsEffect() => [
        for (final id in found)
          if (PlayerSeat.values.every(
            (seat) => state.boardOf(seat).leader.instanceId != id,
          ))
            id,
      ],
      _ => found,
    };
  }

  bool _hasPower(MatchView state, String id) => switch (state.findInPlay(id)) {
    (_, final card) => state.basePower(card, catalog) != null,
    null => false,
  };

  /// Which of [candidates] an effect reaches without a choice, or `null` if
  /// the [chooser] has to choose.
  List<String>? _withoutChoice(
    MatchView state,
    PlayerSeat chooser,
    TargetedEffect effect,
    List<String> candidates,
  ) {
    if (_asksAlways(state, chooser, effect.target) &&
        !effect.allTargets &&
        !(effect is MoveCardsEffect && effect.fromPile)) {
      return null;
    }
    final takesAll =
        effect.allTargets ||
        // They were chosen before.
        effect.target.chosenIds != null ||
        candidates.length <= effect.minTargets ||
        _rules.takesOnlyTarget &&
            candidates.length == 1 &&
            effect.maxTargets == 1 &&
            // It could make things worse for the player.
            effect is! SwapBasePowerEffect;
    return takesAll ? candidates : null;
  }

  /// Whether [chooser] gets to choose what [target] fits even if there is only
  /// one such card. See [MatchTerms.choosers].
  bool _asksAlways(MatchView state, PlayerSeat chooser, TargetFilter target) =>
      state is GameState && state.choosers.contains(chooser) && !target.isNamed;

  /// How many the player can choose for [step] if it is "up to" a number, or
  /// `null` if they choose cards first.
  int? _mostOf(GameState state, PlayerSeat controller, CountedEffect step) {
    PlayerBoardState of(TargetOwner owner) =>
        state.boardOf(owner == .self ? controller : controller.opponent);
    final there = switch (step) {
      AddEnergyEffect(:final owner) => of(owner).energyDeck,
      SetEnergyActiveEffect() => of(.self).restedEnergy,
      RestEnergyCardsEffect(:final owner) => of(owner).activeEnergy,
      TrashTopLifeEffect(:final targetOwner) => of(targetOwner).life.length,
      RecoverLifeFromDeckEffect() => of(.self).deck.length,
      DrawCardsEffect(:final owner) => of(owner).deck.length,
      AttachEnergyEffect() || AttachRestedEnergyEffect() => null,
    };
    return there == null ? null : min(step.count, there);
  }

  String _cardIdOf(GameState state, String instanceId) {
    for (final board in [state.p1, state.p2]) {
      for (final card in [
        ...state.cardsInPlay(board.seat),
        ...board.trash,
        ...board.hand,
        ...board.life,
        ...board.deck,
      ]) {
        if (card.instanceId == instanceId) {
          return card.cardId;
        }
      }
    }
    return state.boardOf(state.activePlayer).leader.cardId;
  }

  /// The owner of a card that was chosen for [target], if it is still there.
  PlayerSeat? _whereChosen(
    GameState state,
    TargetFilter target,
    String instanceId,
  ) {
    final seat = _findCard(state, instanceId)?.$1;
    if (seat == null) {
      return null;
    }
    final board = state.boardOf(seat);
    bool among(List<CardInstance> cards) =>
        cards.any((card) => card.instanceId == instanceId);
    final there = among(board.hand)
        ? target.zones.contains(TargetZone.hand)
        : among(board.trash)
        ? target.zones.contains(TargetZone.trash)
        : target.zones.any((z) => z != .hand && z != .trash);
    return there ? seat : null;
  }

  /// A card in a hand, in a trash, or in play, with its owner.
  (PlayerSeat, CardInstance)? _findCard(GameState state, String instanceId) {
    for (final seat in PlayerSeat.values) {
      final b = state.boardOf(seat);
      for (final card in [...b.hand, ...b.trash, ...state.cardsInPlay(seat)]) {
        if (card.instanceId == instanceId) {
          return (seat, card);
        }
      }
    }
    return null;
  }

  /// The end of a sentence that says which card it is about, if [id] is one.
  String _forCard(GameState state, String? id) =>
      switch (id == null ? null : _findCard(state, id)) {
        (_, final card) => ' for ${catalog.of(card).nameWithId}',
        null => '',
      };

  /// The cards [ids], wherever they are.
  Iterable<CardInstance> _cardsOf(GameState state, List<String> ids) =>
      ids.map((id) => _findCard(state, id)?.$2 ?? _inPile(state, id)).nonNulls;

  CardInstance? _inPile(GameState state, String id) => [
    for (final seat in PlayerSeat.values) ...[
      ...state.boardOf(seat).life,
      ...state.boardOf(seat).deck,
    ],
  ].where((card) => card.instanceId == id).firstOrNull;

  /// The player of the Character that has the ability [abilityId], or `null` if
  /// it is of another card or the life trigger of one.
  PlayerSeat? _characterBehind(
    GameState state,
    String sourceInstanceId,
    String abilityId,
  ) => switch (_findCard(state, sourceInstanceId)) {
    (final owner, final card)
        when catalog.of(card).type == .character &&
            !_isLifeTrigger(card, sourceInstanceId, abilityId) =>
      owner,
    _ => null,
  };

  /// [steps] once the cards [ids] are chosen for them.
  List<EffectStep> _withChosen(
    GameState state,
    List<EffectStep> steps,
    List<String> ids,
  ) {
    final cards = _cardsOf(state, ids).toList();
    return withChosen(
      steps,
      ids,
      cost: cards.fold(0, (sum, c) => sum + state.effectiveCost(c, catalog)),
      colors: {for (final c in cards) ...catalog.of(c).colors},
    );
  }

  /// [steps] once the cards [ids] have paid for them.
  List<EffectStep> _withPaid(
    GameState state,
    List<EffectStep> steps,
    List<String> ids,
  ) => withPaid(
    steps,
    ids.length,
    ids: ids,
    names: {for (final card in _cardsOf(state, ids)) ...catalog.of(card).names},
  );

  /// The card [id] that [effect] could play. Only one that says so looks at the
  /// Life of [controller].
  CardInstance? _findToPlay(
    GameState state,
    PlayerSeat controller,
    PlayCardEffect effect,
    String id,
  ) {
    final board = state.boardOf(controller);
    CardInstance? among(List<CardInstance> cards) =>
        cards.where((card) => card.instanceId == id).firstOrNull;
    return switch (effect.target.zone) {
      .life => among(board.life),
      // One that a search has found is in the hand by now.
      .deckTop => among(board.hand) ?? among(board.deck),
      _ => _findCard(state, id)?.$2,
    };
  }

  /// Those of [ids] that [controller] can have in play now.
  List<String> _playable(
    GameState state,
    PlayerSeat controller,
    List<String> ids,
    PlayCardEffect effect,
    String sourceInstanceId,
    String? abilityId,
  ) {
    return [
      for (final id in ids)
        if (_findToPlay(state, controller, effect, id) case final card?
            when _canPutIntoPlay(
              state,
              controller,
              card,
              fromHand:
                  _originOf(
                    state,
                    controller,
                    card,
                    effect,
                    sourceInstanceId,
                    abilityId,
                  ) ==
                  .hand,
            ))
          id,
    ];
  }

  List<List<String>> _targetCombinations(
    List<String> items,
    int k, {
    required int limit,
  }) {
    final out = <List<String>>[];
    void walk(int start, List<String> current) {
      if (out.length >= limit) {
        return;
      }
      if (current.length == k) {
        out.add(List.unmodifiable(current));
        return;
      }
      for (var i = start; i <= items.length - (k - current.length); i++) {
        current.add(items[i]);
        walk(i + 1, current);
        current.removeLast();
        if (out.length >= limit) {
          return;
        }
      }
    }

    walk(0, []);
    return out;
  }
}

/// Whether [step] is the first part of an effect of which [Known.moved] could
/// count the cards.
bool _startsToMove(EffectStep step) => switch (step) {
  MoveCardsEffect(:final chosenId) => chosenId == null,
  KoTargetEffect() ||
  KoAllEffect() ||
  BounceToHandEffect() ||
  BottomDeckEffect() ||
  ReturnFromTrashEffect() ||
  TrashDownToEffect() ||
  TrashTopLifeEffect() ||
  TrashFaceUpLifeEffect() ||
  DrawCardsEffect() ||
  DrawThenTrashEffect() => true,
  _ => false,
};
