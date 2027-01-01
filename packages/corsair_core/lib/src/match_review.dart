import 'dart:math' as math;

import 'package:meta/meta.dart';

import 'bot_thoughts.dart';
import 'card_catalog.dart';
import 'game_engine.dart';
import 'game_state.dart';
import 'planning_bot.dart';
import 'projector.dart';

/// What somebody decided, in short. A player learns from what moves have in
/// common, not from one alone.
enum MoveKind {
  /// Keeping the first hand, or drawing a new one.
  hand,
  energy,
  play,
  ability,
  attack,

  /// Ending the turn or a part of it.
  endTurn,
  block,
  counter,

  /// Letting an attack through, without a block or without more counters.
  letThrough,

  /// What an effect or a Life card asked.
  choice,
  giveUp;

  /// The kind of [action].
  static MoveKind of(GameAction action) => switch (action) {
    MulliganAction() => .hand,
    AttachEnergyAction() => .energy,
    PlayCardAction() => .play,
    ActivateAbilityAction() => .ability,
    DeclareAttackAction() => .attack,
    EndMainPhaseAction() => .endTurn,
    DeclareBlockerAction(blockerInstanceId: null) ||
    PassCounterStepAction() => .letThrough,
    DeclareBlockerAction() => .block,
    PlayCounterCardAction() => .counter,
    ConcedeAction() => .giveUp,
    ChooseTurnOrderAction() ||
    ResolveLifeTriggerAction() ||
    SelectTargetsAction() ||
    SelectRevealedCardAction() ||
    SelectRevealedCardsAction() ||
    ConfirmAbilityAction() ||
    ChooseOptionAction() ||
    ArrangeCardsAction() => .choice,
  };
}

/// What a [PlanningBot] thinks of one decision of a player.
///
/// It is an estimate: the bot plays only this turn through, guesses the hidden
/// cards, and misjudges some cards.
@immutable
class const ReviewedMove({
  /// How many actions there were before it. The table at that step is what the
  /// player saw.
  required final int step,
  required final int turn,

  /// What the player did, in words for players.
  required final String played,
  required final MoveKind kind,

  /// How likely the player still won after it, from 0 to 1.
  required final double chance,

  /// What the bot would have done, or `null` if that is no better, as far as it
  /// can tell.
  final String? better,

  /// The kind of [better].
  final MoveKind? betterKind,

  /// How likely the player would have won after [better].
  final double? betterChance,

  /// How likely the attacks of this turn would have won the match, if [played]
  /// gave that up.
  final double? winMissed,
}) {
  /// Decodes what [toJson] wrote.
  factory ReviewedMove.fromJson(Map<String, Object?> json) => ReviewedMove(
    step: json['step']! as int,
    turn: json['turn']! as int,
    played: json['played']! as String,
    kind: .values.byName(json['kind']! as String),
    chance: (json['chance']! as num).toDouble(),
    better: json['better'] as String?,
    betterKind: switch (json['betterKind']) {
      final String name => .values.byName(name),
      _ => null,
    },
    betterChance: (json['betterChance'] as num?)?.toDouble(),
    winMissed: (json['winMissed'] as num?)?.toDouble(),
  );

  /// How much of the chance to win the player gave away, from 0 to 1.
  double get loss => switch (betterChance) {
    final better? => math.max(0, better - chance),
    null => 0,
  };

  /// Encodes this move to JSON.
  Map<String, Object?> toJson() => {
    'step': step,
    'turn': turn,
    'played': played,
    'kind': kind.name,
    'chance': chance,
    'better': ?better,
    'betterKind': ?betterKind?.name,
    'betterChance': ?betterChance,
    'winMissed': ?winMissed,
  };

  @override
  bool operator ==(Object other) =>
      other is ReviewedMove &&
      other.step == step &&
      other.turn == turn &&
      other.played == played &&
      other.kind == kind &&
      other.chance == chance &&
      other.better == better &&
      other.betterKind == betterKind &&
      other.betterChance == betterChance &&
      other.winMissed == winMissed;

  @override
  int get hashCode => Object.hash(
    step,
    turn,
    played,
    kind,
    chance,
    better,
    betterKind,
    betterChance,
    winMissed,
  );
}

/// Compares what the player at [seat] did in a finished match with what a
/// [PlanningBot] would have done with the same knowledge.
///
/// No decision needs the result of another, so several of these can share the
/// [decisions] of one match.
class MatchReviewer {
  /// Plays the match in [record] again. Stops where an action is refused today.
  MatchReviewer(this.catalog, ReplayRecord record, this.seat)
    : _actions = record.actions,
      _engine = GameEngine(catalog, writesLog: false),
      _bot = PlanningBot(
        catalog,
        // Nobody waits for a move here, so it can think longer than in a match.
        effort: const PlanningEffort(guesses: 9, moves: 12),
        weights: catalog.manifest.bot ?? const PlanningWeights(),
      ) {
    var state = _engine
        .createMatch(
          matchId: record.matchId,
          p1Deck: record.p1Deck,
          p2Deck: record.p2Deck,
          seed: record.seed,
          terms: record.terms,
        )
        .valueOrNull;
    for (final ReplayActionEntry(:actor, :action) in record.actions) {
      if (state == null) {
        break;
      }
      _states.add(state);
      state = _engine.replayAction(state, actor, action).valueOrNull;
    }
    if (state != null) {
      _states.add(state);
    }
  }

  final CardCatalog catalog;

