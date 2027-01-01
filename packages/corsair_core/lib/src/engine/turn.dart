part of '../game_engine.dart';

/// The phases of a turn and of an attack, and what they do by themselves.
extension _Turn on GameEngine {
  GameState _startTurn(
    GameState state,
    PlayerSeat active, {
    required int turnNumber,
  }) {
    var next = _withoutModifiers(
      state,
      (duration, source) => switch (duration) {
        .untilStartOfNextTurn when source == active => null,
        // This is that turn.
        .untilEndOfNextTurn when source == active => .thisTurn,
        _ => duration,
      },
    );
    // Once per turn means in each turn, also in that of the opponent.
    for (final seat in PlayerSeat.values) {
      for (final card in next.cardsInPlay(seat)) {
        if (card.usedOncePerTurnAbilityIds.isNotEmpty) {
          next = _updateInPlayCard(
            next,
            seat,
            card.instanceId,
            (c) => c.copyWith(usedOncePerTurnAbilityIds: const {}),
          );
        }
      }
    }
    next = _enterPhase(
      next.copyWith(
        turnNumber: turnNumber,
        activePlayer: active,
        handsTrashed: const {},
        remembered: const {},
      ),
      _rules.turn.start,
    );
    return _appendLog(
      next,
      actor: active,
      type: 'turnStarted',
      kind: 'turn',
      message:
          "Turn $turnNumber started. It is ${active.name.toUpperCase()}'s turn.",
    );
  }

  GameState _finishTurn(GameState state) {
    final active = state.activePlayer;
    for (final seat in [active, active.opponent]) {
      if (state.boardOf(seat).deck.isEmpty &&
          _emptyDeckOf(state, seat) == .losesAtEndOfTurn) {
        return _deckOut(state, seat);
      }
    }
    final next = _withoutModifiers(
      state,
      (duration, source) => switch (duration) {
        .thisTurn || .thisBattle => null,
        .untilEndOfOpponentTurn => source == active ? duration : null,
        .untilStartOfNextTurn || .untilEndOfNextTurn || .continuous => duration,
      },
    );
    onTurnEnded?.call(next);
    return _startTurn(
      next.copyWith(clearNextTurnOf: true),
      next.nextTurnOf ?? active.opponent,
      turnNumber: next.turnNumber + 1,
    );
  }

  /// [state] with only what still lasts: [left] says how long, or `null`.
  GameState _withoutModifiers(
    GameState state,
    ModifierDuration? Function(ModifierDuration duration, PlayerSeat source)
    left,
  ) => state.copyWith(
    powerModifiers: [
      for (final m in state.powerModifiers)
        if (left(m.duration, m.sourceSeat) case final d?) m.lasting(d),
    ],
    costModifiers: [
      for (final m in state.costModifiers)
        if (left(m.duration, m.sourceSeat) case final d?) m.lasting(d),
    ],
    keywordModifiers: [
      for (final m in state.keywordModifiers)
        // Those last until the refresh in which they count.
        if (m.keyword == .staysRested || m.keyword == .energyStaysRested)
          m
        else if (left(m.duration, m.sourceSeat) case final d?)
          m.lasting(d),
    ],
    restrictions: [
      for (final r in state.restrictions)
        if (left(r.duration, r.sourceSeat) case final d?) r.lasting(d),
    ],
  );

