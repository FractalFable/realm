part of '../game_engine.dart';

/// Life cards: dealing, losing, and turning them.
extension _Life on GameEngine {
  GameState _dealInitialLife(GameState state, PlayerSeat seat) {
    final board = state.boardOf(seat);
    final leaderDef = catalog.require(board.leader.cardId);
    final lifeCount = _rules.lifeAmount ?? leaderDef.life!;
    final lifeCards = board.deck.sublist(0, lifeCount);
    final remainingDeck = board.deck.sublist(lifeCount);
    return state.withBoard(
      seat,
      // What came into play before may have put some there.
      board.copyWith(deck: remainingDeck, life: [...board.life, ...lifeCards]),
    );
  }

  CardDestination _handFromLife(
    GameState state,
    PlayerSeat seat,
    CardInstance card,
  ) => card.faceUp
      ? catalog.handFromFaceUpLife(
          catalog.require(state.boardOf(seat).leader.cardId),
        )
      : .hand;

  GameState _takeNextLife(GameState state) {
    final battle = state.battle!;
    GameState afterDamage(GameState next) => _react(
      next,
      .onAttackDamage,
      _Happening(
        seen: next,
        cards: {battle.attackerInstanceId},
        inBattle: true,
      ),
    );
    final defenderBoard = state.boardOf(battle.defenderSeat);
    if (defenderBoard.life.isEmpty) {
      return afterDamage(
        state.copyWith(battle: battle.copyWith(remainingLeaderDamage: 0)),
      );
    }

    final top = defenderBoard.life.first;
    final to = _handFromLife(state, battle.defenderSeat, top);
    // It stays face up for as long as that says where it goes.
    final topLife = to == .hand ? top.copyWith(faceUp: false) : top;
    final remainingLife = defenderBoard.life.sublist(1);
    final attackerFound = state.findInPlay(battle.attackerInstanceId);
    final hasBanish =
        attackerFound != null &&
        state.hasKeyword(attackerFound.$2, .banish, catalog);

    var next = state
        .withBoard(
          battle.defenderSeat,
          defenderBoard.copyWith(life: remainingLife),
        )
        .copyWith(
          battle: battle.copyWith(
            remainingLeaderDamage: battle.remainingLeaderDamage - 1,
          ),
        );
    next = _reactToLifeLost(state, next, [topLife], inBattle: true);
    next = _reactToDamage(next, battle.defenderSeat);
    if (battle.remainingLeaderDamage == 1) {
      next = afterDamage(next);
    }

    if (hasBanish) {
      final b = next.boardOf(battle.defenderSeat);
      next = next.withBoard(
        battle.defenderSeat,
        b.copyWith(
          trash: [
            ...b.trash,
            ..._faceDown([topLife]),
          ],
        ),
      );
      next = _appendLog(
        next,
        actor: battle.attackerSeat,
        type: 'lifeBanished',
        kind: 'damage',
        sourceInstanceId: battle.attackerInstanceId,
        targetInstanceIds: [defenderBoard.leader.instanceId],
        message:
            '${battle.defenderSeat.name.toUpperCase()} lost 1 ${catalog.words.life} to [${catalog.words.keyword(.banish)}]: '
            '${catalog.of(topLife).nameWithId} went to ${catalog.words.trash}.',
        explained: {topLife.instanceId},
      );
      return next;
    }

    final lifeDef = catalog.of(topLife);
    if (lifeDef.abilitiesFor(.lifeTrigger).isNotEmpty) {
      next = _appendLog(
        next,
        actor: battle.defenderSeat,
        type: 'lifeTriggerRevealed',
        kind: 'damage',
        sourceInstanceId: battle.attackerInstanceId,
        targetInstanceIds: [defenderBoard.leader.instanceId],
        message:
            '${battle.defenderSeat.name.toUpperCase()} took 1 ${catalog.words.life} and may use its '
            '[${catalog.words.trigger}].',
        hidden:
            '${battle.defenderSeat.name.toUpperCase()} took 1 ${catalog.words.life}: '
            '${lifeDef.nameWithId}. Its [${catalog.words.trigger}] can be used.',
        hiddenFor: battle.defenderSeat,
        explained: {topLife.instanceId},
      );
      return next.copyWith(
        pendingPrompt: LifeTriggerPrompt(
          player: battle.defenderSeat,
          lifeCard: top,
        ),
      );
    }

    final b = next.boardOf(battle.defenderSeat);
    next = next.withBoard(battle.defenderSeat, _put(b, top, to));
    next = _appendLog(
      next,
      actor: battle.defenderSeat,
      type: 'lifeTaken',
      kind: 'damage',
      sourceInstanceId: battle.attackerInstanceId,
      targetInstanceIds: [defenderBoard.leader.instanceId],
      message:
          '${battle.defenderSeat.name.toUpperCase()} took 1 ${catalog.words.life} into ${_nameOf(to)}'
          '${to == .hand ? '' : ': ${lifeDef.nameWithId}'}.',
      hidden: to == .hand
          ? '${battle.defenderSeat.name.toUpperCase()} took 1 '
                '${catalog.words.life} into hand: ${lifeDef.nameWithId}.'
          : null,
      hiddenFor: battle.defenderSeat,
      explained: {topLife.instanceId},
    );
    return to == .hand ? _reactToLifeInHand(next, battle.defenderSeat) : next;
  }

