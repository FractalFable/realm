import 'dart:math';

import 'package:meta/meta.dart';

import 'ability.dart';
import 'card_catalog.dart';
import 'deck.dart';
import 'game_rules.dart';
import 'game_state.dart';
import 'match_log_writer.dart';
import 'match_rules.dart';
import 'match_terms.dart';
import 'rng.dart';

/// Machine-readable category of rule rejection returned by [GameEngine].
enum RuleErrorCode {
  invalidDeck,
  matchAlreadyOver,
  notYourTurn,
  wrongPhase,
  promptRequired,
  invalidPromptResponse,
  cardNotFound,
  insufficientEnergy,
  boardFull,
  cannotAttackNow,
  invalidAttackTarget,
  invalidBlocker,
  invalidCounter,
  abilityUnavailable,
  invalidTarget,
}

/// Structured rule rejection returned without throwing.
@immutable
class const RuleError({
  required final RuleErrorCode code,
  required final String message,
}) {
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is RuleError && other.code == code && other.message == message);

  @override
  int get hashCode => Object.hash(code, message);

  @override
  String toString() => 'RuleError($code: $message)';
}

/// Pure-Dart result union for [GameEngine] operations.
@immutable
sealed class EngineResult<T> {
  const EngineResult();

  /// Whether this result succeeded.
  bool get isOk => this is EngineOk<T>;

  /// Returns the success value or `null`.
  T? get valueOrNull => switch (this) {
    EngineOk(:final value) => value,
    EngineErr() => null,
  };

  /// Returns the error or `null`.
  RuleError? get errorOrNull => switch (this) {
    EngineOk() => null,
    EngineErr(:final error) => error,
  };
}

/// Successful [EngineResult].
@immutable
final class const EngineOk<T>(final T value) extends EngineResult<T>;

/// Failed [EngineResult].
@immutable
final class const EngineErr<T>(final RuleError error) extends EngineResult<T>;

/// Wire-serializable player action submitted to [GameEngine.applyAction].
@immutable
sealed class GameAction {
  const GameAction();

  /// Decodes a [GameAction] from JSON.
  factory GameAction.fromJson(Map<String, Object?> json) =>
      switch (json['kind'] as String?) {
        'chooseTurnOrder' => ChooseTurnOrderAction(
          goFirst: json['goFirst']! as bool,
        ),
        'mulligan' => MulliganAction(keepHand: json['keepHand']! as bool),
        'attachEnergy' || 'attachDon' => AttachEnergyAction(
          targetInstanceId: json['targetInstanceId']! as String,
          amount: (json['amount'] as int?) ?? 1,
        ),
        'playCard' => PlayCardAction(
          handInstanceId: json['handInstanceId']! as String,
          trashCharacterInstanceId: json['trashCharacterInstanceId'] as String?,
        ),
        'activateAbility' => ActivateAbilityAction(
          sourceInstanceId: json['sourceInstanceId']! as String,
          abilityId: json['abilityId']! as String,
        ),
        'declareAttack' => DeclareAttackAction(
          attackerInstanceId: json['attackerInstanceId']! as String,
          targetInstanceId: json['targetInstanceId']! as String,
        ),
        'declareBlocker' => DeclareBlockerAction(
          blockerInstanceId: json['blockerInstanceId'] as String?,
        ),
        'playCounter' => PlayCounterCardAction(
          handInstanceId: json['handInstanceId']! as String,
        ),
        'passCounter' => const PassCounterStepAction(),
        'resolveLifeTrigger' => ResolveLifeTriggerAction(
          activateTrigger: json['activateTrigger']! as bool,
        ),
        'selectTargets' => SelectTargetsAction(
          targetInstanceIds: [
            for (final id in json['targetInstanceIds']! as List<Object?>)
              id! as String,
          ],
        ),
        'selectRevealed' => SelectRevealedCardAction(
          chosenInstanceId: json['chosenInstanceId'] as String?,
        ),
        'confirmAbility' => ConfirmAbilityAction(use: json['use']! as bool),
        'chooseOption' => ChooseOptionAction(json['index']! as int),
        'arrangeCards' => ArrangeCardsAction(
          top: _idsOf(json['top']),
          bottom: _idsOf(json['bottom']),
        ),
        'endMainPhase' => const EndMainPhaseAction(),
        'concede' => const ConcedeAction(),
        final other => throw ArgumentError.value(
          other,
          'kind',
          'Unknown GameAction kind.',
        ),
      };

  /// Encodes this action to JSON.
  Map<String, Object?> toJson();
}

/// Decides whether the roll winner goes first or second.
@immutable
final class const ChooseTurnOrderAction({required final bool goFirst})
    extends GameAction {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'chooseTurnOrder',
    'goFirst': goFirst,
  };
}

/// Keeps or redraws the opening 5-card hand.
@immutable
final class const MulliganAction({required final bool keepHand})
    extends GameAction {
  @override
  Map<String, Object?> toJson() => {'kind': 'mulligan', 'keepHand': keepHand};
}

/// Attaches [amount] active Energy cards to [targetInstanceId].
@immutable
final class const AttachEnergyAction({
  required final String targetInstanceId,
  final int amount = 1,
}) extends GameAction {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'attachEnergy',
    'targetInstanceId': targetInstanceId,
    'amount': amount,
  };
}

/// Plays a Character, Event, or Stage from hand.
///
/// When playing a Character onto a full 5-Character board, supply
/// [trashCharacterInstanceId] to trash one existing Character simultaneously.
@immutable
final class const PlayCardAction({
  required final String handInstanceId,
  final String? trashCharacterInstanceId,
}) extends GameAction {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'playCard',
    'handInstanceId': handInstanceId,
    if (trashCharacterInstanceId != null)
      'trashCharacterInstanceId': trashCharacterInstanceId,
  };
}

/// Activates an `[Activate: Main]` ability on [sourceInstanceId].
@immutable
final class const ActivateAbilityAction({
  required final String sourceInstanceId,
  required final String abilityId,
}) extends GameAction {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'activateAbility',
    'sourceInstanceId': sourceInstanceId,
    'abilityId': abilityId,
  };
}

/// Declares an attack with [attackerInstanceId] targeting [targetInstanceId].
@immutable
final class const DeclareAttackAction({
  required final String attackerInstanceId,
  required final String targetInstanceId,
}) extends GameAction {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'declareAttack',
    'attackerInstanceId': attackerInstanceId,
    'targetInstanceId': targetInstanceId,
  };
}

/// Declares a `[Blocker]` (`blockerInstanceId != null`) or declines to block.
@immutable
final class const DeclareBlockerAction({final String? blockerInstanceId})
    extends GameAction {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'declareBlocker',
    if (blockerInstanceId != null) 'blockerInstanceId': blockerInstanceId,
  };
}

/// Plays a Character Counter or `[Counter]` Event from hand during Counter Step.
@immutable
final class const PlayCounterCardAction({required final String handInstanceId})
    extends GameAction {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'playCounter',
    'handInstanceId': handInstanceId,
  };
}

/// Finishes the Counter Step and proceeds to the Damage Step.
@immutable
final class const PassCounterStepAction() extends GameAction {
  @override
  Map<String, Object?> toJson() => {'kind': 'passCounter'};
}

/// Chooses whether to activate a Life card's `[Trigger]` or add it to hand.
@immutable
final class const ResolveLifeTriggerAction({
  required final bool activateTrigger,
}) extends GameAction {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'resolveLifeTrigger',
    'activateTrigger': activateTrigger,
  };
}

/// Answers a [SelectTargetsPrompt] with chosen card instance IDs.
@immutable
final class SelectTargetsAction extends GameAction {
  /// Creates a [SelectTargetsAction].
  SelectTargetsAction({required List<String> targetInstanceIds})
    : targetInstanceIds = List.unmodifiable(targetInstanceIds);

  /// Selected target card instance IDs.
  final List<String> targetInstanceIds;

  @override
  Map<String, Object?> toJson() => {
    'kind': 'selectTargets',
    'targetInstanceIds': targetInstanceIds,
  };
}

/// Answers a [SelectFromRevealedPrompt] (`null` = take nothing).
@immutable
final class const SelectRevealedCardAction({final String? chosenInstanceId})
    extends GameAction {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'selectRevealed',
    if (chosenInstanceId != null) 'chosenInstanceId': chosenInstanceId,
  };
}

/// Uses an optional ability that waits for an answer, or not.
@immutable
final class const ConfirmAbilityAction({required final bool use})
    extends GameAction {
  @override
  Map<String, Object?> toJson() => {'kind': 'confirmAbility', 'use': use};
}

/// Picks one of the labels of a [ChooseOptionPrompt].
@immutable
final class const ChooseOptionAction(final int index) extends GameAction {
  @override
  Map<String, Object?> toJson() => {'kind': 'chooseOption', 'index': index};
}

List<String> _idsOf(Object? raw) => [
  for (final id in raw! as List<Object?>) id! as String,
];

/// Answers an [ArrangeCardsPrompt] with every card in one of the lists.
@immutable
final class const ArrangeCardsAction({
  /// The cards for the top. The first is the top card.
  required final List<String> top,

  /// The cards for the bottom. The last is the bottom card.
  final List<String> bottom = const [],
}) extends GameAction {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'arrangeCards',
    'top': top,
    'bottom': bottom,
  };
}

/// Ends the Main Phase and passes the turn to the opponent.
@immutable
final class const EndMainPhaseAction() extends GameAction {
  @override
  Map<String, Object?> toJson() => {'kind': 'endMainPhase'};
}

/// Immediately concedes the match.
@immutable
final class const ConcedeAction() extends GameAction {
  @override
  Map<String, Object?> toJson() => {'kind': 'concede'};
}