  /// Goes on until a player has to choose something or the match is over.
  GameState _advance(GameState state) {
    var next = state;
    var steps = state.abilitySteps;
    while (!next.isGameOver) {
      // The place of a Character makes no difference, so what the rest of the
      // effect still does to the Life comes first.
      final loser = switch (next.pendingPrompt) {
        ChooseOptionPrompt(then: _?) => null,
        _ => _withoutLife(next),
      };
      if (loser != null) {
        return _finishMatch(
          next,
          winner: loser.opponent,
          reason: .zeroLifeDamage,
          actor: loser.opponent,
          message:
              '${loser.name.toUpperCase()} ran out of ${catalog.words.life}!',
        );
      }
      if (next.pendingPrompt case final prompt?) {
        final isOnlyOrder = switch (prompt) {
          ConfirmAbilityPrompt(:final others) => others.isNotEmpty,
          ChooseOptionPrompt(:final spots) => spots != null,
          _ => false,
        };
        return _withSteps(next, isOnlyOrder ? steps : 0);
      }
      next = _writer.catchUp(next);
      if (next.unplaced.isNotEmpty) {
        next = _askForSpot(next);
      } else if (next.pendingRemovals.isNotEmpty) {
        next = _resolveRemoval(next);
      } else if (next.pendingTriggers.isNotEmpty) {
        next = ++steps < _maxSteps
            ? _resolveNextTrigger(next)
            // Such as a card that comes back from the trash whenever it is K.O.'d.
            : _appendLog(
                next.copyWith(pendingTriggers: const []),
                actor: null,
                type: 'abilitiesStopped',
                message:
                    'These abilities would start each other forever, so they '
                    'stop here.',
              );
      } else if (next.phase == .mulligan) {
        // What happens at the start of the match is done.
        next = _dealHands(next);
      } else if (next.battle?.isOver ?? false) {
        next = _cleanupBattle(next);
      } else if ((next.battle?.remainingLeaderDamage ?? 0) > 0) {
        next = _takeNextLife(next);
      } else {
        final (phase, done) = _phaseOf(next);
        if (_meet(next, phase, done) case final met?) {
          next = met;
        } else if (done < phase.auto.length) {
          final point = PhasePoint(phase.id, stepsDone: done + 1);
          next = _runStep(_withPoint(next, point), phase.auto[done]);
        } else if (_waitsForPlayer(next, phase)) {
          return _withSteps(next, 0);
        } else {
          next = _leavePhase(next);
        }
      }
    }
    return next;
  }

  GameState _withSteps(GameState state, int steps) =>
      state.abilitySteps == steps ? state : state.copyWith(abilitySteps: steps);

  /// The player who has lost because their Life is gone, if the rules say so.
  PlayerSeat? _withoutLife(GameState state) =>
      _rules.lifeLoss == .atZero && state.turnNumber > 0
      ? [
          state.activePlayer.opponent,
          state.activePlayer,
        ].where((seat) => state.boardOf(seat).life.isEmpty).firstOrNull
      : null;

  /// The phase that the attack or else the turn is in, and how many of its
  /// steps are done.
  (RulesPhase, int) _phaseOf(GameState state) {
    final battle = state.battle;
    final graph = battle == null ? _rules.turn : _rules.attack;
    final point = battle == null ? state.turnPoint : battle.point;
    if (graph.phases[point?.id] case final phase?) {
      return (phase, point!.stepsDone);
    }
    final phase = graph.phases.values.firstWhere(
      (phase) => switch (battle?.step) {
        null => phase.actions.isNotEmpty,
        .block => phase.actions.contains(RulesAction.block),
        .counter => phase.actions.contains(RulesAction.counter),
        .attack || .damage => phase.auto.any((s) => s.kind == .dealDamage),
      },
    );
    return (phase, phase.actions.isEmpty ? 0 : phase.auto.length);
  }

  /// [state] once the abilities about a battle have seen who is in it, or
  /// `null` if they have, or if that can still change by a block.
  GameState? _meet(GameState state, RulesPhase phase, int done) {
    final battle = state.battle;
    if (battle == null ||
        battle.metTargets.contains(battle.targetInstanceId) ||
        !catalog.triggersInUse.contains(AbilityTrigger.onBattle) ||
        !(phase.actions.contains(RulesAction.counter) &&
                _rules.attack.isLastToAct(phase)) &&
            (done == phase.auto.length ||
                phase.auto[done].kind != .dealDamage)) {
      return null;
    }
    return _enqueueTriggers(
      state.copyWith(
        battle: battle.copyWith(
          metTargets: {...battle.metTargets, battle.targetInstanceId},
        ),
      ),
      _collectBattleTriggers(state, .onBattle, state),
    );
  }

  /// The abilities with [timing] of the two cards in battle, as they were when
  /// the match was as in [seen].
  List<PendingTrigger> _collectBattleTriggers(
    GameState state,
    AbilityTrigger timing,
    GameState seen,
  ) {
    final battle = state.battle!;
    return [
      for (final id in [battle.attackerInstanceId, battle.targetInstanceId])
        if (state.findInPlay(id) case (final seat, final card))
          ..._collectCardTriggers(
            state,
            seat,
            card,
            timing,
            _Happening(
              seen: seen,
              cards: {battle.opposite(id)!},
              inBattle: true,
            ),
          ),
    ];
  }