  GameState _turnLife(
    GameState state,
    PlayerSeat seat,
    int count, {
    required bool faceUp,
    bool bottom = false,
  }) {
    final board = state.boardOf(seat);
    final length = board.life.length;
    return state.withBoard(
      seat,
      board.copyWith(
        life: [
          for (final (i, card) in board.life.indexed)
            if (bottom ? i >= length - count : i < count)
              card.copyWith(faceUp: faceUp)
            else
              card,
        ],
      ),
    );
  }

  GameState _reactToLifeLost(
    GameState before,
    GameState after,
    List<CardInstance> cards, {
    PlayerSeat? effectOf,
    bool inBattle = false,
  }) {
    final ids = {for (final card in cards) card.instanceId};
    var next = after;
    for (final seat in PlayerSeat.values) {
      final board = before.boardOf(seat);
      if (board.life.any((card) => ids.contains(card.instanceId))) {
        // Both players see what is remembered, so it names the Leader and not
        // the Life card.
        next = _remember(next, .lifeLost, seat, board.leader);
      }
    }
    return _react(
      next,
      .onLifeLost,
      _Happening(
        seen: before,
        cards: ids,
        effectOf: effectOf,
        inBattle: inBattle,
      ),
    );
  }

  /// After [seat] has taken one damage, by an attack or by an effect of
  /// [effectOf].
  GameState _reactToDamage(
    GameState state,
    PlayerSeat seat, {
    PlayerSeat? effectOf,
  }) => _react(
    state,
    .onDamage,
    _Happening(
      seen: state,
      cards: const {},
      effectOf: effectOf,
      inBattle: effectOf == null,
      whose: seat,
    ),
  );

  /// After a Life card of [seat] has come to the hand. The other abilities
  /// about lost Life do not wait for that.
  GameState _reactToLifeInHand(
    GameState state,
    PlayerSeat seat, {
    PlayerSeat? effectOf,
  }) => _react(
    state,
    .onLifeLost,
    _Happening(
      seen: state,
      cards: const {},
      effectOf: effectOf,
      inBattle: effectOf == null,
      toHandOf: seat,
    ),
  );

  /// Whether [card] is played by its own life trigger.
  bool _isLifeTrigger(
    CardInstance card,
    String sourceInstanceId,
    String abilityId,
  ) =>
      card.instanceId == sourceInstanceId &&
      catalog
          .require(card.cardId)
          .abilities
          .any((a) => a.id == abilityId && a.trigger == .lifeTrigger);
}

MoveCardsEffect _fromOwnLife(
  int count,
  CardDestination to, {
  required bool orBottom,
}) => MoveCardsEffect(
  target: const TargetFilter(owner: .self, zone: .life),
  to: to,
  maxTargets: count,
  minTargets: count,
  orBottom: orBottom,
);

/// From which ends of the Life cards [count] can be turned: `true` stands for
/// the bottom.
List<bool> _turnable(
  BoardView board,
  int count, {
  required bool faceUp,
  required bool orBottom,
}) {
  final life = board.lifeFaceUp;
  return [
    if (life.length >= count)
      for (final bottom in [false, if (orBottom && life.length > count) true])
        if (!(bottom ? life.skip(life.length - count) : life.take(count))
            .contains(faceUp))
          bottom,
  ];
}

List<CardInstance> _faceDown(List<CardInstance> cards) => [
  for (final card in cards) card.copyWith(faceUp: false),
];