  /// Whose decisions these are.
  final PlayerSeat seat;
  final List<ReplayActionEntry> _actions;
  final GameEngine _engine;
  final PlanningBot _bot;

  /// The match before each action, and at its end.
  final List<GameState> _states = [];

  /// A difference that is smaller says nothing.
  static const _least = 0.04;

  /// Whoever gives up is only told so if the match was still open.
  static const _leastToGiveUp = 0.25;

  /// Guesses of the hidden cards for each decision. After [_firstGuesses], only
  /// those go on in which there may be a difference.
  static const _guesses = 36;
  static const _firstGuesses = 12;

  /// Guesses for a move that looks worse, with a careful rest of the turn. A
  /// third of such moves had left the win open.
  static const _carefulGuesses = 12;

  /// The [ReviewedMove.step] of each decision in which [seat] had a choice. Who
  /// gave up while the opponent had to act had none, so that is not one.
  late final List<int> decisions = [
    for (var i = 0; i + 1 < _states.length; i++)
      if (_actions[i].actor == seat &&
          _states[i].pendingPrompt is! ChooseTurnOrderPrompt &&
          !asksForSpot(_states[i].pendingPrompt) &&
          _engine.legalActions(_states[i], seat).length > 1)
        i,
  ];

  /// What the bot thinks of the decision at [step], one of [decisions].
  ///
  /// It plays the rest of the turn carefully only after a move that looks worse
  /// than another, so the chance after other moves can be too low. With
  /// [isCareful], it always does. That takes much longer.
  ReviewedMove review(int step, {bool isCareful = false}) {
    final state = _states[step];
    final played = _actions[step].action;
    final planned = _bot.decide(state, seat);
    final best = played is SelectRevealedCardsAction
        ? _engine.wholeSearch(
            state,
            seat,
            planned.action,
            (now) => _bot.decide(now, seat).action,
          )
        : planned.action;
    final isSame =
        PlanningBot.distinctMoves(state, seat, [played], best).length == 1 &&
        played is! ConcedeAction;
    final results = <List<double>>[];
    for (final result in _bot.tryOut(state, seat, [
      played,
      if (!isSame) best,
    ])) {
      results.add(result);
      if (results.length >= _guesses ||
          results.length == _firstGuesses && (isSame || !_mayDiffer(results))) {
        break;
      }
    }
    final winMissed = isSame ? null : _winMissed(step);
    double mean(int move) =>
        results.fold<double>(0, (sum, result) => sum + result[move]) /
        results.length;
    if (isCareful ||
        !isSame && math.max(mean(1), winMissed ?? 0) - mean(0) >= _least) {
      final careful = _bot
          .tryOut(state, seat, [played, if (!isSame) best], isCareful: true)
          .take(_carefulGuesses)
          .toList();
      results
        ..clear()
        ..addAll(careful);
    }
    final chance = mean(0);
    // The attacks of a whole turn are worked out more exactly than played.
    final bestChance = isSame ? chance : math.max(mean(1), winMissed ?? 0);
    final isWorse =
        winMissed != null && bestChance - chance >= _least ||
        !isSame &&
            bestChance - chance >=
                (played is ConcedeAction ? _leastToGiveUp : _least) &&
            _isSure(results);
    String told(GameAction action) =>
        moveInWords(catalog, state, action, seenBy: seat);
    return ReviewedMove(
      step: step,
      turn: state.turnNumber,
      played: told(played),
      kind: .of(played),
      chance: chance,
      better: isWorse ? told(best) : null,
      betterKind: isWorse ? .of(best) : null,
      betterChance: isWorse ? bestChance : null,
      winMissed: isWorse ? winMissed : null,
    );
  }

  /// How likely the attacks of this turn won before the action at [step], if it
  /// gave that up. An attack on the Leader never does: what the opponent then
  /// had was luck.
  double? _winMissed(int step) {
    final before = _bot.winNowOf(_states[step], seat) ?? 0;
    if (before < 0.5) {
      return null;
    }
    final turn = _states[step].turnNumber;
    final leader = _states[step].boardOf(seat.opponent).leader.instanceId;
    if (_actions[step].action case DeclareAttackAction(:final targetInstanceId)
        when targetInstanceId == leader) {
      return null;
    }
    for (final state in _states.skip(step + 1)) {
      if (state.isGameOver && state.winner == seat) {
        return null;
      }
      if (state.isGameOver || state.turnNumber != turn) {
        return before;
      }
      if (state.pendingPrompt == null && state.battle == null) {
        final after = _bot.winNowOf(state, seat) ?? 0;
        return before - after >= 0.2 ? before : null;
      }
    }
    // Nobody knows how this turn went on.
    return null;
  }

  /// Whether more guesses could still show that the second move is better.
  static bool _mayDiffer(List<List<double>> results) {
    final (:mean, :error) = _leadOf(results);
    return mean + 2 * error >= _least;
  }

  /// Whether the second move is better by more than chance.
  static bool _isSure(List<List<double>> results) {
    final (:mean, :error) = _leadOf(results);
    return mean > 2 * error;
  }

  /// How far the second move is ahead of the first, and how far that can be off.
  static ({double mean, double error}) _leadOf(List<List<double>> results) {
    final leads = [for (final result in results) result[1] - result[0]];
    final mean =
        leads.fold<double>(0, (sum, lead) => sum + lead) / leads.length;
    final spread = leads.fold<double>(
      0,
      (sum, lead) => sum + (lead - mean) * (lead - mean),
    );
    return (
      mean: mean,
      error: math.sqrt(spread / (leads.length - 1) / leads.length),
    );
  }
}
