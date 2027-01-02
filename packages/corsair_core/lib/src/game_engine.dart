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

part 'engine/battle.dart';
part 'engine/costs.dart';
part 'engine/effects.dart';
part 'engine/energy.dart';
part 'engine/life.dart';
part 'engine/log.dart';
part 'engine/main_phase.dart';
part 'engine/prompts.dart';
part 'engine/targets.dart';
part 'engine/triggers.dart';
part 'engine/turn.dart';
part 'engine/zones.dart';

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
          spot: json['spot'] as int?,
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
        'selectRevealedCards' => SelectRevealedCardsAction(
          chosenInstanceIds: [
            for (final id in json['chosenInstanceIds']! as List<Object?>)
              id! as String,
          ],
        ),
        'confirmAbility' => ConfirmAbilityAction(
          use: json['use']! as bool,
          index: json['index'] as int?,
          all: json['all'] as bool? ?? false,
        ),
        'chooseOption' => ChooseOptionAction(
          json['index']! as int,
          spot: json['spot'] as int?,
        ),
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
///
/// A Character goes to the free [spot] (see [BoardView.characterSpots]), or to
/// the first free one. [GameEngine.legalActions] never names one.
@immutable
final class const PlayCardAction({
  required final String handInstanceId,
  final String? trashCharacterInstanceId,
  final int? spot,
}) extends GameAction {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'playCard',
    'handInstanceId': handInstanceId,
    if (trashCharacterInstanceId != null)
      'trashCharacterInstanceId': trashCharacterInstanceId,
    'spot': ?spot,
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

/// Answers a [SelectFromRevealedPrompt] (`null` = take nothing). If the player
/// may take more, the match asks again. Bots choose like this.
@immutable
final class const SelectRevealedCardAction({final String? chosenInstanceId})
    extends GameAction {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'selectRevealed',
    if (chosenInstanceId != null) 'chosenInstanceId': chosenInstanceId,
  };
}

/// Answers a [SelectFromRevealedPrompt] with all the cards that the player
/// wants, in their order, so that they move together.
@immutable
final class SelectRevealedCardsAction extends GameAction {
  /// Creates a [SelectRevealedCardsAction].
  SelectRevealedCardsAction({required List<String> chosenInstanceIds})
    : chosenInstanceIds = List.unmodifiable(chosenInstanceIds);

  /// The first one goes on top, where that matters.
  final List<String> chosenInstanceIds;

  @override
  Map<String, Object?> toJson() => {
    'kind': 'selectRevealedCards',
    'chosenInstanceIds': chosenInstanceIds,
  };
}

/// Answers a [ConfirmAbilityPrompt]: uses an ability that waits, or not.
@immutable
final class const ConfirmAbilityAction({
  required final bool use,

  /// Which of [ConfirmAbilityPrompt.all] to [use] first. Without one, the answer
  /// is only about whether to use the first one, as in matches from before
  /// players chose the order.
  final int? index,

  /// Whether to say no to all of them that are optional, and not only to the
  /// first one.
  final bool all = false,
}) extends GameAction {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'confirmAbility',
    'use': use,
    if (index != null) 'index': index,
    if (all) 'all': true,
  };
}

