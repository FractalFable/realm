part of '../game_engine.dart';

/// Energy that moves, and the abilities that see it.
extension _Energy on GameEngine {
  /// Where [seat] has Energy, as [ReturnEnergyEffect] calls it.
  List<String> _energySources(
    GameState state,
    PlayerSeat seat, {
    required bool activeOnly,
    bool attachedOnly = false,
  }) {
    final board = state.boardOf(seat);
    if (activeOnly) {
      return [if (board.activeEnergy > 0) ReturnEnergyEffect.active];
    }
    return [
      if (!attachedOnly) ...[
        if (board.restedEnergy > 0) ReturnEnergyEffect.rested,
        if (board.activeEnergy > 0) ReturnEnergyEffect.active,
      ],
      for (final card in [board.leader, ...board.characters])
        if (card.attachedEnergy > 0) card.instanceId,
    ];
  }

  /// How much Energy [step] could attach to the card [targetId].
  int _attachable(MatchView state, AttachEnergyEffect step, String targetId) {
    final seat = state.findInPlay(targetId)?.$1;
    if (seat == null) {
      return 0;
    }
    final board = state.boardOf(seat);
    return switch (step.from) {
      .activeEnergy => board.activeEnergy,
      .restedEnergy => board.restedEnergy,
      .attachedEnergy => [
        for (final card in [board.leader, ...board.characters])
          if (card.instanceId != targetId) card.attachedEnergy,
      ].fold(0, (sum, count) => sum + count),
      _ => board.activeEnergy + board.restedEnergy,
    };
  }

  /// The cards to which [step] can attach at least [count] Energy.
  List<String> _attachTargets(
    MatchView state,
    PlayerSeat controller,
    AttachEnergyEffect step,
    String sourceInstanceId,
    int count,
  ) => [
    for (final id in state.findTargets(
      controller,
      step.target,
      catalog,
      sourceInstanceId: sourceInstanceId,
    ))
      if (_attachable(state, step, id) >= count) id,
  ];

  /// How much Energy of [board] is on its cards.
  int _attachedOn(PlayerBoardState board) => [
    board.leader,
    ...board.characters,
  ].fold(0, (sum, card) => sum + card.attachedEnergy);

  /// [state] with one Energy of [seat] back in the Energy Deck, or beside the
  /// cards if it [detaches].
  GameState _returnEnergy(
    GameState state,
    PlayerSeat seat,
    String from, {
    bool detaches = false,
  }) {
    final next = _updateInPlayCard(
      state,
      seat,
      from,
      (card) => card.copyWith(attachedEnergy: card.attachedEnergy - 1),
    );
    final board = next.boardOf(seat);
    return next.withBoard(
      seat,
      board.copyWith(
        energyDeck: board.energyDeck + (detaches ? 0 : 1),
        activeEnergy:
            board.activeEnergy - (from == ReturnEnergyEffect.active ? 1 : 0),
        restedEnergy:
            board.restedEnergy -
            (from == ReturnEnergyEffect.rested ? 1 : 0) +
            (detaches ? 1 : 0),
      ),
    );
  }

  /// [state] with [count] more Energy on the card [targetId] of [seat].
  GameState _attached(
    GameState state,
    PlayerSeat controller,
    PlayerSeat seat,
    String targetId,
    int count,
  ) => _appendLog(
    _updateInPlayCard(
      state,
      seat,
      targetId,
      (card) => card.copyWith(attachedEnergy: card.attachedEnergy + count),
    ),
    actor: controller,
    type: 'energyAttached',
    kind: 'energy',
    targetInstanceIds: [targetId],
    message:
        '${controller.name.toUpperCase()} attached $count '
        '${catalog.words.energy} to '
        '${catalog.require(state.findInPlay(targetId)!.$2.cardId).nameWithId}.',
    explainsEnergy: true,
  );

  /// After the card [id] got Energy, by an effect of [effectOf] or as its player
  /// likes.
  GameState _reactToAttached(
    GameState state,
    String id, {
    PlayerSeat? effectOf,
  }) => _react(
    state,
    .onEnergyAttached,
    _Happening(seen: state, cards: {id}, effectOf: effectOf),
  );

  /// After an effect or a cost of [seat] has returned [count] of its Energy.
  GameState _reactToEnergy(
    GameState state,
    PlayerSeat seat,
    int count, {
    required PlayerSeat effectOf,
  }) => count < 1
      ? state
      : _react(
          state,
          .onEnergyReturned,
          _Happening(
            seen: state,
            cards: const {},
            effectOf: effectOf,
            whose: seat,
            count: count,
          ),
        );
}