  GameState _withPoint(GameState state, PhasePoint point) =>
      state.battle == null
      ? state.copyWith(turnPoint: point)
      : state.copyWith(battle: state.battle!.copyWith(point: point));

  bool _waitsForPlayer(GameState state, RulesPhase phase) {
    final battle = state.battle;
    if (battle == null || !phase.actions.contains(RulesAction.block)) {
      return phase.actions.isNotEmpty && !state.turnEnding;
    }
    return !battle.blockerUsed &&
        _eligibleBlockers(
          state,
          state.boardOf(battle.defenderSeat),
          battle,
        ).isNotEmpty;
  }

  GameState _enterPhase(GameState state, String id) {
    final point = PhasePoint(id);
    if (state.battle case final battle?) {
      final actions = _rules.attack.phases[id]!.actions;
      return state.copyWith(
        battle: battle.copyWith(
          point: point,
          step: actions.contains(RulesAction.block)
              ? .block
              : actions.contains(RulesAction.counter)
              ? .counter
              : .attack,
        ),
      );
    }
    final phase = _rules.turn.phases[id]!;
    bool isDue(PendingTrigger t) =>
        phase.actions.isNotEmpty && t.controller == state.activePlayer.opponent;
    return state.copyWith(
      turnPoint: point,
      pendingTriggers: [
        ...state.pendingTriggers,
        ...state.atOpponentsMain.where(isDue),
      ],
      atOpponentsMain: [
        for (final t in state.atOpponentsMain)
          if (!isDue(t)) t,
      ],
      phase: phase.actions.isNotEmpty
          ? .main
          : switch (phase.auto.firstOrNull) {
              RulesStep(kind: .draw) => .draw,
              RulesStep(kind: .gainEnergy) => .energy,
              RulesStep(kind: .discardDownTo) ||
              RulesStep(trigger: .endOfTurn) => .end,
              _ => .refresh,
            },
    );
  }

  /// Where the current phase leads.
  String _exitOf(GameState state) =>
      _phaseOf(state).$1.exits
          .firstWhere((exit) => _holds(state, exit.when))
          .to;

  bool _holds(GameState state, List<AbilityCondition> conditions) =>
      state.conditionsMet(
        state.activePlayer,
        conditions,
        catalog,
        sourceInstanceId: state.boardOf(state.activePlayer).leader.instanceId,
      );

  GameState _leavePhase(GameState state) {
    final battle = state.battle;
    // An attack ends early if the attacker or its target has left play. After
    // a phase in which the defender acts, that waits for the next one, because
    // stored matches were played that way.
    if (battle != null &&
        _phaseOf(state).$1.actions.isEmpty &&
        (state.findInPlay(battle.attackerInstanceId) == null ||
            state.findInPlay(battle.targetInstanceId) == null)) {
      return _endBattle(state);
    }
    final to = state.turnEnding ? finishPhase : _exitOf(state);
    if (to != finishPhase) {
      return _enterPhase(state, to);
    }
    if (battle == null && state.atEndOfTurn.isNotEmpty) {
      final active = state.activePlayer;
      return state.copyWith(
        atEndOfTurn: const [],
        turnEnding: true,
        pendingTriggers: [
          ...state.atEndOfTurn.where((t) => t.controller == active),
          ...state.atEndOfTurn.where((t) => t.controller != active),
        ],
      );
    }
    return battle == null
        ? _finishTurn(state.copyWith(turnEnding: false))
        : _endBattle(state);
  }