/// Picks one of the labels of a [ChooseOptionPrompt].
@immutable
final class const ChooseOptionAction(
  final int index, {

  /// The one of [ChooseOptionPrompt.spots] that it is, if the prompt has any.
  /// An app that does not know them leaves it out.
  final int? spot,
}) extends GameAction {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'chooseOption',
    'index': index,
    'spot': ?spot,
  };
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

  /// Gets the match as it is when a turn has ended with all of its effects,
  /// before the next one begins.
  final void Function(GameState state)? onTurnEnded,
}) {
  GameRules get _rules => catalog.rules;

  MatchLogWriter get _writer => MatchLogWriter(catalog);

  /// Who says whether they go first in a match with [seed].
  static PlayerSeat turnOrderChooser(int seed) =>
      SeededRng(seed).nextInt(2).$1 == 0 ? .p1 : .p2;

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
    final (_, rng1) = rng.nextInt(2);
    rng = rng1;
    final decider = turnOrderChooser(seed);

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
      choosers: terms.choosers,
      choosersPlace: terms.choosersPlace,
      placesAtOnce: terms.placesAtOnce,
      choosersOrder: terms.choosersOrder,
      splitsEnds: terms.splitsEnds,
      skipsWhenFull: terms.skipsWhenFull,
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

  /// Like [applyAction], for an action of a match that is played again. One from
  /// before players chose the order of their abilities does not answer that, so
  /// those that had to happen do so in the order of then.
  EngineResult<GameState> replayAction(
    GameState state,
    PlayerSeat actor,
    GameAction action,
  ) {
    final result = applyAction(state, actor, action);
    var next = state;
    var tried = result;
    while (!tried.isOk) {
      final prompt = next.pendingPrompt;
      if (prompt is! ConfirmAbilityPrompt || prompt.canRefuse) {
        return result;
      }
      final value = applyAction(
        next,
        prompt.player,
        const ConfirmAbilityAction(use: true, index: 0),
      ).valueOrNull;
      if (value == null) {
        return result;
      }
      // It was no action of its own.
      next = value.copyWith(sequence: state.sequence);
      tried = applyAction(next, actor, action);
    }
    return tried;
  }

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

  /// The cards that [trigger] saves, without those that have to leave play to
  /// pay for it because no other card can. Empty if it only lets cards leave in
  /// another way.
  List<String> stayingAfter(MatchView state, PendingTrigger trigger) {
    final source =
        state.findInPlay(trigger.sourceInstanceId)?.$2 ??
        _sourceOutOfPlay(trigger);
    final leaving = <String>{};
    for (final cost in trigger.costs) {
      switch (cost) {
        case TrashSelfCost():
          leaving.add(source.instanceId);
        case CardsCost(
              kind: .moveCards || .koCards,
              :final step,
              :final target,
              :final count,
            )
            when target.zones.every((zone) => zone.isInPlay):
          final payers = _payable(
            state,
            trigger.controller,
            source,
            trigger.costs,
            step,
          );
          if (payers.length <= count) {
            leaving.addAll(payers);
          }
        default:
          break;
      }
    }
    return [
      for (final id in trigger.allSaved)
        if (!leaving.contains(id)) id,
    ];
  }

  /// All that a player takes from a search who begins with [first] and goes on as
  /// [next] says, as one answer. So it can be compared with that of a person.
  /// Any other action stays as it is.
  GameAction wholeSearch(
    GameState state,
    PlayerSeat seat,
    GameAction first,
    GameAction Function(GameState state) next,
  ) {
    final taken = <String>[];
    var now = state;
    var action = first;
    while (true) {
      final prompt = now.pendingPrompt;
      if (prompt is! SelectFromRevealedPrompt ||
          taken.isEmpty && prompt.picksLeft < 2 ||
          action is! SelectRevealedCardAction) {
        return first;
      }
      final id = action.chosenInstanceId;
      if (id == null) break;
      taken.add(id);
      final after = applyAction(now, seat, action).valueOrNull;
      if (after == null) return first;
      // What follows can search as well.
      if (after.pendingPrompt case final SelectFromRevealedPrompt more
          when more.picksLeft == prompt.picksLeft - 1 &&
              more.revealedCards.length == prompt.revealedCards.length - 1 &&
              more.revealedCards.every(prompt.revealedCards.contains)) {
        now = after;
        action = next(now);
      } else {
        break;
      }
    }
    return taken.isEmpty
        ? first
        : SelectRevealedCardsAction(chosenInstanceIds: taken);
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
        ConfirmAbilityPrompt(:final others, :final canRefuse) => [
          if (others.isEmpty)
            const ConfirmAbilityAction(use: true)
          else
            for (var i = 0; i <= others.length; i++)
              ConfirmAbilityAction(use: true, index: i),
          if (canRefuse) const ConfirmAbilityAction(use: false),
        ],
        ChooseOptionPrompt(:final labels, :final spots) => [
          for (var i = 0; i < labels.length; i++)
            ChooseOptionAction(i, spot: spots?[i]),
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
          final def = catalog.of(card);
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
      final def = catalog.of(card);
      final cost = state.playCost(actor, card, catalog);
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
      final def = catalog.of(card);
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

  /// Whether [ability] of [source] could happen now: its conditions hold, and
  /// [controller] can pay for it.
  bool couldHappen(
    GameState state,
    PlayerSeat controller,
    CardInstance source,
    CardAbility ability,
  ) => _whyNotTriggered(state, controller, source, ability) == null;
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

  /// The player of the Character whose effect does it, if one does.
  final PlayerSeat? characterOf,
  final bool inBattle = false,
  final bool isKo = false,

  /// The only player whose abilities react, if it is about something of theirs.
  final PlayerSeat? whose,

  /// Whose Life card has come to the hand, if it is about that.
  final PlayerSeat? toHandOf,

  /// Where a card came from that was played.
  final TargetZone? from,

  /// Whether a card that left play is in the hand of its player now.
  final bool isInHand = false,
  final int count = 1,
});