/// Pure, deterministic Corsair card battle rules engine shared by server and client.
class const GameEngine(
  final CardCatalog catalog, {

  /// Whether [GameState.log] grows. Matches that nobody looks at are faster
  /// without it.
  final bool writesLog = true,
}) {
  GameRules get _rules => catalog.rules;

  MatchLogWriter get _writer => MatchLogWriter(catalog);

  /// Creates a freshly shuffled match ready for turn-order selection.
  ///
  /// Decks have to be legal unless [terms] say otherwise.
  EngineResult<GameState> createMatch({
    required String matchId,
    required DeckList p1Deck,
    required DeckList p2Deck,
    required int seed,
    MatchTerms terms = .standard,
  }) {
    final validate = terms.freeDecks ? validateFreeDeck : validateDeck;
    final p1Issues = validate(p1Deck, catalog);
    if (p1Issues.isNotEmpty) {
      return EngineErr(
        RuleError(
          code: .invalidDeck,
          message: 'P1 deck invalid: ${p1Issues.first.message}',
        ),
      );
    }
    final p2Issues = validate(p2Deck, catalog);
    if (p2Issues.isNotEmpty) {
      return EngineErr(
        RuleError(
          code: .invalidDeck,
          message: 'P2 deck invalid: ${p2Issues.first.message}',
        ),
      );
    }

    for (final (deck, seat) in [(p1Deck, terms.p1), (p2Deck, terms.p2)]) {
      final leader = catalog.require(deck.leaderId);
      final dealt = seat.extraCards + _rules.dealt(leader.life!);
      if (seat.extraCards < 0 ||
          seat.extraEnergy < 0 ||
          seat.moreEnergy < 0 ||
          seat.extraEnergy > catalog.energyOf(leader) + seat.moreEnergy ||
          dealt >= deck.mainDeckCount) {
        return const EngineErr(
          RuleError(
            code: .invalidDeck,
            message: 'The head start does not fit the deck.',
          ),
        );
      }
    }

    var rng = SeededRng(seed);
    final (rollWinnerIdx, rng1) = rng.nextInt(2);
    rng = rng1;
    final decider = rollWinnerIdx == 0 ? PlayerSeat.p1 : PlayerSeat.p2;

    final p1Leader = CardInstance(
      instanceId: 'p1_leader',
      cardId: p1Deck.leaderId,
    );
    final p2Leader = CardInstance(
      instanceId: 'p2_leader',
      cardId: p2Deck.leaderId,
    );

    final (p1ShuffledIds, rng2) = rng.shuffle(p1Deck.expandMainDeck());
    rng = rng2;
    final p1Shuffled = [
      for (var i = 0; i < p1ShuffledIds.length; i++)
        CardInstance(instanceId: 'p1_$i', cardId: p1ShuffledIds[i]),
    ];

    final (p2ShuffledIds, rng3) = rng.shuffle(p2Deck.expandMainDeck());
    rng = rng3;
    final p2Shuffled = [
      for (var i = 0; i < p2ShuffledIds.length; i++)
        CardInstance(instanceId: 'p2_$i', cardId: p2ShuffledIds[i]),
    ];

    final state = GameState(
      matchId: matchId,
      turnNumber: 0,
      firstPlayer: decider,
      activePlayer: decider,
      phase: .chooseTurnOrder,
      p1: PlayerBoardState(
        seat: .p1,
        leader: p1Leader,
        characters: const [],
        activeEnergy: terms.p1.extraEnergy,
        restedEnergy: 0,
        energyDeck:
            catalog.energyOf(catalog.require(p1Deck.leaderId)) +
            terms.p1.moreEnergy -
            terms.p1.extraEnergy,
        deck: p1Shuffled.sublist(terms.p1.extraCards),
        hand: p1Shuffled.sublist(0, terms.p1.extraCards),
        life: const [],
        trash: const [],
      ),
      p2: PlayerBoardState(
        seat: .p2,
        leader: p2Leader,
        characters: const [],
        activeEnergy: terms.p2.extraEnergy,
        restedEnergy: 0,
        energyDeck:
            catalog.energyOf(catalog.require(p2Deck.leaderId)) +
            terms.p2.moreEnergy -
            terms.p2.extraEnergy,
        deck: p2Shuffled.sublist(terms.p2.extraCards),
        hand: p2Shuffled.sublist(0, terms.p2.extraCards),
        life: const [],
        trash: const [],
      ),
      pendingPrompt: ChooseTurnOrderPrompt(player: decider),
      rngState: rng.state,
      sequence: 0,
      log: [
        GameLogEntry(
          sequence: 0,
          turnNumber: 0,
          actor: decider,
          type: 'matchStarted',
          kind: 'matchLifecycle',
          message:
              '${decider.name.toUpperCase()} won the roll and may choose who goes first.',
        ),
      ],
    );
    return EngineOk(
      _rules.choosesTurnOrder
          ? state
          : _logged(
              state,
              (state) => _advance(_startWith(state, decider, first: decider)),
            ),
    );
  }

  /// Validates and applies [action] by [actor] to [state], returning a new
  /// immutable [GameState] or a structured [RuleError].
  EngineResult<GameState> applyAction(
    GameState state,
    PlayerSeat actor,
    GameAction action,
  ) {
    final marked = writesLog ? _writer.begin(state) : state;
    return switch (_apply(marked, actor, action)) {
      EngineOk(:final value) => EngineOk(_finishLog(_advance(value))),
      final refused => refused,
    };
  }

  /// What [change] makes of [state], with a log if this engine writes one.
  GameState _logged(
    GameState state,
    GameState Function(GameState state) change,
  ) => _finishLog(change(writesLog ? _writer.begin(state) : state));

  GameState _finishLog(GameState state) =>
      state.mark == null ? state : _writer.end(_writer.catchUp(state));

  EngineResult<GameState> _apply(
    GameState state,
    PlayerSeat actor,
    GameAction action,
  ) {
    if (state.isGameOver) {
      return const EngineErr(
        RuleError(code: .matchAlreadyOver, message: 'Match is already over.'),
      );
    }

    if (action is ConcedeAction) {
      final next = _bumpSeq(state);
      return EngineOk(
        _finishMatch(
          next,
          winner: actor.opponent,
          reason: .concede,
          actor: actor,
          message: '${actor.name.toUpperCase()} conceded.',
        ),
      );
    }

    final prompt = state.pendingPrompt;
    if (prompt != null) {
      return _applyPromptAction(state, actor, prompt, action);
    }

    if (state.battle != null) {
      return _applyBattleAction(state, actor, state.battle!, action);
    }

    if (state.phase != .main) {
      return EngineErr(
        RuleError(
          code: .wrongPhase,
          message:
              'Actions are not permitted during phase ${state.phase.name}.',
        ),
      );
    }
    if (actor != state.activePlayer) {
      return const EngineErr(
        RuleError(code: .notYourTurn, message: 'It is not your turn.'),
      );
    }

    final (phase, _) = _phaseOf(state);
    final kind = switch (action) {
      AttachEnergyAction() => RulesAction.attach,
      PlayCardAction() => RulesAction.play,
      ActivateAbilityAction() => RulesAction.activate,
      DeclareAttackAction() => RulesAction.attack,
      _ => null,
    };
    if (kind != null && !phase.actions.contains(kind)) {
      return EngineErr(
        RuleError(
          code: .wrongPhase,
          message: 'That cannot be done in the phase ${phase.name}.',
        ),
      );
    }
    return switch (action) {
      AttachEnergyAction() => _applyAttachEnergy(state, actor, action),
      PlayCardAction() => _applyPlayCard(state, actor, action),
      ActivateAbilityAction() => _applyActivateAbility(state, actor, action),
      DeclareAttackAction() => _applyDeclareAttack(state, actor, action),
      EndMainPhaseAction() => EngineOk(_leavePhase(_bumpSeq(state))),
      _ => const EngineErr(
        RuleError(
          code: .wrongPhase,
          message: 'That action cannot be taken during Main Phase.',
        ),
      ),
    };
  }

  /// Enumerates representative legal actions for [actor] in [state] (used for
  /// UI highlighting, AI bots, and deterministic fuzz tests).
  List<GameAction> legalActions(GameState state, PlayerSeat actor) {
    if (state.isGameOver) {
      return const [];
    }
    final prompt = state.pendingPrompt;
    if (prompt != null) {
      if (prompt.player != actor) {
        return const [];
      }
      return switch (prompt) {
        ChooseTurnOrderPrompt() => const [
          ChooseTurnOrderAction(goFirst: true),
          ChooseTurnOrderAction(goFirst: false),
        ],
        MulliganPrompt() => const [
          MulliganAction(keepHand: true),
          MulliganAction(keepHand: false),
        ],
        LifeTriggerPrompt() => const [
          ResolveLifeTriggerAction(activateTrigger: true),
          ResolveLifeTriggerAction(activateTrigger: false),
        ],
        ConfirmAbilityPrompt() => const [
          ConfirmAbilityAction(use: true),
          ConfirmAbilityAction(use: false),
        ],
        ChooseOptionPrompt(:final labels) => [
          for (var i = 0; i < labels.length; i++) ChooseOptionAction(i),
        ],
        final ArrangeCardsPrompt prompt => _arrangements(prompt),
        SelectFromRevealedPrompt(:final eligibleInstanceIds) => [
          for (final id in eligibleInstanceIds)
            SelectRevealedCardAction(chosenInstanceId: id),
          const SelectRevealedCardAction(),
        ],
        SelectTargetsPrompt(
          :final candidateInstanceIds,
          :final minTargets,
          :final maxTargets,
        ) =>
          [
            if (minTargets == 0)
              SelectTargetsAction(targetInstanceIds: const []),
            if (minTargets <= 1 && maxTargets >= 1)
              for (final id in candidateInstanceIds)
                SelectTargetsAction(targetInstanceIds: [id]),
            if (minTargets > 1 && candidateInstanceIds.length >= minTargets)
              ..._targetCombinations(
                candidateInstanceIds,
                minTargets,
                limit: 12,
              ).map((ids) => SelectTargetsAction(targetInstanceIds: ids)),
          ],
      };
    }

    final battle = state.battle;
    if (battle != null) {
      if (battle.defenderSeat != actor) {
        return const [];
      }
      final defenderBoard = state.boardOf(actor);
      if (battle.step == .block) {
        final blockers = _eligibleBlockers(state, defenderBoard, battle);
        return [
          for (final blocker in blockers)
            DeclareBlockerAction(blockerInstanceId: blocker.instanceId),
          const DeclareBlockerAction(),
        ];
      }
      if (battle.step == .counter) {
        final actions = <GameAction>[];
        for (final card in defenderBoard.hand) {
          final def = catalog.require(card.cardId);
          if (state.counterOf(card, catalog) > 0) {
            actions.add(PlayCounterCardAction(handInstanceId: card.instanceId));
          } else if (def.type == .event &&
              def.abilitiesFor(.counter).isNotEmpty &&
              defenderBoard.activeEnergy >=
                  state.effectiveCost(card, catalog)) {
            actions.add(PlayCounterCardAction(handInstanceId: card.instanceId));
          }
        }
        actions.add(const PassCounterStepAction());
        return actions;
      }
      return const [];
    }

    if (state.phase != .main || state.activePlayer != actor) {
      return const [];
    }

    final board = state.boardOf(actor);
    final opp = state.boardOf(actor.opponent);
    final actions = <GameAction>[];
    final allowed = _phaseOf(state).$1.actions;

    // Play cards from hand
    for (final card
        in allowed.contains(RulesAction.play)
            ? board.hand
            : const <CardInstance>[]) {
      final def = catalog.require(card.cardId);
      final cost = state.effectiveCost(card, catalog);
      if (board.activeEnergy < cost ||
          !state.mayPlay(actor, card, catalog, fromHand: true)) {
        continue;
      }
      if (def.type == .event) {
        if (def.abilitiesFor(.onPlay).isNotEmpty) {
          actions.add(PlayCardAction(handInstanceId: card.instanceId));
        }
      } else if (def.type == .stage) {
        actions.add(PlayCardAction(handInstanceId: card.instanceId));
      } else if (def.type == .character) {
        if (board.characters.length < _rules.maxCharacters) {
          actions.add(PlayCardAction(handInstanceId: card.instanceId));
        } else if (_rules.fullBoard == .replace) {
          for (final existing in board.characters) {
            actions.add(
              PlayCardAction(
                handInstanceId: card.instanceId,
                trashCharacterInstanceId: existing.instanceId,
              ),
            );
          }
        }
      }
    }

    // Attach 1 active Energy
    if (allowed.contains(RulesAction.attach) && board.activeEnergy > 0) {
      actions.add(
        AttachEnergyAction(targetInstanceId: board.leader.instanceId),
      );
      for (final char in board.characters) {
        actions.add(AttachEnergyAction(targetInstanceId: char.instanceId));
      }
    }

    // Activate [Activate: Main] abilities
    for (final card
        in allowed.contains(RulesAction.activate)
            ? state.cardsInPlay(actor)
            : const <CardInstance>[]) {
      final def = catalog.require(card.cardId);
      for (final ability in def.abilitiesFor(.activateMain)) {
        if (_canActivateAbility(state, actor, card, ability) == null) {
          actions.add(
            ActivateAbilityAction(
              sourceInstanceId: card.instanceId,
              abilityId: ability.id,
            ),
          );
        }
      }
    }

    // Declare attacks
    if (allowed.contains(RulesAction.attack)) {
      for (final card in [board.leader, ...board.characters]) {
        if (!state.canAttack(card, catalog)) {
          continue;
        }
        for (final target in [opp.leader, ...opp.characters]) {
          if (state.canBeAttacked(target, catalog, attacker: card)) {
            actions.add(
              DeclareAttackAction(
                attackerInstanceId: card.instanceId,
                targetInstanceId: target.instanceId,
              ),
            );
          }
        }
      }
    }

    actions.add(const EndMainPhaseAction());
    return actions;
  }

  // ---------------------------------------------------------------------------
  // Prompt handling
  // ---------------------------------------------------------------------------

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
        ConfirmAbilityPrompt(:final trigger),
        ConfirmAbilityAction(:final use),
      ) =>
        EngineOk(
          use
              ? _resolveTrigger(
                  _bumpSeq(state).copyWith(clearPrompt: true),
                  trigger,
                )
              : _declined(_bumpSeq(state).copyWith(clearPrompt: true), trigger),
        ),
      (
        ChooseOptionPrompt(
          :final labels,
          :final controller,
          :final sourceInstanceId,
          :final abilityId,
          :final options,
          :final remainingEffects,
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
              hidden: '${actor.name.toUpperCase()} chose "${labels[index]}".',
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
      _ => const EngineErr(
        RuleError(
          code: .promptRequired,
          message: 'You must resolve the active prompt first.',
        ),
      ),
    };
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
          .withBoard(actor, board.copyWith(deck: remainingDeck, hand: newHand))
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
    final def = catalog.require(lifeCard.cardId);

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
        next.copyWith(pendingTriggers: [...triggers, ...next.pendingTriggers]),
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
        costOf: (ids) => _costOf(state, ids),
      ),
      WithTargetEffect(:final effects) => withChosen(
        effects,
        chosenIds,
        cost: _costOf(state, chosenIds),
      ),
      PayOrMoreEffect(:final cost) => [cost.paidWith(chosenIds)],
      MoveCardsEffect(:final to) when to.ends != null => effect.eachOf(
        chosenIds,
      ),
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
            ? withPaid(prompt.remainingEffects, chosenIds.length)
            : prompt.remainingEffects,
      ],
    );
    return EngineOk(next);
  }

  /// Some of the many answers: every split of up to five cards into top and
  /// bottom, and every card as the top one.
  static List<ArrangeCardsAction> _arrangements(ArrangeCardsPrompt prompt) {
    final ids = [for (final card in prompt.cards) card.instanceId];
    final splits = !prompt.toBottom
        ? 1
        : ids.length <= 5
        ? 1 << ids.length
        : 2;
    bool goesDown(int split, int i) =>
        ids.length <= 5 ? split & (1 << i) != 0 : split == 1;
    return [
      for (var split = 0; split < splits; split++)
        ArrangeCardsAction(
          top: [
            for (final (i, id) in ids.indexed)
              if (!goesDown(split, i)) id,
          ],
          bottom: [
            for (final (i, id) in ids.indexed)
              if (goesDown(split, i)) id,
          ],
        ),
      for (final id in ids.skip(1))
        ArrangeCardsAction(top: [id, ...ids.where((other) => other != id)]),
    ];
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
        !prompt.toBottom && arranged.bottom.isNotEmpty) {
      return const EngineErr(
        RuleError(
          code: .invalidPromptResponse,
          message: 'Every card needs one place.',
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
          '${prompt.owner.name.toUpperCase()}. From the top: '
          '${arranged.top.isEmpty ? 'nothing' : _namesOf([for (final id in arranged.top) byId[id]!])}'
          '${arranged.bottom.isEmpty ? '' : '. At the bottom: ${_namesOf([for (final id in arranged.bottom) byId[id]!])}'}.',
      hiddenFor: prompt.player,
    );
    return done(next);
  }

  EngineResult<GameState> _resolveSelectRevealed(
    GameState state,
    PlayerSeat actor,
    SelectFromRevealedPrompt prompt,
    String? chosenInstanceId,
  ) {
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
    final effects = [
      if (picked != null && search != null && search.play)
        PlayCardEffect(
          target: const TargetFilter(owner: .self, zone: .deckTop),
          chosenId: picked.instanceId,
          rested: search.rested,
        ),
      ...prompt.remainingEffects,
    ];
    final coming = [?picked, ...board.hand]
        .where(
          (card) =>
              catalog.require(card.cardId).type == .character &&
              effects.any(
                (e) => e is PlayCardEffect && e.chosenId == card.instanceId,
              ),
        )
        .length;
    final eligible = [
      for (final card in others)
        if (prompt.eligibleInstanceIds.contains(card.instanceId) &&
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
    final goesOn =
        picked != null && prompt.picksLeft > 1 && eligible.isNotEmpty;
    final rest = goesOn ? const <CardInstance>[] : others;
    final to = search?.rest ?? .deckBottom;
    final toHand = search == null || search.to == .hand;
    next = next.withBoard(
      actor,
      board.copyWith(
        hand: picked == null || !toHand ? board.hand : [...board.hand, picked],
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
    final name = picked == null
        ? ''
        : catalog.require(picked.cardId).nameWithId;
    final intoLife = !toHand && search.to.isLife;
    // The opponent does not see which one goes face down to Life.
    final isSecret = picked != null && intoLife && !search.faceUp;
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
    String resolved(String card) =>
        '${actor.name.toUpperCase()} '
        '${picked == null
            ? 'took none of them'
            : intoLife
            ? 'added $card to ${catalog.words.life}'
            : !toHand
            ? 'put $card into ${catalog.words.trash}'
            : 'revealed $card${search != null && search.play ? '' : ' and added it to hand'}'}'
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
      message: resolved(isSecret ? 'a card' : name),
      hidden: isSecret ? resolved(name) : null,
      hiddenFor: actor,
      explained: {
        ?picked?.instanceId,
        if (to != .trash)
          for (final card in rest) card.instanceId,
      },
    );
    if (goesOn) {
      return EngineOk(
        next.copyWith(
          pendingPrompt: SelectFromRevealedPrompt(
            player: actor,
            sourceInstanceId: prompt.sourceInstanceId,
            revealedCards: others,
            eligibleInstanceIds: eligible,
            picksLeft: prompt.picksLeft - 1,
            search: search,
            remainingEffects: effects,
          ),
        ),
      );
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
      abilityId: 'search',
      effects: [
        ...effects.take(played),
        if (to == .deckTopOrBottom && rest.isNotEmpty)
          ArrangeCardsEffect(count: rest.length),
        ...effects.skip(played),
      ],
    );
    return EngineOk(next);
  }

  // ---------------------------------------------------------------------------
  // Turn Lifecycle
  // ---------------------------------------------------------------------------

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
        // That one lasts until the refresh in which it counts.
        if (m.keyword == .staysRested)
          m
        else if (left(m.duration, m.sourceSeat) case final d?)
          m.lasting(d),
    ],
    restrictions: [
      for (final r in state.restrictions)
        if (left(r.duration, r.sourceSeat) case final d?) r.lasting(d),
    ],
  );

  // ---------------------------------------------------------------------------
  // The state machine: phases of the turn, and of an attack within it
  // ---------------------------------------------------------------------------

  /// The most that can happen without a choice of a player. Real matches need a
  /// few dozen steps at once.
  static const _maxSteps = 1000;

  /// Goes on until a player has to choose something or the match is over.
  GameState _advance(GameState state) {
    var next = state;
    var steps = 0;
    while (!next.isGameOver) {
      if (_withoutLife(next) case final loser?) {
        return _finishMatch(
          next,
          winner: loser.opponent,
          reason: .zeroLifeDamage,
          actor: loser.opponent,
          message:
              '${loser.name.toUpperCase()} ran out of ${catalog.words.life}!',
        );
      }
      if (next.pendingPrompt != null) {
        return next;
      }
      next = _writer.catchUp(next);
      if (next.pendingRemovals.isNotEmpty) {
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
          return next;
        } else {
          next = _leavePhase(next);
        }
      }
    }
    return next;
  }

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
    return state.copyWith(
      turnPoint: point,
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
        return state.withBoard(
          active,
          board.copyWith(
            leader: board.leader.copyWith(attachedEnergy: 0),
            characters: [
              for (final c in board.characters) c.copyWith(attachedEnergy: 0),
            ],
            activeEnergy: board.activeEnergy + board.restedEnergy + attached,
            restedEnergy: 0,
          ),
        );
      case .draw:
        return _drawCards(state, active, step.count);
      case .gainEnergy:
        final added = min(step.count, board.energyDeck);
        if (added == 0) {
          return state;
        }
        return _appendLog(
          state.withBoard(
            active,
            board.copyWith(
              activeEnergy: board.activeEnergy + added,
              energyDeck: board.energyDeck - added,
            ),
          ),
          actor: active,
          type: 'energyGained',
          kind: 'energy',
          message:
              '${active.name.toUpperCase()} gained $added '
              '${catalog.words.energy}.',
          explainsEnergy: true,
        );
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

  // ---------------------------------------------------------------------------
  // Main Phase Actions
  // ---------------------------------------------------------------------------

  EngineResult<GameState> _applyAttachEnergy(
    GameState state,
    PlayerSeat actor,
    AttachEnergyAction action,
  ) {
    if (action.amount <= 0) {
      return const EngineErr(
        RuleError(
          code: .insufficientEnergy,
          message: 'Must attach at least 1 Energy.',
        ),
      );
    }
    final board = state.boardOf(actor);
    if (board.activeEnergy < action.amount) {
      return const EngineErr(
        RuleError(
          code: .insufficientEnergy,
          message: 'Not enough active Energy to attach.',
        ),
      );
    }

    if (board.leader.instanceId == action.targetInstanceId) {
      var next = _bumpSeq(state).withBoard(
        actor,
        board.copyWith(
          activeEnergy: board.activeEnergy - action.amount,
          leader: board.leader.copyWith(
            attachedEnergy: board.leader.attachedEnergy + action.amount,
          ),
        ),
      );
      next = _appendLog(
        next,
        actor: actor,
        type: 'energyAttached',
        kind: 'energy',
        targetInstanceIds: [board.leader.instanceId],
        message:
            '${actor.name.toUpperCase()} attached ${action.amount} '
            '${catalog.words.energy} to ${catalog.require(board.leader.cardId).nameWithId}'
            '${_powerNow(next, board.leader.instanceId)}.',
        explainsEnergy: true,
      );
      return EngineOk(_reactToAttached(next, action.targetInstanceId));
    }

    final idx = board.characters.indexWhere(
      (c) => c.instanceId == action.targetInstanceId,
    );
    if (idx == -1) {
      return const EngineErr(
        RuleError(
          code: .cardNotFound,
          message: 'Target Leader or Character not found on your board.',
        ),
      );
    }
    final updatedChars = List<CardInstance>.of(board.characters);
    final target = updatedChars[idx];
    updatedChars[idx] = target.copyWith(
      attachedEnergy: target.attachedEnergy + action.amount,
    );
    var next = _bumpSeq(state).withBoard(
      actor,
      board.copyWith(
        activeEnergy: board.activeEnergy - action.amount,
        characters: updatedChars,
      ),
    );
    next = _appendLog(
      next,
      actor: actor,
      type: 'energyAttached',
      kind: 'energy',
      targetInstanceIds: [target.instanceId],
      message:
          '${actor.name.toUpperCase()} attached ${action.amount} '
          '${catalog.words.energy} to ${catalog.require(target.cardId).nameWithId}'
          '${_powerNow(next, target.instanceId)}.',
      explainsEnergy: true,
    );
    return EngineOk(_reactToAttached(next, target.instanceId));
  }

  EngineResult<GameState> _applyPlayCard(
    GameState state,
    PlayerSeat actor,
    PlayCardAction action,
  ) {
    final board = state.boardOf(actor);
    final handIdx = board.hand.indexWhere(
      (c) => c.instanceId == action.handInstanceId,
    );
    if (handIdx == -1) {
      return const EngineErr(
        RuleError(code: .cardNotFound, message: 'Card not found in hand.'),
      );
    }

    final card = board.hand[handIdx];
    final def = catalog.require(card.cardId);
    if (!state.mayPlay(actor, card, catalog, fromHand: true)) {
      return EngineErr(
        RuleError(
          code: .abilityUnavailable,
          message: 'An effect keeps you from playing ${def.nameWithId} now.',
        ),
      );
    }
    final cost = state.effectiveCost(card, catalog);
    if (board.activeEnergy < cost) {
      return EngineErr(
        RuleError(
          code: .insufficientEnergy,
          message: 'Need $cost active Energy to play ${def.nameWithId}.',
        ),
      );
    }

    final remainingHand = List<CardInstance>.of(board.hand)..removeAt(handIdx);
    var updatedBoard = board.copyWith(
      activeEnergy: board.activeEnergy - cost,
      restedEnergy: board.restedEnergy + cost,
      hand: remainingHand,
    );

    if (def.type == .character) {
      final chars = List<CardInstance>.of(updatedBoard.characters);
      final trash = List<CardInstance>.of(updatedBoard.trash);
      var restedEnergy = updatedBoard.restedEnergy;

      if (chars.length >= _rules.maxCharacters) {
        final trashId = action.trashCharacterInstanceId;
        if (trashId == null || _rules.fullBoard == .refuse) {
          return EngineErr(
            RuleError(
              code: .boardFull,
              message:
                  'Character area is full (${_rules.maxCharacters})'
                  '${_rules.fullBoard == .replace ? '; choose a Character to trash.' : '.'}',
            ),
          );
        }
        final trashIdx = chars.indexWhere((c) => c.instanceId == trashId);
        if (trashIdx == -1) {
          return const EngineErr(
            RuleError(
              code: .cardNotFound,
              message: 'Overflow Character to trash was not found in play.',
            ),
          );
        }
        final removed = chars.removeAt(trashIdx);
        restedEnergy += removed.attachedEnergy;
        trash.add(removed.copyWith(attachedEnergy: 0, rested: false));
      } else if (action.trashCharacterInstanceId != null) {
        return const EngineErr(
          RuleError(
            code: .invalidTarget,
            message: 'Cannot overflow-trash when Character area is not full.',
          ),
        );
      }

      chars.add(card.copyWith(turnPlayed: state.turnNumber, rested: false));
      updatedBoard = updatedBoard.copyWith(
        characters: chars,
        trash: trash,
        restedEnergy: restedEnergy,
      );
    } else if (def.type == .stage) {
      final trash = List<CardInstance>.of(updatedBoard.trash);
      if (updatedBoard.stage != null) {
        trash.add(updatedBoard.stage!.copyWith(rested: false));
      }
      updatedBoard = updatedBoard.copyWith(
        stage: card.copyWith(turnPlayed: state.turnNumber, rested: false),
        trash: trash,
      );
    } else if (def.type == .event) {
      if (def.abilitiesFor(.onPlay).isEmpty) {
        return EngineErr(
          RuleError(
            code: .wrongPhase,
            message: '${def.nameWithId} is a Counter-only Event.',
          ),
        );
      }
      updatedBoard = updatedBoard.copyWith(
        trash: [...updatedBoard.trash, card],
      );
    } else {
      return const EngineErr(
        RuleError(
          code: .cardNotFound,
          message: 'Leaders cannot be played from hand.',
        ),
      );
    }

    var next = _bumpSeq(state).withBoard(actor, updatedBoard);
    next = _appendLog(
      next,
      actor: actor,
      type: 'cardPlayed',
      kind: 'play',
      sourceInstanceId: card.instanceId,
      targetInstanceIds: [
        if (action.trashCharacterInstanceId != null)
          action.trashCharacterInstanceId!,
      ],
      message:
          '${actor.name.toUpperCase()} played ${def.nameWithId} for $cost ${catalog.words.energy}.',
      explained: {card.instanceId},
      explainsEnergy: true,
    );

    // Resolve [On Play] / [Main] abilities on the played card via the trigger queue.
    next = _asNewCard(next, card);
    next = _reactToLeaving(state, next);
    // It was not there yet when it got its room.
    next = next.copyWith(
      pendingTriggers: [
        for (final t in next.pendingTriggers)
          if (t.trigger != .onCharacterLeft ||
              t.sourceInstanceId != card.instanceId)
            t,
      ],
    );
    return EngineOk(_reactToPlay(next, actor, card, from: .hand));
  }

  EngineResult<GameState> _applyActivateAbility(
    GameState state,
    PlayerSeat actor,
    ActivateAbilityAction action,
  ) {
    final found = state.findInPlay(action.sourceInstanceId);
    if (found == null || found.$1 != actor) {
      return const EngineErr(
        RuleError(
          code: .cardNotFound,
          message: 'Source card not found on your board.',
        ),
      );
    }
    final card = found.$2;
    final def = catalog.require(card.cardId);
    CardAbility? ability;
    for (final candidate in def.abilitiesFor(.activateMain)) {
      if (candidate.id == action.abilityId) {
        ability = candidate;
        break;
      }
    }
    if (ability == null) {
      return const EngineErr(
        RuleError(
          code: .abilityUnavailable,
          message: 'Matching [Activate: Main] ability not found.',
        ),
      );
    }
    final refusal = _canActivateAbility(state, actor, card, ability);
    if (refusal != null) {
      return EngineErr(refusal);
    }

    var next = _bumpSeq(state);
    if (ability.oncePerTurn) {
      next = _updateInPlayCard(
        next,
        actor,
        card.instanceId,
        (c) => c.copyWith(
          usedOncePerTurnAbilityIds: {
            ...c.usedOncePerTurnAbilityIds,
            ability!.id,
          },
        ),
      );
    }
    final chosen = _chosenCosts(next, actor, card, ability.costs);
    next = _payCosts(next, actor, card, ability.costs);
    next = _appendLog(
      next,
      actor: actor,
      type: 'abilityActivated',
      kind: 'ability',
      sourceInstanceId: card.instanceId,
      message:
          '${actor.name.toUpperCase()} used '
          '${_abilityNameOf(ability.trigger)} of ${def.nameWithId}.',
      abilityId: ability.id,
    );
    next = _executeEffectQueue(
      next,
      controller: actor,
      sourceInstanceId: card.instanceId,
      abilityId: ability.id,
      effects: [...chosen, ...ability.effects],
    );
    return EngineOk(next);
  }

  /// Whether [seat] could use [ability] of [card] now, if it were its turn to
  /// act. Works on what one player sees of a match, too.
  bool canActivate(
    MatchView view,
    PlayerSeat seat,
    CardInstance card,
    CardAbility ability,
  ) => whyNotActivate(view, seat, card, ability) == null;

  /// Why [canActivate] says no, or `null` if it says yes.
  RuleError? whyNotActivate(
    MatchView view,
    PlayerSeat seat,
    CardInstance card,
    CardAbility ability,
  ) => _canActivateAbility(view, seat, card, ability);

  RuleError? _canActivateAbility(
    MatchView state,
    PlayerSeat actor,
    CardInstance card,
    CardAbility ability,
  ) {
    if (state.hasKeyword(card, .silenced, catalog)) {
      return const RuleError(
        code: .abilityUnavailable,
        message: 'An effect has turned off the abilities of this card.',
      );
    }
    if (card.attachedEnergy < ability.energyRequired) {
      return RuleError(
        code: .insufficientEnergy,
        message: 'Requires [Energy x${ability.energyRequired}] attached.',
      );
    }
    if (ability.oncePerTurn &&
        card.usedOncePerTurnAbilityIds.contains(ability.id)) {
      return const RuleError(
        code: .abilityUnavailable,
        message: 'This [Once Per Turn] ability was already used this turn.',
      );
    }
    if (!state.conditionsMet(
      actor,
      ability.conditions,
      catalog,
      sourceInstanceId: card.instanceId,
    )) {
      return const RuleError(
        code: .abilityUnavailable,
        message: 'Ability conditions are not met.',
      );
    }
    return _canPayCosts(state, actor, card, ability.costs);
  }

  // ---------------------------------------------------------------------------
  // Battle Engine
  // ---------------------------------------------------------------------------

  EngineResult<GameState> _applyDeclareAttack(
    GameState state,
    PlayerSeat actor,
    DeclareAttackAction action,
  ) {
    if (state.turnNumber < _rules.firstAttackTurn) {
      return EngineErr(
        RuleError(
          code: .cannotAttackNow,
          message: 'No attacks before turn ${_rules.firstAttackTurn}.',
        ),
      );
    }
    final board = state.boardOf(actor);
    final opp = state.boardOf(actor.opponent);

    CardInstance? attacker;
    if (board.leader.instanceId == action.attackerInstanceId) {
      attacker = board.leader;
    } else {
      for (final char in board.characters) {
        if (char.instanceId == action.attackerInstanceId) {
          attacker = char;
          break;
        }
      }
    }
    if (attacker == null) {
      return const EngineErr(
        RuleError(code: .cardNotFound, message: 'Attacker not found on board.'),
      );
    }
    if (attacker.rested) {
      return const EngineErr(
        RuleError(
          code: .cannotAttackNow,
          message: 'Rested cards cannot attack.',
        ),
      );
    }
    final attackerDef = catalog.require(attacker.cardId);
    if (attackerDef.type == .character &&
        state.waitsToAttack(attacker, catalog)) {
      return const EngineErr(
        RuleError(
          code: .cannotAttackNow,
          message:
              'Characters cannot attack on the turn played without [Rush].',
        ),
      );
    }
    if (!state.canAttack(attacker, catalog)) {
      return EngineErr(
        RuleError(
          code: .cannotAttackNow,
          message: 'An effect keeps ${attackerDef.nameWithId} from attacking.',
        ),
      );
    }

    CardInstance? target;
    for (final card in [opp.leader, ...opp.characters]) {
      if (card.instanceId == action.targetInstanceId) {
        target = card;
      }
    }
    if (target == null) {
      return const EngineErr(
        RuleError(
          code: .invalidAttackTarget,
          message: 'Attack target not found on opponent board.',
        ),
      );
    }
    if (!state.canBeAttacked(target, catalog, attacker: attacker)) {
      return EngineErr(
        RuleError(
          code: .invalidAttackTarget,
          message:
              'Cannot attack ${target == opp.leader
                  ? 'the Leader'
                  : target.rested
                  ? 'a rested Character'
                  : 'an active Character'}.',
        ),
      );
    }

    var next = _bumpSeq(state);
    next = _rest(next, actor, attacker.instanceId);
    next = next.copyWith(
      battle: ActiveBattle(
        attackerSeat: actor,
        attackerInstanceId: attacker.instanceId,
        defenderSeat: actor.opponent,
        targetInstanceId: target.instanceId,
        step: .attack,
      ),
    );
    next = _appendLog(
      next,
      actor: actor,
      type: 'attackDeclared',
      kind: 'attack',
      sourceInstanceId: attacker.instanceId,
      targetInstanceIds: [target.instanceId],
      message:
          "${actor.name.toUpperCase()} attacked ${actor.opponent.name.toUpperCase()}'s "
          '${_withPower(next, target.instanceId)} with '
          '${_withPower(next, attacker.instanceId)}.',
      explained: {attacker.instanceId},
    );

    return EngineOk(_enterPhase(next, _rules.attack.start));
  }

  List<CardInstance> _eligibleBlockers(
    GameState state,
    PlayerBoardState defenderBoard,
    ActiveBattle battle,
  ) {
    final attacker = state.findInPlay(battle.attackerInstanceId)?.$2;
    if (attacker != null && state.hasKeyword(attacker, .evasive, catalog)) {
      return const [];
    }
    return [
      for (final char in defenderBoard.characters)
        if (char.instanceId != battle.targetInstanceId &&
            state.canBlock(char, catalog))
          char,
    ];
  }

  EngineResult<GameState> _applyBattleAction(
    GameState state,
    PlayerSeat actor,
    ActiveBattle battle,
    GameAction action,
  ) {
    if (actor != battle.defenderSeat) {
      return const EngineErr(
        RuleError(
          code: .notYourTurn,
          message: 'Only the defending player may act during this battle step.',
        ),
      );
    }

    if (battle.step == .block) {
      if (action is! DeclareBlockerAction) {
        return const EngineErr(
          RuleError(
            code: .wrongPhase,
            message: 'Declare a Blocker or pass during Block Step.',
          ),
        );
      }
      var next = _bumpSeq(state);
      final blockerId = action.blockerInstanceId;
      if (blockerId == null) {
        return EngineOk(_leavePhase(next));
      }
      final defenderBoard = next.boardOf(actor);
      final eligible = _eligibleBlockers(next, defenderBoard, battle);
      CardInstance? blocker;
      for (final candidate in eligible) {
        if (candidate.instanceId == blockerId) {
          blocker = candidate;
          break;
        }
      }
      if (blocker == null) {
        return const EngineErr(
          RuleError(
            code: .invalidBlocker,
            message: 'Chosen card is not an active eligible [Blocker].',
          ),
        );
      }
      next = _rest(next, actor, blocker.instanceId);
      next = next.copyWith(
        battle: battle.copyWith(
          targetInstanceId: blocker.instanceId,
          blockerUsed: true,
        ),
      );
      next = _appendLog(
        next,
        actor: actor,
        type: 'blockerDeclared',
        kind: 'block',
        sourceInstanceId: blocker.instanceId,
        targetInstanceIds: [battle.attackerInstanceId],
        message:
            '${actor.name.toUpperCase()} blocked with '
            '${_withPower(next, blocker.instanceId)}.',
        explained: {blocker.instanceId},
      );

      final blockTriggers = _collectCardTriggers(
        next,
        actor,
        blocker,
        .onBlock,
      );
      return EngineOk(
        _react(
          _enqueueTriggers(next, blockTriggers),
          .onBlockerUsed,
          _Happening(seen: next, cards: {blocker.instanceId}),
        ),
      );
    }

    if (battle.step == .counter) {
      if (action is PassCounterStepAction) {
        return EngineOk(_leavePhase(_bumpSeq(state)));
      }
      if (action is! PlayCounterCardAction) {
        return const EngineErr(
          RuleError(
            code: .wrongPhase,
            message: 'Play a Counter card or pass Counter Step.',
          ),
        );
      }
      final defenderBoard = state.boardOf(actor);
      final idx = defenderBoard.hand.indexWhere(
        (c) => c.instanceId == action.handInstanceId,
      );
      if (idx == -1) {
        return const EngineErr(
          RuleError(code: .cardNotFound, message: 'Counter card not in hand.'),
        );
      }
      final card = defenderBoard.hand[idx];
      final def = catalog.require(card.cardId);

      // Character Counter (+1000 / +2000 from hand)
      final counter = state.counterOf(card, catalog);
      if (def.type == .character || counter > 0) {
        if (counter <= 0) {
          return EngineErr(
            RuleError(
              code: .invalidCounter,
              message: '${def.nameWithId} has no Counter value.',
            ),
          );
        }
        final remainingHand = List<CardInstance>.of(defenderBoard.hand)
          ..removeAt(idx);
        var next = _bumpSeq(state)
            .withBoard(
              actor,
              defenderBoard.copyWith(
                hand: remainingHand,
                trash: [...defenderBoard.trash, card],
              ),
            )
            .copyWith(
              battle: battle.copyWith(
                counterPowerBonus: battle.counterPowerBonus + counter,
              ),
            );
        next = _appendLog(
          next,
          actor: actor,
          type: 'counterPlayed',
          kind: 'counter',
          sourceInstanceId: card.instanceId,
          targetInstanceIds: [battle.targetInstanceId],
          message:
              '${actor.name.toUpperCase()} countered with ${def.nameWithId} '
              '(+$counter)${_powerNow(next, battle.targetInstanceId)}.',
          explained: {card.instanceId},
        );
        return EngineOk(next);
      }

      // Counter Event (pays active Energy and runs counter ability)
      if (def.type == .event && def.abilitiesFor(.counter).isNotEmpty) {
        final cost = state.effectiveCost(card, catalog);
        if (defenderBoard.activeEnergy < cost) {
          return EngineErr(
            RuleError(
              code: .insufficientEnergy,
              message:
                  'Need $cost active Energy to play Counter Event ${def.nameWithId}.',
            ),
          );
        }
        final ability = def.abilitiesFor(.counter).first;
        final remainingHand = List<CardInstance>.of(defenderBoard.hand)
          ..removeAt(idx);
        var next = _bumpSeq(state).withBoard(
          actor,
          defenderBoard.copyWith(
            activeEnergy: defenderBoard.activeEnergy - cost,
            restedEnergy: defenderBoard.restedEnergy + cost,
            hand: remainingHand,
            trash: [...defenderBoard.trash, card],
          ),
        );
        next = _appendLog(
          next,
          actor: actor,
          type: 'counterEventPlayed',
          kind: 'counter',
          sourceInstanceId: card.instanceId,
          targetInstanceIds: [battle.targetInstanceId],
          message:
              '${actor.name.toUpperCase()} played the '
              '[${catalog.words.counter}] ${def.nameWithId} for $cost ${catalog.words.energy}.',
          explained: {card.instanceId},
          explainsEnergy: true,
        );
        if (next.conditionsMet(
              actor,
              ability.conditions,
              catalog,
              sourceInstanceId: card.instanceId,
            ) &&
            _canPayCosts(next, actor, card, ability.costs) == null) {
          final chosen = _chosenCosts(next, actor, card, ability.costs);
          next = _payCosts(next, actor, card, ability.costs);
          next = _executeEffectQueue(
            next,
            controller: actor,
            sourceInstanceId: card.instanceId,
            abilityId: ability.id,
            effects: [...chosen, ...ability.effects],
          );
        }
        return EngineOk(_reactToEvent(next, card));
      }

      return EngineErr(
        RuleError(
          code: .invalidCounter,
          message: '${def.nameWithId} cannot be played during Counter Step.',
        ),
      );
    }

    return const EngineErr(
      RuleError(code: .wrongPhase, message: 'Unexpected battle step.'),
    );
  }

  /// Compares both sides of the attack, and applies the result.
  GameState _dealDamage(GameState before) {
    final state = catalog.triggersInUse.contains(AbilityTrigger.onBattleEnd)
        ? before.copyWith(battle: before.battle!.copyWith(beforeDamage: before))
        : before;
    final battle = state.battle!;
    final attackerFound = state.findInPlay(battle.attackerInstanceId);
    final targetFound = state.findInPlay(battle.targetInstanceId);
    if (attackerFound == null || targetFound == null) {
      return state;
    }
    final attacker = attackerFound.$2;
    final target = targetFound.$2;
    final attackerPower = state.effectivePower(
      battle.attackerSeat,
      attacker,
      catalog,
    );
    final defenderPower = state.effectivePower(
      battle.defenderSeat,
      target,
      catalog,
    );

    final targetDef = catalog.require(target.cardId);
    final hits =
        attackerPower > defenderPower ||
        attackerPower == defenderPower && _rules.tieHits;
    final attackerFalls =
        _rules.weakerAttackerFalls &&
        attackerPower <= defenderPower &&
        targetDef.type == .character;
    var next = state;
    if (!hits) {
      next = _appendLog(
        next,
        actor: battle.defenderSeat,
        type: 'attackBlockedOrDefended',
        kind: 'battle',
        sourceInstanceId: battle.attackerInstanceId,
        targetInstanceIds: [battle.targetInstanceId],
        message: 'The attack failed ($attackerPower against $defenderPower).',
      );
    } else {
      next = _appendLog(
        next,
        actor: battle.attackerSeat,
        type: 'attackHit',
        kind: 'battle',
        sourceInstanceId: battle.attackerInstanceId,
        targetInstanceIds: [battle.targetInstanceId],
        message: 'The attack hit ($attackerPower against $defenderPower).',
      );
    }
    if (!hits || targetDef.type == .character) {
      final fallen = [
        if (hits) target.instanceId,
        if (attackerFalls) attacker.instanceId,
      ];
      return _offerInstead(
            next,
            PendingRemoval(
              controller: battle.attackerSeat,
              sourceInstanceId: attacker.instanceId,
              abilityId: _byTheRules,
              effect: null,
              targetIds: fallen,
              leaving: fallen.toSet(),
            ),
          ) ??
          _koInBattle(next, fallen);
    }

    // Target is Opponent's Leader!
    final defenderBoard = state.boardOf(battle.defenderSeat);
    if (defenderBoard.life.isEmpty) {
      return _finishMatch(
        next,
        winner: battle.attackerSeat,
        reason: .zeroLifeDamage,
        actor: battle.attackerSeat,
        message:
            '${battle.attackerSeat.name.toUpperCase()} dealt the last damage at 0 ${catalog.words.life}!',
      );
    }

    final requestedHits = state.hasKeyword(attacker, .doubleAttack, catalog)
        ? 2
        : 1;
    return next.copyWith(
      battle: battle.copyWith(
        step: .damage,
        remainingLeaderDamage: min(requestedHits, defenderBoard.life.length),
      ),
    );
  }

  /// K.O.s those of [fallen] that nothing keeps in play after an attack.
  GameState _koInBattle(GameState state, List<String> fallen) {
    final battle = state.battle!;
    var next = _koCharactersBatch(
      state,
      fallen,
      savedBy: .battleProof,
      inBattle: true,
    );
    for (final (winner, loser) in [
      (battle.attackerInstanceId, battle.targetInstanceId),
      (battle.targetInstanceId, battle.attackerInstanceId),
    ]) {
      if (fallen.contains(loser) && next.findInPlay(loser) == null) {
        next = _react(
          next,
          .onBattleKo,
          _Happening(seen: next, cards: {winner}, inBattle: true),
        );
      }
    }
    // What the fallen do comes after the attack, if nothing else does.
    final (phase, done) = _phaseOf(next);
    return done == phase.auto.length && _exitOf(next) == finishPhase
        ? _endBattle(next)
        : next;
  }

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
            '${catalog.require(topLife.cardId).nameWithId} went to ${catalog.words.trash}.',
        explained: {topLife.instanceId},
      );
      return next;
    }

    final lifeDef = catalog.require(topLife.cardId);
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
          lifeCard: topLife,
        ),
      );
    }

    final b = next.boardOf(battle.defenderSeat);
    next = next.withBoard(
      battle.defenderSeat,
      to == .hand
          ? b.copyWith(hand: [...b.hand, topLife])
          : _put(b, topLife, to),
    );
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

  /// Ends the battle, after the abilities that react to its end.
  GameState _endBattle(GameState state) {
    final battle = state.battle!;
    final triggers = switch (battle.beforeDamage) {
      final seen? => _collectBattleTriggers(state, .onBattleEnd, seen),
      null => const <PendingTrigger>[],
    };
    return triggers.isEmpty
        ? _cleanupBattle(state)
        : _enqueueTriggers(
            state.copyWith(battle: battle.copyWith(isOver: true)),
            triggers,
          );
  }

  GameState _cleanupBattle(GameState state) => _withoutModifiers(
    state.copyWith(clearBattle: true),
    (duration, _) => duration == .thisBattle ? null : duration,
  );

  // ---------------------------------------------------------------------------
  // Ability Cost & Effect Execution
  // ---------------------------------------------------------------------------

  RuleError? _canPayCosts(
    MatchView state,
    PlayerSeat actor,
    CardInstance source,
    List<AbilityCost> costs, {
    String? saves,
  }) {
    final board = state.boardOf(actor);
    var neededActiveEnergy = 0;
    var neededAnyEnergy = 0;
    var attachedEnergy = 0;
    var neededHandTrash = 0;
    var neededLife = 0;
    for (final cost in costs) {
      final step = switch (cost) {
        TakeLifeCost() => _fromOwnLife(1, .hand, orBottom: false),
        CardsCost(:final step) => step,
        _ => null,
      };
      if (step != null && _isForbidden(state, actor, source.instanceId, step)) {
        return const RuleError(
          code: .abilityUnavailable,
          message: 'Effects cannot add Life cards to the hand now.',
        );
      }
      switch (cost) {
        case RestEnergyCost(:final amount):
          neededActiveEnergy += amount;
        case RestSelfCost():
          if (source.rested) {
            return const RuleError(
              code: .abilityUnavailable,
              message: 'Card is already rested.',
            );
          }
          if (state.hasKeyword(source, .cannotBeRested, catalog)) {
            return const RuleError(
              code: .abilityUnavailable,
              message: 'An effect keeps this card from being rested.',
            );
          }
        case TrashFromHandCost(:final count, :final filter):
          neededHandTrash += count;
          if (filter != null &&
              state
                      .findTargets(
                        actor,
                        filter,
                        catalog,
                        sourceInstanceId: source.instanceId,
                      )
                      .length <
                  count) {
            return const RuleError(
              code: .abilityUnavailable,
              message: 'No matching card in hand to pay ability cost.',
            );
          }
        case ReturnEnergyCost(:final amount, activeOnly: true):
          neededActiveEnergy += amount;
        case ReturnEnergyCost(:final amount, :final isChosen):
          neededAnyEnergy += amount;
          if (isChosen) {
            attachedEnergy = [
              board.leader,
              ...board.characters,
            ].fold(0, (sum, card) => sum + card.attachedEnergy);
          }
        case CardsCost(:final step, :final count)
            when step is MoveCardsEffect && step.fromPile:
          if ((step.target.zone == .life ? board.lifeCount : board.deckCount) <
              count) {
            return const RuleError(
              code: .abilityUnavailable,
              message: 'Not enough cards on the pile to pay ability cost.',
            );
          }
        case CardsCost(:final step, :final count, :final orEnergy):
          final cards = _payable(
            state,
            actor,
            source,
            costs,
            step,
            saves: saves,
          ).length;
          if (orEnergy && cards < count) {
            neededActiveEnergy += count - cards;
          } else if (cards < count) {
            return const RuleError(
              code: .abilityUnavailable,
              message: 'Not enough matching cards to pay ability cost.',
            );
          }
        case TrashSelfCost():
          if (source.instanceId == saves) {
            return const RuleError(
              code: .abilityUnavailable,
              message: 'A card cannot be trashed to keep itself in play.',
            );
          }
          if (state.findInPlay(source.instanceId) == null) {
            return const RuleError(
              code: .cardNotFound,
              message: 'Source card is not in play.',
            );
          }
        case TakeLifeCost():
          neededLife += cost.countWith(board.lifeCount);
        case TrashLifeCost():
          neededLife += cost.countWith(board.lifeCount);
        case AttachEnergyCost(:final step):
          if (step.from == .activeEnergy && step.owner == .self) {
            neededActiveEnergy += step.count;
          }
          final targets = _attachTargets(
            state,
            actor,
            step,
            source.instanceId,
            step.count,
          );
          // A card that is trashed to pay is gone before the choice.
          if (costs.any((c) => c is TrashSelfCost)) {
            targets.remove(source.instanceId);
          }
          if (targets.isEmpty) {
            return const RuleError(
              code: .insufficientEnergy,
              message: 'Not enough Energy, or no card to attach it to.',
            );
          }
        case TurnLifeCost(:final count, :final faceUp, :final orBottom):
          if (_turnable(
            board,
            count,
            faceUp: faceUp,
            orBottom: orBottom,
          ).isEmpty) {
            return const RuleError(
              code: .abilityUnavailable,
              message: 'The top Life cards cannot be turned that way.',
            );
          }
      }
    }

    if (board.activeEnergy < neededActiveEnergy) {
      return const RuleError(
        code: .insufficientEnergy,
        message: 'Not enough active Energy to pay ability cost.',
      );
    }
    if (board.activeEnergy + board.restedEnergy + attachedEnergy <
        neededAnyEnergy) {
      return const RuleError(
        code: .insufficientEnergy,
        message: 'Not enough Energy in Cost Area for Return-Energy cost.',
      );
    }
    if (board.handCount < neededHandTrash) {
      return const RuleError(
        code: .abilityUnavailable,
        message: 'Not enough cards in hand to pay ability cost.',
      );
    }
    if (board.lifeCount < neededLife) {
      return const RuleError(
        code: .abilityUnavailable,
        message: 'Not enough Life cards to pay ability cost.',
      );
    }
    return null;
  }

  GameState _payCosts(
    GameState state,
    PlayerSeat actor,
    CardInstance source,
    List<AbilityCost> costs,
  ) {
    // What an earlier ability has moved is not about this one.
    var next = state.copyWith(moved: 0);
    // Rested Energy can still be returned, but not the other way around.
    for (final cost in [
      ...costs.whereType<RestEnergyCost>(),
      ...costs.where((cost) => cost is! RestEnergyCost),
    ]) {
      switch (cost) {
        case RestEnergyCost(:final amount, orMore: false):
          final b = next.boardOf(actor);
          next = next.withBoard(
            actor,
            b.copyWith(
              activeEnergy: b.activeEnergy - amount,
              restedEnergy: b.restedEnergy + amount,
            ),
          );
        case RestSelfCost():
          next = _rest(next, actor, source.instanceId, effectOf: actor);
        case TrashFromHandCost() ||
            CardsCost() ||
            AttachEnergyCost() ||
            RestEnergyCost(orMore: true) ||
            TurnLifeCost(orBottom: true) ||
            TakeLifeCost(orBottom: true) ||
            TrashLifeCost() ||
            ReturnEnergyCost(isChosen: true):
          break; // See [_chosenCosts].
        case ReturnEnergyCost(:final amount, :final activeOnly):
          final b = next.boardOf(actor);
          final fromRested = activeOnly ? 0 : min(amount, b.restedEnergy);
          final fromActive = amount - fromRested;
          next = next.withBoard(
            actor,
            b.copyWith(
              restedEnergy: b.restedEnergy - fromRested,
              activeEnergy: b.activeEnergy - fromActive,
              energyDeck: b.energyDeck + amount,
            ),
          );
          next = _reactToEnergy(next, actor, amount, effectOf: actor);
        case TrashSelfCost():
          final before = next;
          next = next.boardOf(actor).stage?.instanceId == source.instanceId
              ? _moveCards(next, [source.instanceId], .trash)
              : _removeCharacterToTrash(next, actor, source.instanceId);
          next = _reactToLeaving(before, next, effectOf: actor);
        case TurnLifeCost(:final count, :final faceUp):
          next = _turnLife(next, actor, count, faceUp: faceUp);
        case TakeLifeCost():
          final b = next.boardOf(actor);
          final count = cost.countWith(b.life.length);
          final taken = b.life.sublist(0, count);
          final before = next;
          next = next.withBoard(
            actor,
            _putAll(
              b.copyWith(life: b.life.sublist(count)),
              taken,
              (card) => _handFromLife(before, actor, card),
            ),
          );
          next = _reactToLifeLost(before, next, taken, effectOf: actor);
          if (taken.any((c) => _handFromLife(before, actor, c) == .hand)) {
            next = _reactToLifeInHand(next, actor, effectOf: actor);
          }
      }
    }
    return next;
  }

  /// The part of [costs] that the player has to choose, as steps before the
  /// effects.
  ///
  /// Asked before anything is paid.
  List<EffectStep> _chosenCosts(
    MatchView state,
    PlayerSeat actor,
    CardInstance source,
    List<AbilityCost> costs, {
    String? saves,
  }) {
    EffectStep fixed(CardsCost cost) {
      final ids = _payable(
        state,
        actor,
        source,
        costs,
        cost.step,
        saves: saves,
      );
      final target = TargetFilter(
        owner: cost.target.owner,
        zone: cost.target.zone,
        orZone: cost.target.orZone,
        onlyIds: ids.toSet(),
      );
      return cost.orMore
          ? PayOrMoreEffect(cost.on(target), maxTargets: ids.length)
          : cost.stepOn(target);
    }

    return [
      for (final cost in costs)
        ...switch (cost) {
          TrashFromHandCost(:final count, :final filter, :final orMore) => [
            fixed(
              CardsCost(
                kind: .moveCards,
                target: filter ?? const TargetFilter(owner: .self, zone: .hand),
                count: count,
                orMore: orMore,
              ),
            ),
          ],
          CardsCost(:final step)
              when step is MoveCardsEffect && step.fromPile =>
            [step],
          CardsCost() => [fixed(cost)],
          TakeLifeCost(orBottom: true) => [
            _fromOwnLife(
              cost.countWith(state.boardOf(actor).lifeCount),
              .hand,
              orBottom: true,
            ),
          ],
          TrashLifeCost(:final orBottom) => [
            _fromOwnLife(
              cost.countWith(state.boardOf(actor).lifeCount),
              .trash,
              orBottom: orBottom,
            ),
          ],
          AttachEnergyCost(:final step) => [step],
          RestEnergyCost(:final amount, orMore: true) => [
            RestEnergyCardsEffect(count: amount, owner: .self, orMore: true),
          ],
          TurnLifeCost(:final count, :final faceUp, orBottom: true) => [
            TurnLifeEffect(faceUp: faceUp, count: count, orBottom: true),
          ],
          ReturnEnergyCost(:final amount, :final orMore, isChosen: true) => [
            ReturnEnergyEffect(amount, orMore: orMore),
          ],
          _ => const <EffectStep>[],
        },
    ];
  }

  static MoveCardsEffect _fromOwnLife(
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

  /// The cards that can pay for [step], one of [costs].
  List<String> _payable(
    MatchView state,
    PlayerSeat actor,
    CardInstance source,
    List<AbilityCost> costs,
    TargetedEffect step, {
    String? saves,
  }) {
    // Another cost may use this card first.
    final usesSelf = costs.any(
      (c) =>
          c is TrashSelfCost || c is RestSelfCost && step is RestTargetEffect,
    );
    return [
      for (final id in _candidates(state, actor, step, source.instanceId))
        // A card that leaves play to pay cannot be what the ability keeps there.
        if ((!usesSelf || id != source.instanceId) &&
            (id != saves ||
                step is RestTargetEffect ||
                step is ModifyPowerEffect))
          id,
    ];
  }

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
              when catalog.require(card.cardId).type == .character &&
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
              catalog.require(card.cardId).type == .event &&
              catalog.require(card.cardId).abilitiesFor(.onPlay).isNotEmpty &&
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

  /// Where [seat] has Energy, as [ReturnEnergyEffect] calls it.
  List<String> _energySources(
    GameState state,
    PlayerSeat seat, {
    required bool activeOnly,
  }) {
    final board = state.boardOf(seat);
    if (activeOnly) {
      return [if (board.activeEnergy > 0) ReturnEnergyEffect.active];
    }
    return [
      if (board.restedEnergy > 0) ReturnEnergyEffect.rested,
      if (board.activeEnergy > 0) ReturnEnergyEffect.active,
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

  /// From which ends of the Life cards [count] can be turned: `true` stands for
  /// the bottom.
  static List<bool> _turnable(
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

  GameState _returnEnergy(GameState state, PlayerSeat seat, String from) {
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
        energyDeck: board.energyDeck + 1,
        activeEnergy:
            board.activeEnergy - (from == ReturnEnergyEffect.active ? 1 : 0),
        restedEnergy:
            board.restedEnergy - (from == ReturnEnergyEffect.rested ? 1 : 0),
      ),
    );
  }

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

  /// Which of [candidates] an effect reaches without a choice, or `null` if
  /// the player has to choose.
  List<String>? _withoutChoice(TargetedEffect effect, List<String> candidates) {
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

  /// Does [effects] one after the other, and writes down what each has done.
  GameState _executeEffectQueue(
    GameState state, {
    required PlayerSeat controller,
    required String sourceInstanceId,
    required String abilityId,
    required List<EffectStep> effects,
  }) => _writer.catchUp(
    _runEffects(
      state,
      controller: controller,
      sourceInstanceId: sourceInstanceId,
      abilityId: abilityId,
      effects: effects,
    ),
    actor: controller,
    sourceInstanceId: sourceInstanceId,
    abilityId: abilityId,
  );

  GameState _runEffects(
    GameState state, {
    required PlayerSeat controller,
    required String sourceInstanceId,
    required String abilityId,
    required List<EffectStep> effects,
  }) {
    var next = state;
    GameState resolve(List<EffectStep> effects) => _executeEffectQueue(
      next,
      controller: controller,
      sourceInstanceId: sourceInstanceId,
      abilityId: abilityId,
      effects: effects,
    );
    for (var i = 0; i < effects.length; i++) {
      if (next.isGameOver) {
        return next;
      }
      final step = effects[i];
      next = _writer.catchUp(
        next,
        actor: controller,
        sourceInstanceId: sourceInstanceId,
        abilityId: abilityId,
      );
      void note(String why) {
        if (_findCard(next, sourceInstanceId) case (_, final card)?) {
          _note(next, card.cardId, abilityId, '${step.toJson()['kind']}: $why');
        }
      }

      if (_isForbidden(next, controller, sourceInstanceId, step)) {
        note('an earlier effect forbids it');
        if (_startsToMove(step)) {
          next = next.copyWith(moved: 0);
        }
        continue;
      }
      final remaining = effects.sublist(i + 1);
      GameState ask(
        Map<String, List<EffectStep>> options, {
        PlayerSeat? player,
        bool howMany = false,
        String? targetId,
      }) => next.copyWith(
        pendingPrompt: ChooseOptionPrompt(
          player: player ?? controller,
          controller: controller,
          sourceInstanceId: sourceInstanceId,
          abilityId: abilityId,
          labels: options.keys.toList(),
          options: options.values.toList(),
          remainingEffects: remaining,
          howMany: howMany,
          targetId: targetId,
        ),
      );
      GameState askHowMany(CountedEffect step, int most) => ask(
        {
          for (var n = most; n > 0; n--) _amountOf(step, n): [step.exactly(n)],
          _amountOf(step, 0): const [],
        },
        howMany: true,
        targetId: switch (step) {
          AttachEnergyEffect(:final targetId) => targetId,
          _ => null,
        },
      );

      if (_startsToMove(step)) {
        // Only an amount that is about the step before still needs that.
        final before = next;
        next = next.copyWith(moved: 0);
        if (switch (step) {
              DrawCardsEffect(:final per?) ||
              DrawThenTrashEffect(:final per?) => per,
              _ => null,
            }
            case final per?) {
          final times = _timesOf(before, controller, per, sourceInstanceId);
          return resolve([
            switch (step) {
              DrawCardsEffect() => step.counted(times),
              DrawThenTrashEffect() => step.counted(times),
              _ => step,
            },
            ...remaining,
          ]);
        }
      }
      if (step is CountedEffect && step.upTo) {
        if (_mostOf(next, controller, step) case final most? when most > 0) {
          return askHowMany(step, most);
        }
      }
      switch (step) {
        case DrawCardsEffect(:final owner):
          final seat = owner == .self ? controller : controller.opponent;
          next = _drawCards(
            next,
            seat,
            step.countWith(next.boardOf(seat).hand.length),
            effectOf: controller,
          );
        case TrashDownToEffect(:final count, :final life, :final owner):
          final b = next.boardOf(
            owner == .self ? controller : controller.opponent,
          );
          final over = (life ? b.life : b.hand).length - count;
          if (over < 1) {
            continue;
          }
          return resolve([
            if (life)
              TrashTopLifeEffect(targetOwner: owner, count: over)
            else
              MoveCardsEffect(
                target: TargetFilter(owner: owner, zone: .hand),
                to: .trash,
                minTargets: over,
                maxTargets: over,
                byOpponent: owner == .opponent,
              ),
            ...remaining,
          ]);
        case AddEnergyEffect(:final count, :final active, :final owner):
          final seat = owner == .self ? controller : controller.opponent;
          final b = next.boardOf(seat);
          final added = count > b.energyDeck ? b.energyDeck : count;
          next = next.withBoard(
            seat,
            b.copyWith(
              energyDeck: b.energyDeck - added,
              activeEnergy: active ? b.activeEnergy + added : b.activeEnergy,
              restedEnergy: active ? b.restedEnergy : b.restedEnergy + added,
            ),
          );
        case TrashTopLifeEffect(:final targetOwner, :final count):
          final targetSeat = targetOwner == .self
              ? controller
              : controller.opponent;
          final b = next.boardOf(targetSeat);
          final actual = count > b.life.length ? b.life.length : count;
          final before = next;
          if (actual > 0) {
            next = next.withBoard(
              targetSeat,
              b.copyWith(
                life: b.life.sublist(actual),
                trash: [...b.trash, ..._faceDown(b.life.sublist(0, actual))],
              ),
            );
            next = next.copyWith(moved: actual);
            next = _reactToLifeLost(
              before,
              next,
              b.life.sublist(0, actual),
              effectOf: controller,
            );
          }
        case RecoverLifeFromDeckEffect(:final count):
          final b = next.boardOf(controller);
          final actual = count > b.deck.length ? b.deck.length : count;
          if (actual > 0) {
            final added = b.deck.sublist(0, actual);
            final remDeck = b.deck.sublist(actual);
            next = next.withBoard(
              controller,
              b.copyWith(deck: remDeck, life: [...added, ...b.life]),
            );
            if (_isDeckOut(next, controller)) {
              return _deckOut(next, controller);
            }
          }
        case SearchTopDeckEffect(:final lookCount, :final filter, :final play):
          final b = next.boardOf(controller);
          final actual = min(lookCount ?? b.deck.length, b.deck.length);
          if (actual == 0) {
            continue;
          }
          final revealed = b.deck.sublist(0, actual);
          final remDeck = b.deck.sublist(actual);
          if (step.reveal) {
            next = _logRevealed(next, controller, sourceInstanceId, revealed);
          }
          final eligible = [
            for (final card in revealed)
              if ((!play ||
                      _canPutIntoPlay(
                        next,
                        controller,
                        card,
                        fromHand: false,
                      )) &&
                  next.matchesFilter(
                    controller,
                    card,
                    filter,
                    catalog,
                    sourceInstanceId: sourceInstanceId,
                  ))
                card.instanceId,
          ];
          next = next
              .withBoard(controller, b.copyWith(deck: remDeck))
              .copyWith(
                pendingPrompt: SelectFromRevealedPrompt(
                  player: controller,
                  sourceInstanceId: sourceInstanceId,
                  revealedCards: revealed,
                  eligibleInstanceIds: eligible,
                  picksLeft: step.maxPicks,
                  search: step,
                  remainingEffects: remaining,
                ),
              );
          return next;
        case RevealTopDeckEffect(life: true, :final filter, :final effects):
          final top = next.boardOf(controller).life.firstOrNull;
          if (top == null) {
            continue;
          }
          next = _logRevealed(next, controller, sourceInstanceId, [top]);
          if (next.matchesFilter(
            controller,
            top,
            filter,
            catalog,
            sourceInstanceId: sourceInstanceId,
          )) {
            return resolve([
              ...withChosen(effects, [
                top.instanceId,
              ], cost: next.effectiveCost(top, catalog)),
              ...remaining,
            ]);
          }
        case RevealTopDeckEffect(:final filter, :final to, :final revealedId):
          final b = next.boardOf(controller);
          if (revealedId != null) {
            final card = b.deck
                .where((card) => card.instanceId == revealedId)
                .firstOrNull;
            if (card != null && to != null) {
              next = next.withBoard(
                controller,
                _put(b.copyWith(deck: [...b.deck]..remove(card)), card, to),
              );
              if (_isDeckOut(next, controller)) {
                return _deckOut(next, controller);
              }
            }
            continue;
          }
          final top = b.deck.firstOrNull;
          if (top == null) {
            continue;
          }
          next = _logRevealed(next, controller, sourceInstanceId, [top]);
          if (next.matchesFilter(
            controller,
            top,
            filter,
            catalog,
            sourceInstanceId: sourceInstanceId,
          )) {
            return resolve([
              ...withChosen(step.effects, [
                top.instanceId,
              ], cost: next.effectiveCost(top, catalog)),
              RevealTopDeckEffect(
                filter: filter,
                to: to,
                revealedId: top.instanceId,
              ),
              ...remaining,
            ]);
          }
        case GuessTopDeckEffect(:final owner, :final effects, :final cost):
          final seat = owner == .self ? controller : controller.opponent;
          final top = next.boardOf(seat).deck.firstOrNull;
          if (top == null) {
            continue;
          }
          if (cost == null) {
            return ask({
              for (final cost in catalog.costs)
                'Cost $cost': [step.guessing(cost)],
            });
          }
          next = _logRevealed(next, seat, sourceInstanceId, [top]);
          if (catalog.require(top.cardId).cost == cost) {
            return resolve([...effects, ...remaining]);
          }
        case ArrangeCardsEffect(atBottom: true, :final count?, :final owner):
          final seat = owner == .self ? controller : controller.opponent;
          final deck = next.boardOf(seat).deck;
          return next.copyWith(
            pendingPrompt: ArrangeCardsPrompt(
              player: seat,
              controller: controller,
              sourceInstanceId: sourceInstanceId,
              abilityId: abilityId,
              owner: seat,
              life: false,
              cards: deck.sublist(deck.length - count),
              toBottom: false,
              atBottom: true,
              remainingEffects: remaining,
            ),
          );
        case ArrangeCardsEffect(:final count, :final life, :final owner):
          List<CardInstance> pile(PlayerSeat seat) =>
              life ? next.boardOf(seat).life : next.boardOf(seat).deck;
          if (owner == .any) {
            final name = life ? catalog.words.life : 'Deck';
            final options = {
              if (pile(controller).isNotEmpty)
                'Your $name': [ArrangeCardsEffect(count: count, life: life)],
              if (pile(controller.opponent).isNotEmpty)
                "Opponent's $name": [
                  ArrangeCardsEffect(
                    count: count,
                    life: life,
                    owner: .opponent,
                  ),
                ],
            };
            if (options.isEmpty) {
              continue;
            }
            return ask({...options, 'None': const []});
          }
          final seat = owner == .self ? controller : controller.opponent;
          final cards = pile(seat).take(count ?? pile(seat).length).toList();
          if (cards.isEmpty) {
            continue;
          }
          return next.copyWith(
            pendingPrompt: ArrangeCardsPrompt(
              player: controller,
              sourceInstanceId: sourceInstanceId,
              abilityId: abilityId,
              owner: seat,
              life: life,
              cards: cards,
              toBottom: count != null && !step.staysOnTop,
              remainingEffects: remaining,
            ),
          );
        case KoAllEffect(:final target):
          final targets = next.findTargets(
            controller,
            target,
            catalog,
            sourceInstanceId: sourceInstanceId,
          );
          final reached = [
            for (final id in targets)
              if (next.findInPlay(id) case (final owner, final card)
                  when !next.resists(
                    owner,
                    card,
                    step,
                    controller,
                    catalog,
                    sourceInstanceId: sourceInstanceId,
                  ))
                id,
          ];
          final removal = _removal(
            next,
            controller: controller,
            sourceInstanceId: sourceInstanceId,
            abilityId: abilityId,
            effect: KoTargetEffect(target: target),
            targetIds: reached,
            remaining: remaining,
          );
          if (_offerInstead(next, removal) case final waiting?) {
            return waiting;
          }
          next = _koCharactersBatch(
            next,
            reached,
            savedBy: .steadfast,
            effectOf: controller,
          );
          next = next.copyWith(
            moved: reached.where((id) => next.findInPlay(id) == null).length,
          );
        case PlayFromTrashEffect(
          :final maxCost,
          :final requiredTrait,
          :final requiredColor,
        ):
          final b = next.boardOf(controller);
          if (b.characters.length >= _rules.maxCharacters) {
            continue;
          }
          final filter = TargetFilter(
            owner: .self,
            zone: .trash,
            cardTypes: const {.character},
            maxCost: maxCost,
            requiredTrait: requiredTrait,
            requiredColor: requiredColor,
          );
          final candidates = [
            for (final id in next.findTargets(
              controller,
              filter,
              catalog,
              sourceInstanceId: sourceInstanceId,
            ))
              if (_findCard(next, id) case (_, final card)?
                  when next.mayPlay(controller, card, catalog, fromHand: false))
                id,
          ];
          if (candidates.isEmpty) {
            continue;
          }
          if (candidates.length == 1 && _rules.takesOnlyTarget) {
            next = _applyTargetedEffect(
              next,
              controller: controller,
              sourceInstanceId: sourceInstanceId,
              abilityId: abilityId,
              effect: step,
              targetIds: candidates,
            );
            continue;
          }
          return next.copyWith(
            pendingPrompt: SelectTargetsPrompt(
              player: controller,
              sourceInstanceId: sourceInstanceId,
              abilityId: abilityId,
              candidateInstanceIds: candidates,
              minTargets: 0,
              maxTargets: 1,
              pendingEffect: step,
              remainingEffects: remaining,
            ),
          );
        case DrawThenTrashEffect(:final drawCount, :final trashCount):
          if (!_isForbidden(
            next,
            controller,
            sourceInstanceId,
            DrawCardsEffect(drawCount),
          )) {
            next = _drawCards(
              next,
              controller,
              drawCount,
              effectOf: controller,
            );
          }
          if (next.isGameOver) {
            return next;
          }
          final hand = next.boardOf(controller).hand;
          final actualTrash = trashCount > hand.length
              ? hand.length
              : trashCount;
          if (actualTrash <= 0) {
            continue;
          }
          return next.copyWith(
            pendingPrompt: SelectTargetsPrompt(
              player: controller,
              sourceInstanceId: sourceInstanceId,
              abilityId: abilityId,
              candidateInstanceIds: [for (final c in hand) c.instanceId],
              minTargets: actualTrash,
              maxTargets: actualTrash,
              pendingEffect: step,
              remainingEffects: remaining,
            ),
          );
        case RestEnergyCardsEffect(:final count, orMore: true):
          return next.copyWith(
            pendingPrompt: ChooseOptionPrompt(
              player: controller,
              controller: controller,
              sourceInstanceId: sourceInstanceId,
              abilityId: abilityId,
              labels: [
                for (
                  var n = count;
                  n <= next.boardOf(controller).activeEnergy;
                  n++
                )
                  'Rest $n ${catalog.words.energy}',
              ],
              options: [
                for (
                  var n = count;
                  n <= next.boardOf(controller).activeEnergy;
                  n++
                )
                  [
                    RestEnergyCardsEffect(count: n, owner: .self),
                    ...withPaid(remaining, n),
                  ],
              ],
            ),
          );
        case RestEnergyCardsEffect(:final count, :final owner):
          final seat = owner == .self ? controller : controller.opponent;
          final b = next.boardOf(seat);
          final turned = min(count, b.activeEnergy);
          next = next.withBoard(
            seat,
            b.copyWith(
              activeEnergy: b.activeEnergy - turned,
              restedEnergy: b.restedEnergy + turned,
            ),
          );
        case RestTargetEffect(
          :final target,
          :final minTargets,
          :final maxTargets,
          orEnergy: true,
        ):
          final cards = _candidates(
            next,
            controller,
            step,
            sourceInstanceId,
          ).length;
          final energy = next
              .boardOf(target.owner == .self ? controller : controller.opponent)
              .activeEnergy;
          // First how many of them are Energy, and then the cards.
          final options = {
            for (
              var n = max(0, min(minTargets - cards, energy));
              n <= min(maxTargets, energy);
              n++
            )
              'Rest ${n == 0 ? 'no' : n} ${catalog.words.energy}': [
                if (n > 0) RestEnergyCardsEffect(count: n, owner: target.owner),
                if (n < maxTargets)
                  RestTargetEffect(
                    target: target,
                    minTargets: max(0, minTargets - n),
                    maxTargets: maxTargets - n,
                  ),
              ],
          };
          return options.length == 1
              ? resolve([...options.values.single, ...remaining])
              : ask(options);
        case ReturnEnergyEffect(:final amount, :final owner, orMore: true):
          final seat = owner == .self ? controller : controller.opponent;
          final b = next.boardOf(seat);
          final options = {
            for (var n = amount; n <= b.totalEnergy - b.energyDeck; n++)
              'Return ${n == 0 ? 'no' : n} ${catalog.words.energy}': [
                ReturnEnergyEffect(n, owner: owner),
              ],
          };
          if (options.length > 1) {
            return ask(options, player: seat);
          }
          return resolve([
            ReturnEnergyEffect(amount, owner: owner),
            ...remaining,
          ]);
        case ReturnEnergyEffect(
          :final amount,
          :final owner,
          :final activeOnly,
          :final returned,
        ):
          final seat = owner == .self ? controller : controller.opponent;
          final sources = _energySources(next, seat, activeOnly: activeOnly);
          if (amount <= 0 || sources.isEmpty) {
            next = _reactToEnergy(next, seat, returned, effectOf: controller);
            continue;
          }
          final rest = ReturnEnergyEffect(
            amount - 1,
            owner: owner,
            activeOnly: activeOnly,
            returned: returned + 1,
          );
          final b = next.boardOf(seat);
          // All of it goes, or it is all the same.
          if (sources.length == 1 || amount >= b.totalEnergy - b.energyDeck) {
            next = _returnEnergy(next, seat, sources.first);
            return resolve([rest, ...remaining]);
          }
          return next.copyWith(
            pendingPrompt: SelectTargetsPrompt(
              player: seat,
              controller: controller,
              sourceInstanceId: sourceInstanceId,
              abilityId: abilityId,
              candidateInstanceIds: sources,
              minTargets: 1,
              maxTargets: 1,
              pendingEffect: step,
              remainingEffects: [rest, ...remaining],
            ),
          );
        case AttachEnergyEffect(targetId: null, :final count):
          List<String> reached(int count) =>
              _attachTargets(next, controller, step, sourceInstanceId, count);
          final targets = switch (reached(step.upTo ? 1 : count)) {
            [] => reached(1),
            final enough => enough,
          };
          if (targets.isEmpty) {
            continue;
          }
          if (targets.length == 1 &&
              (step.minTargets == 1 ||
                  _rules.takesOnlyTarget ||
                  step.target.chosenIds != null)) {
            final chosen = step.to(targets.single);
            return step.upTo
                ? askHowMany(
                    chosen,
                    min(count, _attachable(next, step, targets.single)),
                  )
                : resolve([chosen, ...remaining]);
          }
          return next.copyWith(
            pendingPrompt: SelectTargetsPrompt(
              player: controller,
              sourceInstanceId: sourceInstanceId,
              abilityId: abilityId,
              candidateInstanceIds: targets,
              minTargets: step.minTargets,
              maxTargets: 1,
              pendingEffect: step,
              remainingEffects: remaining,
            ),
          );
        case AttachEnergyEffect(:final targetId?, :final count):
          final available = _attachable(next, step, targetId);
          // The player could already say none, by choosing no card.
          if (step.upTo && min(count, available) > 1) {
            return askHowMany(step, min(count, available));
          }
          if (available == 0 || count == 0) {
            if (step.isRest) {
              next = _reactToAttached(next, targetId, effectOf: controller);
            }
            continue;
          }
          final seat = next.findInPlay(targetId)!.$1;
          final b = next.boardOf(seat);
          if (step.from != .attachedEnergy) {
            final n = min(count, available);
            final rested = switch (step.from) {
              .restedEnergy => n,
              .activeEnergy => 0,
              _ when seat == controller => min(n, b.restedEnergy),
              _ => max(0, n - b.activeEnergy),
            };
            next = next.withBoard(
              seat,
              b.copyWith(
                restedEnergy: b.restedEnergy - rested,
                activeEnergy: b.activeEnergy - (n - rested),
              ),
            );
            next = _attached(next, controller, seat, targetId, n);
            next = _reactToAttached(next, targetId, effectOf: controller);
            continue;
          }
          final givers = [
            for (final card in [b.leader, ...b.characters])
              if (card.attachedEnergy > 0 && card.instanceId != targetId)
                card.instanceId,
          ];
          final giver =
              step.sourceId ??
              (givers.length == 1 || step.minTargets == 1 && available <= count
                  ? givers.first
                  : null);
          if (giver == null) {
            return next.copyWith(
              pendingPrompt: SelectTargetsPrompt(
                player: controller,
                sourceInstanceId: sourceInstanceId,
                abilityId: abilityId,
                candidateInstanceIds: givers,
                minTargets: step.minTargets,
                maxTargets: 1,
                pendingEffect: step,
                remainingEffects: remaining,
              ),
            );
          }
          next = _updateInPlayCard(
            next,
            seat,
            giver,
            (card) => card.copyWith(attachedEnergy: card.attachedEnergy - 1),
          );
          next = _attached(next, controller, seat, targetId, 1);
          return resolve([
            step.to(targetId, count: count - 1, isRest: true),
            ...remaining,
          ]);
        case TurnLifeEffect(:final count, :final faceUp, orBottom: true):
          final ends = _turnable(
            next.boardOf(controller),
            count,
            faceUp: faceUp,
            orBottom: true,
          );
          if (ends.length == 1) {
            next = _turnLife(
              next,
              controller,
              count,
              faceUp: faceUp,
              bottom: ends.single,
            );
          } else if (ends.length > 1) {
            final life = catalog.words.life;
            return ask({
              for (final bottom in ends)
                '${bottom ? 'Bottom' : 'Top'} of $life': [
                  TurnLifeEffect(
                    faceUp: faceUp,
                    count: count,
                    fromBottom: bottom,
                  ),
                ],
            });
          }
        case TurnLifeEffect(:final count, :final all, :final faceUp):
          final life = next.boardOf(controller).life.length;
          next = _turnLife(
            next,
            controller,
            all ? life : count,
            faceUp: faceUp,
            bottom: step.fromBottom,
          );
        case ModifyPowerEffect(:final per?) || ModifyCostEffect(:final per?):
          final times = _timesOf(next, controller, per, sourceInstanceId);
          if (times > 0) {
            return resolve([
              switch (step) {
                ModifyPowerEffect() => step.counted(times),
                ModifyCostEffect() => step.counted(times),
                _ => step,
              },
              ...remaining,
            ]);
          }
        case SetBasePowerEffect(sameAs: _?):
          final power = next.basePowerOf(
            controller,
            step,
            catalog,
            sourceInstanceId: sourceInstanceId,
          );
          if (power != null) {
            return resolve([step.at(power), ...remaining]);
          }
        case ForbidEffect(
          :final what,
          :final filter,
          :final cardTypes,
          :final duration,
          :final fromHand,
        ):
          next = next.copyWith(
            restrictions: [
              ...next.restrictions,
              Restriction(
                what: what,
                filter: filter,
                cardTypes: cardTypes,
                duration: duration,
                sourceSeat: controller,
                fromHand: fromHand,
              ),
            ],
          );
        case CardRuleEffect() || ModifyCounterEffect():
          break;
        case DealDamageEffect(:final owner, :final count):
          final seat = owner == .self ? controller : controller.opponent;
          final board = next.boardOf(seat);
          final top = board.life.firstOrNull;
          if (top == null) {
            return _finishMatch(
              next,
              winner: seat.opponent,
              reason: .zeroLifeDamage,
              actor: controller,
              message:
                  '${seat.name.toUpperCase()} took damage at 0 ${catalog.words.life}!',
            );
          }
          final to = _handFromLife(next, seat, top);
          final hasTrigger = catalog
              .require(top.cardId)
              .abilitiesFor(.lifeTrigger)
              .isNotEmpty;
          final without = board.copyWith(life: board.life.sublist(1));
          final before = next;
          next = _appendLog(
            next.withBoard(seat, hasTrigger ? without : _put(without, top, to)),
            actor: seat,
            type: hasTrigger ? 'lifeTriggerRevealed' : 'lifeTaken',
            kind: 'damage',
            sourceInstanceId: sourceInstanceId,
            targetInstanceIds: [board.leader.instanceId],
            message: hasTrigger
                ? '${seat.name.toUpperCase()} took 1 ${catalog.words.life} '
                      'and may use its [${catalog.words.trigger}].'
                : '${seat.name.toUpperCase()} took 1 ${catalog.words.life} '
                      'into ${_nameOf(to)}'
                      '${to == .hand ? '' : ': ${catalog.require(top.cardId).nameWithId}'}.',
            hidden: hasTrigger || to == .hand
                ? '${seat.name.toUpperCase()} took 1 ${catalog.words.life}: '
                      '${catalog.require(top.cardId).nameWithId}.'
                : null,
            hiddenFor: seat,
            explained: {top.instanceId},
          );
          next = _reactToLifeLost(before, next, [top], effectOf: controller);
          final more = [
            if (count > 1) DealDamageEffect(owner: owner, count: count - 1),
            ...remaining,
          ];
          if (!hasTrigger) {
            if (to == .hand) {
              next = _reactToLifeInHand(next, seat, effectOf: controller);
            }
            return resolve(more);
          }
          return next.copyWith(
            pendingPrompt: LifeTriggerPrompt(
              player: seat,
              lifeCard: to == .hand ? top.copyWith(faceUp: false) : top,
              effectOf: controller,
            ),
            // The rest waits until its player has answered.
            pendingTriggers: [
              if (more.isNotEmpty)
                _later(next, controller, sourceInstanceId, abilityId, more),
              ...next.pendingTriggers,
            ],
          );
        case RevealHandEffect(
          :final owner,
          :final count,
          :final filter,
          :final effects,
        ):
          final seat = owner == .self ? controller : controller.opponent;
          var cards = next.boardOf(seat).hand;
          if (count != null) {
            final (shuffled, rng) = SeededRng(next.rngState).shuffle(cards);
            next = next.copyWith(rngState: rng.state);
            cards = shuffled.take(count).toList();
          }
          if (cards.isEmpty) {
            continue;
          }
          next = _logRevealed(next, seat, sourceInstanceId, cards);
          if (filter != null &&
              cards.any(
                (card) => next.matchesFilter(
                  seat,
                  card,
                  filter,
                  catalog,
                  sourceInstanceId: sourceInstanceId,
                ),
              )) {
            return resolve([...effects, ...remaining]);
          }
        case ExtraTurnEffect():
          // After a turn of the opponent, the next one is the controller's
          // anyway, so that must not take an extra turn away.
          if (controller == next.activePlayer) {
            next = _appendLog(
              next.copyWith(nextTurnOf: controller),
              actor: controller,
              type: 'extraTurn',
              kind: 'turn',
              sourceInstanceId: sourceInstanceId,
              message:
                  '${controller.name.toUpperCase()} takes another turn after '
                  'this one.',
            );
          }
        case AtEndOfTurnEffect(:final effects):
          next = next.copyWith(
            atEndOfTurn: [
              ...next.atEndOfTurn,
              _later(next, controller, sourceInstanceId, abilityId, effects),
            ],
          );
        case ChooseOneEffect(:final options, :final byOpponent):
          return ask({
            for (final option in options) option.label: option.effects,
          }, player: byOpponent ? controller.opponent : controller);
        case final MayDoEffect may &&
            MayDoEffect(
              :final effects,
              :final ifDone,
              :final otherwise,
              :final byOpponent,
            ):
          bool can(EffectStep step) => _canDo(
            next,
            controller,
            sourceInstanceId,
            step,
            fully: may.isStrict,
          );
          if (may.isStrict ? !effects.every(can) : !effects.any(can)) {
            return resolve([...otherwise, ...remaining]);
          }
          return ask({
            'Yes': [...effects, ...ifDone],
            'No': otherwise,
          }, player: byOpponent ? controller.opponent : controller);
        case MoveCardsEffect(:final to, :final chosenId)
            when step.fromPile || chosenId != null:
          final owner = chosenId != null
              ? _whereChosen(next, step.target, chosenId)
              : step.target.owner == .self
              ? controller
              : controller.opponent;
          if (owner == null) {
            continue;
          }
          final b = next.boardOf(owner);
          final life = catalog.words.life;
          if (step.fromPile) {
            final isLife = step.target.zone == .life;
            final pile = isLife ? b.life : b.deck;
            if (pile.isEmpty) {
              continue;
            }
            if (step.minTargets == 0) {
              return ask({
                'Yes': [step.agreed],
                'No': const [],
              });
            }
            if (step.orBottom && pile.length > step.maxTargets) {
              final name = isLife ? life : 'the Deck';
              return ask({
                'Top of $name': [step.takenFrom(bottom: false)],
                'Bottom of $name': [step.takenFrom(bottom: true)],
              });
            }
          }
          if (to.ends case (final top, final bottom)) {
            if ((to.isLife ? b.life : b.deck).isEmpty) {
              return resolve([step.placedAt(top), ...remaining]);
            }
            final name = to.isLife ? life : 'the Deck';
            final moved = chosenId == null ? null : _findCard(next, chosenId);
            final card = switch (moved) {
              (_, final card) => '${catalog.require(card.cardId).nameWithId}: ',
              null => '',
            };
            return ask({
              '${card}Top of $name': [step.placedAt(top)],
              '${card}Bottom of $name': [step.placedAt(bottom)],
            }, player: step.byOpponent ? controller.opponent : controller);
          }
          if (chosenId == null) {
            next = _movePile(next, controller, owner, step);
            if (_isDeckOut(next, owner)) {
              return _deckOut(next, owner);
            }
            continue;
          }
          final removal = _removal(
            next,
            controller: controller,
            sourceInstanceId: sourceInstanceId,
            abilityId: abilityId,
            effect: step,
            targetIds: [chosenId],
            remaining: remaining,
          );
          if (_offerInstead(next, removal) case final waiting?) {
            return waiting;
          }
          next = _applyTargetedEffect(
            next,
            controller: controller,
            sourceInstanceId: sourceInstanceId,
            abilityId: abilityId,
            effect: step,
            targetIds: [chosenId],
          );
        case SetEnergyActiveEffect(:final count):
          final b = next.boardOf(controller);
          final turned = min(count, b.restedEnergy);
          next = next.withBoard(
            controller,
            b.copyWith(
              activeEnergy: b.activeEnergy + turned,
              restedEnergy: b.restedEnergy - turned,
            ),
          );
        case ConditionalEffect(
          :final conditions,
          :final effects,
          :final otherwise,
        ):
          final holds = next.conditionsMet(
            controller,
            conditions,
            catalog,
            sourceInstanceId: sourceInstanceId,
          );
          return resolve([...holds ? effects : otherwise, ...remaining]);
        case UseAbilityEffect(:final trigger):
          final source = _findCard(next, sourceInstanceId)?.$2;
          if (source == null) {
            continue;
          }
          next = _enqueueTriggers(
            next,
            _collectCardTriggers(next, controller, source, trigger),
          );
        case PlayCardEffect(:final chosenId?, :final rested):
          final card = _findToPlay(next, controller, step, chosenId);
          final from = card == null
              ? null
              : _originOf(
                  next,
                  controller,
                  card,
                  step,
                  sourceInstanceId,
                  abilityId,
                );
          if (card == null ||
              from == null ||
              !_canPutIntoPlay(
                next,
                controller,
                card,
                fromHand: from == .hand,
              )) {
            continue;
          }
          final characters = next.boardOf(controller).characters;
          if (catalog.require(card.cardId).type == .character &&
              characters.length >= _rules.maxCharacters) {
            return next.copyWith(
              pendingPrompt: SelectTargetsPrompt(
                player: controller,
                sourceInstanceId: sourceInstanceId,
                abilityId: abilityId,
                candidateInstanceIds: [
                  for (final c in characters) c.instanceId,
                ],
                minTargets: 1,
                maxTargets: 1,
                pendingEffect: step,
                remainingEffects: [step, ...remaining],
              ),
            );
          }
          next = _playWithoutCost(
            next,
            controller,
            card,
            rested: rested,
            from: from,
          );
        case TargetedEffect(:final maxTargets):
          var candidates = _candidates(
            next,
            controller,
            step,
            sourceInstanceId,
          );
          if (step is PlayCardEffect) {
            candidates = _playable(
              next,
              controller,
              candidates,
              step,
              sourceInstanceId,
              abilityId,
            );
          }
          if (candidates.isEmpty) {
            note('no card fits');
            if (step is PayOrMoreEffect) {
              return resolve(withPaid(remaining, 0));
            }
            continue;
          }
          List<String>? byChance;
          if (step is MoveCardsEffect && step.byChance) {
            final (shuffled, rng) = SeededRng(next.rngState)
                .shuffle(candidates);
            next = next.copyWith(rngState: rng.state);
            byChance = shuffled.take(maxTargets).toList();
          }
          if (byChance ?? _withoutChoice(step, candidates)
              case final reached?) {
            if (step is PlayCardEffect) {
              return resolve([
                ...step.eachOf(reached, costOf: (ids) => _costOf(next, ids)),
                ...remaining,
              ]);
            }
            if (step is MoveCardsEffect && step.to.ends != null) {
              return resolve([...step.eachOf(reached), ...remaining]);
            }
            if (step is SwapBasePowerEffect && step.firstId == null) {
              return resolve([
                for (final id in reached.take(1)) step.from(id),
                ...remaining,
              ]);
            }
            if (step is WithTargetEffect) {
              return resolve([
                ...withChosen(
                  step.effects,
                  reached,
                  cost: _costOf(next, reached),
                ),
                ...remaining,
              ]);
            }
            if (step is PayOrMoreEffect) {
              return resolve([
                step.cost.paidWith(reached),
                ...withPaid(remaining, reached.length),
              ]);
            }
            final removal = _removal(
              next,
              controller: controller,
              sourceInstanceId: sourceInstanceId,
              abilityId: abilityId,
              effect: step,
              targetIds: reached,
              remaining: remaining,
            );
            if (_offerInstead(next, removal) case final waiting?) {
              return waiting;
            }
            next = _applyTargetedEffect(
              next,
              controller: controller,
              sourceInstanceId: sourceInstanceId,
              abilityId: abilityId,
              effect: step,
              targetIds: reached,
            );
            // Nobody has picked them one after the other.
            if (byChance == null && step.target.chosenIds == null) {
              if (_toOrder(next, controller, step, reached) case final order
                  when order.isNotEmpty) {
                return resolve([...order, ...remaining]);
              }
            }
            continue;
          }
          return next.copyWith(
            pendingPrompt: SelectTargetsPrompt(
              player: step is MoveCardsEffect && step.byOpponent
                  ? controller.opponent
                  : controller,
              controller: controller,
              sourceInstanceId: sourceInstanceId,
              abilityId: abilityId,
              candidateInstanceIds: candidates,
              minTargets: min(step.minTargets, candidates.length),
              maxTargets: maxTargets,
              pendingEffect: step,
              remainingEffects: remaining,
            ),
          );
        case AttachRestedEnergyEffect(
          :final target,
          :final count,
          :final allTargets,
        ):
          final b = next.boardOf(controller);
          if (b.restedEnergy <= 0) {
            continue;
          }
          final candidates = next.findTargets(
            controller,
            target,
            catalog,
            sourceInstanceId: sourceInstanceId,
          );
          if (candidates.isEmpty) {
            continue;
          }
          // The last one may get less than the others.
          final reachable = step.upTo
              ? b.restedEnergy
              : (b.restedEnergy / count).ceil();
          final wanted = allTargets
              ? candidates.length
              : min(step.maxTargets, candidates.length);
          final isSettled =
              candidates.length == 1 && _rules.takesOnlyTarget ||
              (allTargets || target.chosenIds != null) &&
                  wanted == candidates.length &&
                  (wanted == 1 || b.restedEnergy >= count * wanted);
          if (isSettled && step.upTo && candidates.length == 1) {
            return askHowMany(
              step.to(candidates.single),
              min(count, b.restedEnergy),
            );
          }
          // With "up to", a card gets none if the player leaves it out.
          if (isSettled && !step.upTo) {
            next = _applyTargetedEffect(
              next,
              controller: controller,
              sourceInstanceId: sourceInstanceId,
              abilityId: abilityId,
              effect: step,
              targetIds: candidates,
            );
            continue;
          }
          return next.copyWith(
            pendingPrompt: SelectTargetsPrompt(
              player: controller,
              sourceInstanceId: sourceInstanceId,
              abilityId: abilityId,
              candidateInstanceIds: candidates,
              minTargets: 0,
              maxTargets: min(wanted, reachable),
              pendingEffect: step,
              remainingEffects: remaining,
            ),
          );
      }
    }

    return next;
  }

  GameState _applyTargetedEffect(
    GameState state, {
    required PlayerSeat controller,
    required String sourceInstanceId,
    required String abilityId,
    required EffectStep effect,
    required List<String> targetIds,
  }) {
    var next = _applyTo(
      state,
      controller: controller,
      sourceInstanceId: sourceInstanceId,
      abilityId: abilityId,
      effect: effect,
      targetIds: targetIds,
    );
    if (effect is MoveCardsEffect ||
        effect is KoTargetEffect ||
        effect is BounceToHandEffect ||
        effect is BottomDeckEffect ||
        effect is ReturnFromTrashEffect) {
      next = next.copyWith(
        moved:
            state.moved +
            targetIds
                .where(
                  (id) =>
                      state.findInPlay(id) == null ||
                      next.findInPlay(id) == null,
                )
                .length,
      );
    }
    return effect is KoTargetEffect
        ? next
        : _reactToLeaving(
            state,
            next,
            // Making room is a rule, not what the effect does.
            effectOf: effect is PlayCardEffect ? null : controller,
          );
  }

  GameState _applyTo(
    GameState state, {
    required PlayerSeat controller,
    required String sourceInstanceId,
    required String abilityId,
    required EffectStep effect,
    required List<String> targetIds,
  }) {
    GameState trashed(GameState next) => abilityId == _byTheRules
        ? next
        : _reactToHandTrashed(
            state,
            next,
            targetIds,
            sourceInstanceId: sourceInstanceId,
            effectOf: controller,
          );
    if (effect is KoTargetEffect) {
      return _koCharactersBatch(
        state,
        targetIds,
        // Nothing saves a card that pays a cost.
        savedBy: effect.target.onlyIds == null ? .steadfast : null,
        effectOf: controller,
      );
    }
    if (effect is ReturnFromTrashEffect) {
      return _returnCardsFromTrashToHand(state, targetIds);
    }
    if (effect is PlayFromTrashEffect) {
      return _playCharactersFromTrash(state, controller, targetIds);
    }
    if (effect is DrawThenTrashEffect) {
      return trashed(_trashCardsFromHand(state, controller, targetIds));
    }
    if (effect is ReturnEnergyEffect) {
      return targetIds.fold(
        state,
        (next, id) => _returnEnergy(
          next,
          effect.owner == .self ? controller : controller.opponent,
          id,
        ),
      );
    }
    if (effect is RevealFromHandEffect) {
      return _logRevealed(state, controller, sourceInstanceId, [
        for (final id in targetIds)
          if (_findCard(state, id) case (_, final card)?) card,
      ]);
    }
    if (effect is MoveCardsEffect) {
      final next = _moveCards(
        state,
        targetIds,
        effect.to,
        faceUp: effect.faceUp,
      );
      return effect.to == .trash ? trashed(next) : next;
    }
    if (effect is RedirectAttackEffect) {
      final battle = state.battle;
      return battle == null || targetIds.isEmpty
          ? state
          : _appendLog(
              state.copyWith(
                // Counters were played for the card that was attacked before.
                battle: battle.copyWith(
                  targetInstanceId: targetIds.single,
                  counterPowerBonus: 0,
                ),
              ),
              actor: controller,
              type: 'attackRedirected',
              kind: 'attack',
              sourceInstanceId: sourceInstanceId,
              targetInstanceIds: targetIds,
              message:
                  '${controller.name.toUpperCase()} turned the attack to '
                  '${catalog.require(state.findInPlay(targetIds.single)!.$2.cardId).nameWithId}.',
            );
    }
    if (effect is ActivateEventEffect) {
      return targetIds.fold(
        state,
        (next, id) => _useEvent(next, controller, id),
      );
    }
    if (effect is PlayCardEffect) {
      // What was chosen makes room for the card.
      return targetIds.fold(
        state,
        (next, id) => _removeCharacterToTrash(next, controller, id),
      );
    }
    var next = state;
    for (final targetId in targetIds) {
      final found = next.findInPlay(targetId);
      if (found == null) {
        continue;
      }
      final (owner, _) = found;
      switch (effect) {
        case SwapBasePowerEffect(:final firstId, :final duration):
          final first = firstId == null ? null : next.findInPlay(firstId);
          final powers = (
            first == null ? null : next.basePower(first.$2, catalog),
            next.basePower(found.$2, catalog),
          );
          if (powers case (final one?, final two?)) {
            next = next.copyWith(
              powerModifiers: [
                ...next.powerModifiers,
                for (final (id, power) in [(firstId!, two), (targetId, one)])
                  StatModifier(
                    targetInstanceId: id,
                    delta: power,
                    duration: duration,
                    sourceSeat: controller,
                    isBase: true,
                  ),
              ],
            );
          }
        case ModifyPowerEffect(:final delta, :final value, :final duration):
          final power = next.effectivePower(owner, found.$2, catalog);
          next = next.copyWith(
            powerModifiers: [
              ...next.powerModifiers,
              StatModifier(
                targetInstanceId: targetId,
                delta: value == null ? delta : value - power,
                duration: duration,
                sourceSeat: controller,
              ),
            ],
          );
        case SetBasePowerEffect(:final power, :final duration):
          next = next.copyWith(
            powerModifiers: [
              ...next.powerModifiers,
              StatModifier(
                targetInstanceId: targetId,
                delta: power,
                duration: duration,
                sourceSeat: controller,
                isBase: true,
              ),
            ],
          );
        case ModifyCostEffect(:final delta, :final value, :final duration):
          final cost = next.unlimitedCost(found.$2, catalog);
          next = next.copyWith(
            costModifiers: [
              ...next.costModifiers,
              StatModifier(
                targetInstanceId: targetId,
                delta: value == null ? delta : value - cost,
                duration: duration,
                sourceSeat: controller,
              ),
            ],
          );
        case GrantKeywordEffect(
          :final keyword,
          :final duration,
          :final against,
        ):
          next = next.copyWith(
            keywordModifiers: [
              ...next.keywordModifiers,
              KeywordModifier(
                targetInstanceId: targetId,
                keyword: keyword,
                duration: duration,
                sourceSeat: controller,
                against: against,
              ),
            ],
          );
        case KoTargetEffect():
        case KoAllEffect():
        case ReturnFromTrashEffect():
        case PlayFromTrashEffect():
        case DrawThenTrashEffect():
        case MoveCardsEffect():
        case PlayCardEffect():
        case ActivateEventEffect():
        case WithTargetEffect():
        case PayOrMoreEffect():
        case RedirectAttackEffect():
        case AttachEnergyEffect():
        case RevealFromHandEffect():
          break;
        case BounceToHandEffect():
          next = _moveCharacterToZone(
            next,
            owner,
            targetId,
            toBottomDeck: false,
          );
        case BottomDeckEffect():
          next = _moveCharacterToZone(
            next,
            owner,
            targetId,
            toBottomDeck: true,
          );
        case RestTargetEffect():
          next = _rest(next, owner, targetId, effectOf: controller);
        case SetActiveEffect():
          next = _updateInPlayCard(
            next,
            owner,
            targetId,
            (c) => c.copyWith(rested: false),
          );
        case AttachRestedEnergyEffect(:final count):
          final b = next.boardOf(controller);
          final actual = count > b.restedEnergy ? b.restedEnergy : count;
          if (actual > 0 && owner == controller) {
            next = next.withBoard(
              controller,
              b.copyWith(restedEnergy: b.restedEnergy - actual),
            );
            next = _updateInPlayCard(
              next,
              controller,
              targetId,
              (c) => c.copyWith(attachedEnergy: c.attachedEnergy + actual),
            );
            next = _reactToAttached(next, targetId, effectOf: controller);
          }
        case DrawCardsEffect():
        case AddEnergyEffect():
        case SearchTopDeckEffect():
        case TrashTopLifeEffect():
        case TrashDownToEffect():
        case RecoverLifeFromDeckEffect():
        case SetEnergyActiveEffect():
        case ReturnEnergyEffect():
        case RestEnergyCardsEffect():
        case ConditionalEffect():
        case UseAbilityEffect():
        case TurnLifeEffect():
        case ChooseOneEffect():
        case MayDoEffect():
        case RevealTopDeckEffect():
        case ArrangeCardsEffect():
        case AtEndOfTurnEffect():
        case ExtraTurnEffect():
        case DealDamageEffect():
        case RevealHandEffect():
        case ForbidEffect():
        case GuessTopDeckEffect():
        case ModifyCounterEffect():
        case CardRuleEffect():
          break;
      }
    }
    return next;
  }

  /// [effects] of an ability that has started, for when it goes on.
  PendingTrigger _later(
    GameState state,
    PlayerSeat controller,
    String sourceInstanceId,
    String abilityId,
    List<EffectStep> effects,
  ) => PendingTrigger(
    controller: controller,
    sourceInstanceId: sourceInstanceId,
    sourceCardId: _cardIdOf(state, sourceInstanceId),
    abilityId: abilityId,
    trigger: .endOfTurn,
    effects: effects,
    delayed: true,
  );

  /// Tells both players which cards [seat] shows them.
  GameState _logRevealed(
    GameState state,
    PlayerSeat seat,
    String sourceInstanceId,
    List<CardInstance> cards,
  ) => _appendLog(
    state,
    actor: seat,
    type: 'cardsRevealed',
    kind: 'ability',
    sourceInstanceId: sourceInstanceId,
    message:
        '${seat.name.toUpperCase()} revealed '
        '${[for (final c in cards) catalog.require(c.cardId).nameWithId].join(', ')}.',
  );

  /// Whether an earlier effect keeps [controller] from doing [step].
  bool _isForbidden(
    MatchView state,
    PlayerSeat controller,
    String sourceInstanceId,
    EffectStep step,
  ) {
    if (state.restrictions.isEmpty) {
      return false;
    }
    final what = switch (step) {
      DrawCardsEffect(owner: .self) => Forbidden.draw,
      SetEnergyActiveEffect() => Forbidden.setEnergyActive,
      MoveCardsEffect(
        target: TargetFilter(zone: .life, owner: .self),
        to: .hand,
      ) =>
        Forbidden.lifeToHand,
      _ => null,
    };
    return what != null &&
        state.forbidsEffect(
          controller,
          what,
          sourceType: _typeOf(state, sourceInstanceId),
        );
  }

  /// The type of the card [instanceId], wherever it is, or `null` if [state]
  /// does not show it.
  CardType? _typeOf(MatchView state, String instanceId) {
    for (final seat in PlayerSeat.values) {
      final board = state.boardOf(seat);
      for (final card in [
        ...state.cardsInPlay(seat),
        ...board.trash,
        ...board.knownHand,
        if (board is PlayerBoardState) ...[...board.life, ...board.deck],
      ]) {
        if (card.instanceId == instanceId) {
          return catalog.require(card.cardId).type;
        }
      }
    }
    return null;
  }

  /// Whether [step] is the first part of an effect of which [Known.moved] could
  /// count the cards.
  static bool _startsToMove(EffectStep step) => switch (step) {
    MoveCardsEffect(:final chosenId) => chosenId == null,
    KoTargetEffect() ||
    KoAllEffect() ||
    BounceToHandEffect() ||
    BottomDeckEffect() ||
    ReturnFromTrashEffect() ||
    TrashDownToEffect() ||
    TrashTopLifeEffect() ||
    DrawCardsEffect() ||
    DrawThenTrashEffect() => true,
    _ => false,
  };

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

  /// What a player reads who can do [step] with [n].
  String _amountOf(CountedEffect step, int n) {
    final count = n == 0 ? 'no' : '$n';
    final energy = catalog.words.energy;
    final life = catalog.words.life;
    final cards = '$count card${n == 1 ? '' : 's'}';
    return switch (step) {
      AddEnergyEffect() => 'Add $count $energy',
      SetEnergyActiveEffect() => 'Set $count $energy active',
      RestEnergyCardsEffect() => 'Rest $count $energy',
      AttachEnergyEffect() ||
      AttachRestedEnergyEffect() => 'Attach $count $energy',
      TrashTopLifeEffect() => 'Trash $count $life',
      RecoverLifeFromDeckEffect() => 'Add $cards to $life',
      DrawCardsEffect() => 'Draw $cards',
    };
  }

  int _timesOf(
    GameState state,
    PlayerSeat controller,
    Per per,
    String sourceInstanceId,
  ) => per.known == .moved
      ? state.moved ~/ per.every
      : state.timesOf(
          controller,
          per,
          catalog,
          sourceInstanceId: sourceInstanceId,
        );

  /// Whether [controller] could do [step] now: all of it if [fully], or else
  /// some of it. A card pack can only ask for [fully] with the effects that
  /// are counted here.
  bool _canDo(
    GameState state,
    PlayerSeat controller,
    String sourceInstanceId,
    EffectStep step, {
    required bool fully,
  }) {
    final own = state.boardOf(controller);
    bool enough(int there, int wanted) => there >= (fully ? max(1, wanted) : 1);
    if (_isForbidden(state, controller, sourceInstanceId, step)) {
      return false;
    }
    return switch (step) {
      ModifyPowerEffect(:final per?) ||
      ModifyCostEffect(:final per?) ||
      DrawCardsEffect(:final per?) ||
      DrawThenTrashEffect(:final per?)
          when state.timesOf(
                controller,
                per,
                catalog,
                sourceInstanceId: sourceInstanceId,
              ) ==
              0 =>
        false,
      SetBasePowerEffect(sameAs: _?)
          when state.basePowerOf(
                controller,
                step,
                catalog,
                sourceInstanceId: sourceInstanceId,
              ) ==
              null =>
        false,
      MoveCardsEffect(:final target, :final maxTargets) when step.fromPile =>
        enough(switch (state.boardOf(
          target.owner == .self ? controller : controller.opponent,
        )) {
          final board when target.zone == .life => board.life.length,
          final board => board.deck.length,
        }, maxTargets),
      TargetedEffect(:final minTargets) => enough(switch (_candidates(
        state,
        controller,
        step,
        sourceInstanceId,
      )) {
        final ids when step is PlayCardEffect => _playable(
          state,
          controller,
          ids,
          step,
          sourceInstanceId,
          null,
        ).length,
        final ids when step is RestTargetEffect && step.orEnergy =>
          ids.length +
              state
                  .boardOf(
                    step.target.owner == .self
                        ? controller
                        : controller.opponent,
                  )
                  .activeEnergy,
        final ids => ids.length,
      }, minTargets),
      RestEnergyCardsEffect(:final count, :final owner) => enough(
        state
            .boardOf(owner == .self ? controller : controller.opponent)
            .activeEnergy,
        count,
      ),
      DrawThenTrashEffect(:final drawCount, :final trashCount) => enough(
        own.hand.length +
            (_isForbidden(
                  state,
                  controller,
                  sourceInstanceId,
                  DrawCardsEffect(drawCount),
                )
                ? 0
                : drawCount),
        trashCount,
      ),
      ReturnEnergyEffect(:final amount, :final owner, :final activeOnly) =>
        enough(switch (state.boardOf(
          owner == .self ? controller : controller.opponent,
        )) {
          final board when activeOnly => board.activeEnergy,
          final board => board.totalEnergy - board.energyDeck,
        }, amount),
      DrawCardsEffect(owner: .opponent, :final count) => enough(
        state.boardOf(controller.opponent).deck.length,
        count,
      ),
      DrawCardsEffect() => switch (step.countWith(own.hand.length)) {
        0 => false,
        final count => enough(own.deck.length, count),
      },
      TrashDownToEffect(:final count, :final life, :final owner) =>
        switch (state.boardOf(
          owner == .self ? controller : controller.opponent,
        )) {
          final board => (life ? board.life : board.hand).length > count,
        },
      RecoverLifeFromDeckEffect(:final count) => enough(own.deck.length, count),
      AttachEnergyEffect(:final count) => _attachTargets(
        state,
        controller,
        step,
        sourceInstanceId,
        fully ? count : 1,
      ).isNotEmpty,
      TurnLifeEffect(:final count, :final faceUp, orBottom: true) => _turnable(
        own,
        count,
        faceUp: faceUp,
        orBottom: true,
      ).isNotEmpty,
      TurnLifeEffect(:final count, :final all, :final faceUp) => enough(
        own.lifeFaceUp
            .take(all ? own.life.length : count)
            .where((up) => up != faceUp)
            .length,
        all ? own.life.length : count,
      ),
      RevealTopDeckEffect(life: true) => own.life.isNotEmpty,
      RevealTopDeckEffect() ||
      SearchTopDeckEffect() ||
      ArrangeCardsEffect(life: false, owner: .self) => own.deck.isNotEmpty,
      ArrangeCardsEffect(life: false) =>
        state.boardOf(controller.opponent).deck.isNotEmpty,
      RevealHandEffect(:final owner) =>
        state
            .boardOf(owner == .self ? controller : controller.opponent)
            .hand
            .isNotEmpty,
      ArrangeCardsEffect(:final owner) =>
        owner != .opponent && own.life.isNotEmpty ||
            owner != .self &&
                state.boardOf(controller.opponent).life.isNotEmpty,
      _ => true,
    };
  }

  static List<CardInstance> _faceDown(List<CardInstance> cards) => [
    for (final card in cards) card.copyWith(faceUp: false),
  ];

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

  /// Uses the Event [id] in the hand of [controller] without its cost.
  GameState _useEvent(GameState state, PlayerSeat controller, String id) {
    final board = state.boardOf(controller);
    final card = [
      ...board.hand,
      ...board.trash,
    ].where((card) => card.instanceId == id).firstOrNull;
    if (card == null) {
      return state;
    }
    final from = board.hand.contains(card) ? TargetZone.hand : TargetZone.trash;
    var next = _take(state, controller, card);
    next = next.withBoard(
      controller,
      _put(next.boardOf(controller), card, .trash),
    );
    next = _appendLog(
      next,
      actor: controller,
      type: 'cardPlayed',
      kind: 'play',
      sourceInstanceId: id,
      message:
          '${controller.name.toUpperCase()} used '
          '${catalog.require(card.cardId).nameWithId}.',
      explained: {card.instanceId},
    );
    next = _asNewCard(next, card);
    return _reactToPlay(next, controller, card, from: from);
  }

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

  /// [board] with [card] as a new card in another place.
  PlayerBoardState _put(
    PlayerBoardState board,
    CardInstance card,
    CardDestination to, {
    bool faceUp = false,
  }) {
    final moved = card.copyWith(
      attachedEnergy: 0,
      rested: false,
      turnPlayed: 0,
      faceUp: faceUp && to.isLife,
      usedOncePerTurnAbilityIds: const {},
    );
    return switch (to) {
      .hand => board.copyWith(hand: [...board.hand, moved]),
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

  /// What the cards [ids] cost together, also those in a deck or in Life.
  int _costOf(GameState state, List<String> ids) {
    var sum = 0;
    for (final seat in PlayerSeat.values) {
      final board = state.boardOf(seat);
      for (final card in [
        ...board.hand,
        ...board.trash,
        ...board.life,
        ...board.deck,
        ...board.characters,
        ?board.stage,
      ]) {
        if (ids.contains(card.instanceId)) {
          sum += state.effectiveCost(card, catalog);
        }
      }
    }
    return sum;
  }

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

  /// [state] without [card] in the hand, trash, Life, or play area of [owner].
  GameState _take(GameState state, PlayerSeat owner, CardInstance card) {
    final b = state.boardOf(owner);
    List<CardInstance> without(List<CardInstance> cards) => [
      for (final c in cards)
        if (c.instanceId != card.instanceId) c,
    ];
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
      next = _take(next, owner, card);
      next = next.withBoard(
        owner,
        _put(next.boardOf(owner), card, to, faceUp: faceUp),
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
      switch (catalog.require(card.cardId).type) {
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
  }) {
    var next = _take(state, controller, card);
    if (state.boardOf(controller).life.contains(card)) {
      next = _reactToLifeLost(state, next, [card], effectOf: controller);
    }
    final b = next.boardOf(controller);
    final played = card.copyWith(
      faceUp: false,
      turnPlayed: next.turnNumber,
      rested: rested,
      attachedEnergy: 0,
      usedOncePerTurnAbilityIds: const {},
    );
    final def = catalog.require(card.cardId);
    next = next.withBoard(
      controller,
      def.type == .stage
          ? b.copyWith(
              stage: played,
              trash: [...b.trash, ?b.stage?.copyWith(rested: false)],
            )
          : b.copyWith(characters: [...b.characters, played]),
    );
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
    return _reactToPlay(next, controller, played, from: from);
  }

  /// [state] in which [card], just played, has nothing left of the keywords
  /// that it had when it was in play before.
  ///
  /// The oldest keywords stay, so that stored matches go on as they did.
  GameState _asNewCard(GameState state, CardInstance card) => state.copyWith(
    keywordModifiers: [
      for (final m in state.keywordModifiers)
        if (m.targetInstanceId != card.instanceId ||
            m.keyword.index <= CardKeyword.steadfast.index)
          m,
    ],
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
          b.copyWith(trash: trash, hand: [...b.hand, card]),
        );
        break;
      }
    }
    return next;
  }

  GameState _playCharactersFromTrash(
    GameState state,
    PlayerSeat controller,
    List<String> targetIds,
  ) {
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
        rested: false,
        attachedEnergy: 0,
        usedOncePerTurnAbilityIds: const {},
      );
      next = next.withBoard(
        controller,
        b.copyWith(trash: trash, characters: [...b.characters, played]),
      );
      next = _appendLog(
        next,
        actor: controller,
        type: 'cardPlayed',
        kind: 'play',
        sourceInstanceId: played.instanceId,
        message:
            '${controller.name.toUpperCase()} played ${catalog.require(played.cardId).nameWithId} from ${catalog.words.trash}.',
        explained: {played.instanceId},
      );
      next = _asNewCard(next, played);
      next = _reactToPlay(next, controller, played, from: .trash);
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

  // ---------------------------------------------------------------------------
  // Trigger Queue & Conditions
  // ---------------------------------------------------------------------------

  /// Whether [ability] of [source] could happen now: its conditions hold, and
  /// [controller] can pay for it.
  bool couldHappen(
    GameState state,
    PlayerSeat controller,
    CardInstance source,
    CardAbility ability,
  ) => _whyNotTriggered(state, controller, source, ability) == null;

  /// Why [ability] cannot trigger now, or `null` if it can.
  String? _whyNotTriggered(
    GameState state,
    PlayerSeat controller,
    CardInstance source,
    CardAbility ability, {
    String? saves,
  }) {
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
    return _canPayCosts(
      state,
      controller,
      source,
      ability.costs,
      saves: saves,
    )?.message;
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
        ability.toHand != (event.toHandOf != null) ||
        ability.from != null && ability.from != event.from) {
      return false;
    }
    if (ability.by.isNotEmpty &&
        !ability.by.any(
          (cause) => switch (cause) {
            .effect => event.effectOf != null,
            .ownEffect => event.effectOf == controller,
            .opponentEffect => event.effectOf == controller.opponent,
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
    final def = catalog.require(source.cardId);
    final out = <PendingTrigger>[];
    // Most cards have none, and to ask who is silenced takes long.
    if (!def.hasAbilityFor(timing) ||
        state.hasKeyword(source, .silenced, catalog)) {
      return out;
    }
    final saves = timing.replaces ? event?.cards.single : null;
    for (final printed in def.abilitiesFor(timing)) {
      final ability = event == null ? printed : printed.about(event.cards);
      if (event == null
          ? ability.by.isEmpty
          : _isAbout(ability, controller, source, event)) {
        final why = _whyNotTriggered(
          state,
          controller,
          source,
          ability,
          saves: saves,
        );
        if (why != null) {
          _note(state, source.cardId, ability.id, why);
          continue;
        }
        out.add(
          PendingTrigger(
            controller: controller,
            sourceInstanceId: source.instanceId,
            sourceCardId: source.cardId,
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
  ]) => [
    for (final source in state.cardsInPlay(seat))
      ..._collectCardTriggers(state, seat, source, timing, event),
  ];

  // ---------------------------------------------------------------------------
  // Reactions and replacements
  // ---------------------------------------------------------------------------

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
  }) {
    // What was put off before it left was about the card that it was then.
    List<PendingTrigger> detached(List<PendingTrigger> triggers) => [
      for (final t in triggers)
        if (t.delayed) t.withoutCard(card.instanceId) else t,
    ];
    var next = state.copyWith(
      atEndOfTurn: detached(state.atEndOfTurn),
      pendingTriggers: detached(state.pendingTriggers),
    );
    next = _enqueueTriggers(
      next,
      _collectCardTriggers(next, controller, card, .onPlay),
    );
    return switch (catalog.require(card.cardId).type) {
      .character => _react(
        next,
        .onCharacterPlayed,
        _Happening(seen: next, cards: {card.instanceId}, from: from),
      ),
      .event => _reactToEvent(next, card),
      .stage || .leader => next,
    };
  }

  GameState _reactToEvent(GameState state, CardInstance card) => _react(
    state,
    .onEventPlayed,
    _Happening(seen: state, cards: {card.instanceId}),
  );

  GameState _reactToLifeLost(
    GameState before,
    GameState after,
    List<CardInstance> cards, {
    PlayerSeat? effectOf,
    bool inBattle = false,
  }) => _react(
    after,
    .onLifeLost,
    _Happening(
      seen: before,
      cards: {for (final card in cards) card.instanceId},
      effectOf: effectOf,
      inBattle: inBattle,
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
            _Happening(seen: before, cards: {id}, effectOf: effectOf),
          ),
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

  /// [state] with a card in play rested, for an attack or by an effect.
  GameState _rest(
    GameState state,
    PlayerSeat owner,
    String instanceId, {
    PlayerSeat? effectOf,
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
        inBattle: effectOf == null,
      ),
    );
  }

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
      _ => const {},
    },
    remainingEffects: remaining,
  );

  /// [state] with [removal] waiting, or `null` if nothing can replace it.
  GameState? _offerInstead(GameState state, PendingRemoval removal) {
    // What a replacement removes is part of what it replaces, so it does not
    // answer that again.
    final part = state.pendingRemovals.fold(
      removal,
      (part, whole) => whole.offered.fold(part, (p, key) => p.offering(key)),
    );
    return _replacementFor(state, part) == null
        ? null
        : state.copyWith(pendingRemovals: [...state.pendingRemovals, part]);
  }

  /// The next ability that can replace how a card leaves play, with a key for
  /// it. Those of the card itself come first, then those of the turn player.
  (String, PendingTrigger)? _replacementFor(
    GameState state,
    PendingRemoval removal,
  ) {
    if (!catalog.triggersInUse.any((trigger) => trigger.replaces)) {
      return null;
    }
    final savedBy = removal.effect == null
        ? CardKeyword.battleProof
        : removal.isKo
        ? CardKeyword.steadfast
        : null;
    for (final id in removal.targetIds) {
      final card = removal.leaving.contains(id)
          ? state.findInPlay(id)?.$2
          : null;
      if (card == null || _isSaved(state, card, savedBy)) {
        continue;
      }
      final event = _Happening(
        seen: state,
        cards: {id},
        effectOf: removal.effect == null ? null : removal.controller,
        inBattle: removal.effect == null,
        isKo: removal.isKo,
      );
      final all = [
        for (final seat in [state.activePlayer, state.activePlayer.opponent])
          for (final timing in [
            if (removal.isKo) AbilityTrigger.insteadOfKo,
            AbilityTrigger.insteadOfLeaving,
          ])
            ..._collectBoardTriggers(state, seat, timing, event),
      ];
      for (final trigger in [
        ...all.where((t) => t.sourceInstanceId == id),
        ...all.where((t) => t.sourceInstanceId != id),
      ]) {
        final key = '$id ${trigger.sourceInstanceId} ${trigger.abilityId}';
        if (!removal.offered.contains(key)) {
          return (key, trigger);
        }
      }
    }
    return null;
  }

  /// Offers the next replacement for the removal that comes first, or removes
  /// the cards if there is none left.
  GameState _resolveRemoval(GameState state) {
    final removal = state.pendingRemovals.last;
    final others = state.pendingRemovals.sublist(
      0,
      state.pendingRemovals.length - 1,
    );
    if (_replacementFor(state, removal) case (final key, final trigger)) {
      return _resolveTrigger(
        state.copyWith(pendingRemovals: [...others, removal.offering(key)]),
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

  GameState _resolveNextTrigger(GameState state) => _resolveTrigger(
    state.copyWith(pendingTriggers: state.pendingTriggers.sublist(1)),
    state.pendingTriggers.first,
    ask: state.pendingTriggers.first.optional,
  );

  GameState _resolveTrigger(
    GameState state,
    PendingTrigger trigger, {
    bool ask = false,
  }) {
    var next = state;
    GameState skipped(String why) {
      _note(next, trigger.sourceCardId, trigger.abilityId, why);
      return next;
    }

    final inPlay = next.findInPlay(trigger.sourceInstanceId);
    final requiresInPlay =
        !trigger.delayed &&
        trigger.trigger != .onKO &&
        trigger.trigger != .lifeTrigger &&
        trigger.trigger != .counter &&
        trigger.trigger != .onPlay;
    if (requiresInPlay && inPlay == null) {
      return skipped('it has left play');
    }
    final source =
        inPlay?.$2 ??
        CardInstance(
          instanceId: trigger.sourceInstanceId,
          cardId: trigger.sourceCardId,
        );
    if (requiresInPlay && source.attachedEnergy < trigger.energyRequired) {
      return skipped('too little ${catalog.words.energy} is attached');
    }
    if (inPlay != null &&
        !trigger.delayed &&
        next.hasKeyword(source, .silenced, catalog)) {
      return skipped('it is silenced');
    }
    if (trigger.oncePerTurn &&
        source.usedOncePerTurnAbilityIds.contains(trigger.abilityId)) {
      return skipped('it was used in this turn');
    }
    if (!next.conditionsMet(
      trigger.controller,
      trigger.conditions,
      catalog,
      sourceInstanceId: source.instanceId,
    )) {
      return skipped('its conditions no longer hold');
    }
    if (_canPayCosts(
          next,
          trigger.controller,
          source,
          trigger.costs,
          saves: trigger.saves,
        ) !=
        null) {
      return skipped('its cost can no longer be paid');
    }
    if (ask) {
      return next.copyWith(pendingPrompt: ConfirmAbilityPrompt(trigger));
    }
    if (trigger.saves case final saved?) {
      final waiting = next.pendingRemovals;
      next = next.copyWith(
        pendingRemovals: [
          ...waiting.take(waiting.length - 1),
          waiting.last.sparing(saved),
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
      saves: trigger.saves,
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
          ? '${_abilityNameOf(trigger.trigger)} of ${catalog.require(source.cardId).nameWithId} happened.'
          : '${trigger.controller.name.toUpperCase()} used an ability.',
      hidden: isPublic
          ? null
          : '${_abilityNameOf(trigger.trigger)} of '
                '${catalog.require(source.cardId).nameWithId} happened.',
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

  // ---------------------------------------------------------------------------
  // Zone Helpers
  // ---------------------------------------------------------------------------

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
      final def = catalog.require(card.cardId);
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
      next = _appendLog(
        next,
        actor: seat,
        type: 'characterKo',
        kind: 'ko',
        targetInstanceIds: [card.instanceId],
        message:
            "${seat.name.toUpperCase()}'s ${catalog.require(card.cardId).nameWithId} "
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

  GameState _finishMatch(
    GameState state, {
    required PlayerSeat winner,
    required EndReason reason,
    required PlayerSeat actor,
    required String message,
  }) {
    final ended = state.copyWith(
      phase: .gameOver,
      clearBattle: true,
      clearPrompt: true,
      pendingTriggers: const [],
      pendingRemovals: const [],
      winner: winner,
      endReason: reason,
    );
    return _appendLog(
      ended,
      actor: actor,
      type: 'matchEnded',
      kind: 'matchLifecycle',
      message: message,
    );
  }

  GameState _bumpSeq(GameState state) =>
      state.copyWith(sequence: state.sequence + 1);

  /// Adds an entry, and after it others for what has changed besides that.
  /// See [MatchLogWriter.catchUp] for [explained] and [explainsEnergy].
  GameState _appendLog(
    GameState state, {
    required PlayerSeat? actor,
    required String type,
    required String message,
    String? kind,
    String? sourceInstanceId,
    List<String> targetInstanceIds = const [],
    String? abilityId,
    String? hidden,
    PlayerSeat? hiddenFor,
    Set<String> explained = const {},
    bool explainsEnergy = false,
  }) => state.mark == null
      ? state
      : _writer.catchUp(
          state.copyWith(
            log: [
              ...state.log,
              GameLogEntry(
                sequence: state.sequence,
                turnNumber: state.turnNumber,
                actor: actor,
                type: type,
                message: message,
                kind: kind,
                sourceInstanceId: sourceInstanceId,
                targetInstanceIds: targetInstanceIds,
                abilityId: abilityId,
                hidden: hidden,
                hiddenFor: hidden == null ? null : hiddenFor,
              ),
            ],
          ),
          actor: actor,
          sourceInstanceId: sourceInstanceId,
          explained: explained,
          explainsEnergy: explainsEnergy,
        );

  String _namesOf(List<CardInstance> cards) => joinInWords([
    for (final c in cards) catalog.require(c.cardId).nameWithId,
  ]);

  /// The card [id] in play with its power, as in "Name (AB01-001, 5000)".
  String _withPower(GameState state, String id) =>
      switch (state.findInPlay(id)) {
        (final seat, final card) => switch (catalog.require(card.cardId)) {
          final def =>
            '${def.name} (${def.printedId}, '
                '${state.effectivePower(seat, card, catalog)})',
        },
        null => 'a card',
      };

  String _powerNow(GameState state, String id) =>
      switch (state.findInPlay(id)) {
        (final seat, final card) =>
          '. ${catalog.require(card.cardId).nameWithId} now has '
              '${state.effectivePower(seat, card, catalog)} power',
        null => '',
      };

  /// What the log calls an ability with [trigger].
  String _abilityNameOf(AbilityTrigger trigger) => switch (trigger) {
    .onPlay => '[On Play]',
    .whenAttacking => '[When Attacking]',
    .onBlock => '[On Block]',
    .onKO => '[On ${catalog.words.knockedOut}]',
    .activateMain => '[Activate: Main]',
    .counter => '[${catalog.words.counter}]',
    .lifeTrigger => '[${catalog.words.trigger}]',
    .endOfTurn => '[End of Turn]',
    .yourTurnAura => '[Start of Turn]',
    .onOpponentAttack => "[On Opponent's Attack]",
    .onAttacked => '[When Attacked]',
    .endOfOpponentTurn => "[End of Opponent's Turn]",
    .onGameStart => '[Start of Game]',
    _ => 'An ability',
  };

  /// [state] after its player did not use the optional ability of [trigger].
  GameState _declined(GameState state, PendingTrigger trigger) {
    final name = catalog.require(trigger.sourceCardId).nameWithId;
    final isPublic = state.findInPlay(trigger.sourceInstanceId) != null;
    final text =
        '${trigger.controller.name.toUpperCase()} did not use '
        '${_abilityNameOf(trigger.trigger)} of $name.';
    return _appendLog(
      state,
      actor: trigger.controller,
      type: 'abilityDeclined',
      kind: 'ability',
      sourceInstanceId: isPublic ? trigger.sourceInstanceId : null,
      message: isPublic ? text : '',
      hidden: isPublic ? null : text,
      hiddenFor: trigger.controller,
    );
  }

  /// Notes for the hidden part of the log why something did not happen.
  void _note(GameState state, String cardId, String abilityId, String why) =>
      state.mark?.notes.add(
        '${catalog.require(cardId).nameWithId} ($abilityId) did nothing: $why',
      );
}

/// The ability ID of what the rules do by themselves, without any effect.
const _byTheRules = CardAbility.idOfRules;

/// Something that abilities can react to or replace.
@immutable
class const _Happening({
  /// The match as those abilities see [cards].
  required final GameState seen,

  /// The cards that it is about.
  required final Set<String> cards,

  /// Whose effect or cost does it, or `null` if none does.
  final PlayerSeat? effectOf,
  final bool inBattle = false,
  final bool isKo = false,

  /// The only player whose abilities react, if it is about something of theirs.
  final PlayerSeat? whose,

  /// Whose Life card has come to the hand, if it is about that.
  final PlayerSeat? toHandOf,

  /// Where a card came from that was played.
  final TargetZone? from,
  final int count = 1,
});