  GameState _runStep(GameState state, RulesStep step) {
    if (!_holds(state, step.when)) {
      return state;
    }
    final active = state.activePlayer;
    final board = state.boardOf(active);
    switch (step.kind) {
      case .readyCards:
        CardInstance ready(CardInstance card) =>
            card.rested && !state.hasKeyword(card, .staysRested, catalog)
            ? card.copyWith(rested: false)
            : card;
        final ids = {for (final c in state.cardsInPlay(active)) c.instanceId};
        return state
            .withBoard(
              active,
              board.copyWith(
                leader: ready(board.leader),
                characters: [for (final c in board.characters) ready(c)],
                stage: switch (board.stage) {
                  final stage? => ready(stage),
                  null => null,
                },
              ),
            )
            .copyWith(
              keywordModifiers: [
                for (final m in state.keywordModifiers)
                  if (m.keyword != .staysRested ||
                      !ids.contains(m.targetInstanceId))
                    m,
              ],
            );
      case .returnEnergy:
        final attached = [
          board.leader,
          ...board.characters,
        ].fold(0, (sum, c) => sum + c.attachedEnergy);
        final kept = state.energyKeptRested(active);
        final refreshed = state.withBoard(
          active,
          board.copyWith(
            leader: board.leader.copyWith(attachedEnergy: 0),
            characters: [
              for (final c in board.characters) c.copyWith(attachedEnergy: 0),
            ],
            activeEnergy:
                board.activeEnergy + board.restedEnergy - kept + attached,
            restedEnergy: kept,
          ),
        );
        if (kept == 0 &&
            !state.keywordModifiers.any(
              (m) => m.keyword == .energyStaysRested,
            )) {
          return refreshed;
        }
        final next = refreshed.copyWith(
          keywordModifiers: [
            for (final m in state.keywordModifiers)
              if (m.keyword != .energyStaysRested ||
                  m.targetInstanceId != board.leader.instanceId)
                m,
          ],
        );
        return kept == 0
            ? next
            : _appendLog(
                next,
                actor: active,
                type: 'energyKeptRested',
                kind: 'energy',
                message:
                    '$kept ${catalog.words.energy} of '
                    '${active.name.toUpperCase()} stayed rested.',
              );
      case .draw:
        return _drawCards(state, active, step.count);
      case .gainEnergy:
        final added = min(step.count, board.energyDeck);
        if (added == 0) {
          return state;
        }
        // Asked before there is more.
        final toLeader = state.leaderHas(active, .takesNewEnergy, catalog)
            ? 1
            : 0;
        final next = _appendLog(
          state.withBoard(
            active,
            board.copyWith(
              activeEnergy: board.activeEnergy + added - toLeader,
              energyDeck: board.energyDeck - added,
              leader: board.leader.copyWith(
                attachedEnergy: board.leader.attachedEnergy + toLeader,
              ),
            ),
          ),
          actor: active,
          type: 'energyGained',
          kind: 'energy',
          message:
              '${active.name.toUpperCase()} gained $added '
              '${catalog.words.energy}'
              '${toLeader == 0 ? '' : ', and $toLeader of it went to ${catalog.require(board.leader.cardId).nameWithId}'}'
              '.',
          explainsEnergy: true,
        );
        return toLeader == 0
            ? next
            : _reactToAttached(next, board.leader.instanceId);
      case .discardDownTo:
        return _executeEffectQueue(
          state,
          controller: active,
          sourceInstanceId: board.leader.instanceId,
          abilityId: _byTheRules,
          effects: [
            DrawThenTrashEffect(
              drawCount: 0,
              trashCount: max(0, board.hand.length - step.count),
            ),
          ],
        );
      case .trigger:
        final battle = state.battle;
        if (battle == null) {
          return _enqueueTriggers(
            state,
            _collectBoardTriggers(
              state,
              step.trigger == .endOfOpponentTurn ? active.opponent : active,
              step.trigger!,
            ),
          );
        }
        final attacker = state.findInPlay(battle.attackerInstanceId)?.$2;
        return attacker == null
            ? state
            : step.trigger == .onOpponentAttack
            ? _enqueueTriggers(state, [
                for (final (timing, card) in [
                  (AbilityTrigger.onOpponentAttack, attacker.instanceId),
                  (AbilityTrigger.onAttacked, battle.targetInstanceId),
                ])
                  ..._collectBoardTriggers(
                    state,
                    battle.defenderSeat,
                    timing,
                    _Happening(seen: state, cards: {card}),
                  ),
              ])
            : _enqueueTriggers(
                state,
                _collectBoardTriggers(
                  state,
                  active,
                  step.trigger!,
                  _Happening(seen: state, cards: {attacker.instanceId}),
                ),
              );
      case .dealDamage:
        return _dealDamage(state);
    }
  }
}

/// The most that can happen without a choice of a player. Real matches need a
/// few dozen steps at once.
const _maxSteps = 1000;
