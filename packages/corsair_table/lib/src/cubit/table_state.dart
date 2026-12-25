import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:meta/meta.dart';

/// Play mode active on the game table.
enum TableMode { soloBot, goldfish, online, replay }

/// Transient preset emote displayed above a player seat.
typedef ActiveEmote = ({PlayerSeat seat, MatchEmote emote, int sentAtMs});

/// UI state emitted by `TableCubit`.
@immutable
sealed class TableState {
  const TableState();
}

/// No match or replay is currently loaded on the table.
@immutable
final class const TableIdle() extends TableState {
  @override
  bool operator ==(Object other) => other is TableIdle;

  @override
  int get hashCode => (TableIdle).hashCode;
}

/// Waiting for an online match WebSocket connection and initial snapshot.
@immutable
final class const TableConnecting({final String? matchId}) extends TableState {
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is TableConnecting && other.matchId == matchId);

  @override
  int get hashCode => Object.hash(TableConnecting, matchId);
}

/// Active playmat state for solo, goldfish, online, or replay viewing.
@immutable
final class const TableActive({
  required final TableMode mode,
  required final ProjectedGameState projectedState,
  required final String p1Handle,
  required final String p2Handle,
  final bool opponentConnected = true,
  final bool reconnecting = false,
  final int? opponentReconnectDeadlineMs,
  final ActiveEmote? activeEmote,
  final bool emotesMuted = false,
  final String? selectedHandInstanceId,
  final String? selectedAttackerInstanceId,
  final bool attachingEnergy = false,
  final String? errorBanner,
  final int? replayStep,
  final int? replayTotalSteps,
  final ReplayRecord? replayRecord,
  final bool replayPlaying = false,
  final int replaySpeed = 1,
  final TableLegalHints? legalHints,
}) extends TableState {
  /// Seat rendered at the bottom of the playmat (always the viewer's seat, or
  /// P1 when spectating).
  PlayerSeat get bottomSeat => projectedState.viewer == .p2 ? .p2 : .p1;

  /// Seat rendered at the top of the playmat.
  PlayerSeat get topSeat => bottomSeat.opponent;

  /// Board rendered at the bottom of the playmat.
  ProjectedPlayerBoard get bottomBoard => projectedState.boardOf(bottomSeat);

  /// Board rendered at the top of the playmat.
  ProjectedPlayerBoard get topBoard => projectedState.boardOf(topSeat);

  /// Display handle for [bottomSeat].
  String get bottomHandle => handleOf(bottomSeat);

  /// Display handle for [topSeat].
  String get topHandle => handleOf(topSeat);

  /// Returns the display handle for [seat].
  String handleOf(PlayerSeat seat) => seat == .p1 ? p1Handle : p2Handle;

  /// Whether the viewer can currently submit gameplay actions.
  bool get isInteractive =>
      mode != .replay &&
      projectedState.viewer.seat != null &&
      !projectedState.isGameOver;

  /// Whether it is the viewer's open Main Phase (no pending prompt or battle).
  bool get isViewerMainPhase =>
      isInteractive &&
      projectedState.phase == .main &&
      projectedState.pendingPrompt == null &&
      projectedState.battle == null &&
      projectedState.activePlayer == projectedState.viewer.seat;

  /// Whether the viewer is currently the defender in an active battle step.
  bool get isViewerDefending =>
      isInteractive &&
      projectedState.pendingPrompt == null &&
      projectedState.battle != null &&
      projectedState.battle!.defenderSeat == projectedState.viewer.seat;

  /// Returns a copy with selectively updated fields.
  TableActive copyWith({
    TableMode? mode,
    ProjectedGameState? projectedState,
    String? p1Handle,
    String? p2Handle,
    bool? opponentConnected,
    bool? reconnecting,
    int? opponentReconnectDeadlineMs,
    bool clearOpponentReconnectDeadline = false,
    ActiveEmote? activeEmote,
    bool clearActiveEmote = false,
    bool? emotesMuted,
    String? selectedHandInstanceId,
    bool clearSelectedHand = false,
    String? selectedAttackerInstanceId,
    bool clearSelectedAttacker = false,
    bool? attachingEnergy,
    String? errorBanner,
    bool clearErrorBanner = false,
    int? replayStep,
    int? replayTotalSteps,
    ReplayRecord? replayRecord,
    bool? replayPlaying,
    int? replaySpeed,
    TableLegalHints? legalHints,
  }) => TableActive(
    mode: mode ?? this.mode,
    projectedState: projectedState ?? this.projectedState,
    p1Handle: p1Handle ?? this.p1Handle,
    p2Handle: p2Handle ?? this.p2Handle,
    opponentConnected: opponentConnected ?? this.opponentConnected,
    reconnecting: reconnecting ?? this.reconnecting,
    opponentReconnectDeadlineMs: clearOpponentReconnectDeadline
        ? null
        : (opponentReconnectDeadlineMs ?? this.opponentReconnectDeadlineMs),
    activeEmote: clearActiveEmote ? null : (activeEmote ?? this.activeEmote),
    emotesMuted: emotesMuted ?? this.emotesMuted,
    selectedHandInstanceId: clearSelectedHand
        ? null
        : (selectedHandInstanceId ?? this.selectedHandInstanceId),
    selectedAttackerInstanceId: clearSelectedAttacker
        ? null
        : (selectedAttackerInstanceId ?? this.selectedAttackerInstanceId),
    attachingEnergy: attachingEnergy ?? this.attachingEnergy,
    errorBanner: clearErrorBanner ? null : (errorBanner ?? this.errorBanner),
    replayStep: replayStep ?? this.replayStep,
    replayTotalSteps: replayTotalSteps ?? this.replayTotalSteps,
    replayRecord: replayRecord ?? this.replayRecord,
    replayPlaying: replayPlaying ?? this.replayPlaying,
    replaySpeed: replaySpeed ?? this.replaySpeed,
    legalHints: legalHints ?? this.legalHints,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is TableActive &&
          other.mode == mode &&
          other.projectedState == projectedState &&
          other.p1Handle == p1Handle &&
          other.p2Handle == p2Handle &&
          other.opponentConnected == opponentConnected &&
          other.reconnecting == reconnecting &&
          other.opponentReconnectDeadlineMs == opponentReconnectDeadlineMs &&
          other.activeEmote == activeEmote &&
          other.emotesMuted == emotesMuted &&
          other.selectedHandInstanceId == selectedHandInstanceId &&
          other.selectedAttackerInstanceId == selectedAttackerInstanceId &&
          other.attachingEnergy == attachingEnergy &&
          other.errorBanner == errorBanner &&
          other.replayStep == replayStep &&
          other.replayTotalSteps == replayTotalSteps &&
          other.replayRecord == replayRecord &&
          other.replayPlaying == replayPlaying &&
          other.replaySpeed == replaySpeed &&
          other.legalHints == legalHints);

  @override
  int get hashCode => Object.hash(
    mode,
    projectedState,
    p1Handle,
    p2Handle,
    opponentConnected,
    reconnecting,
    opponentReconnectDeadlineMs,
    activeEmote,
    emotesMuted,
    selectedHandInstanceId,
    selectedAttackerInstanceId,
    attachingEnergy,
    errorBanner,
    replayStep,
    replayTotalSteps,
    replayRecord,
    replayPlaying,
    replaySpeed,
    legalHints,
  );
}

/// Fatal table setup or connection error.
@immutable
final class const TableError(final String message) extends TableState {
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is TableError && other.message == message);

  @override
  int get hashCode => Object.hash(TableError, message);
}

/// Derived combat and card lookup helpers on [ProjectedGameState].
extension ProjectedGameStateMetrics on ProjectedGameState {
  /// Computes effective combat power of [card] owned by [owner].
  int effectivePower(PlayerSeat owner, CardInstance card, CardCatalog catalog) {
    final def = catalog.require(card.cardId);
    var power = def.power ?? 0;
    if (owner == activePlayer) {
      power += card.attachedEnergy * 1000;
    }
    for (final mod in powerModifiers) {
      if (mod.targetInstanceId == card.instanceId) {
        power += mod.delta;
      }
    }
    if (battle != null && battle!.targetInstanceId == card.instanceId) {
      power += battle!.counterPowerBonus;
    }
    return power;
  }

  /// Computes effective Energy cost of [card] clamped to `>= 0`.
  int effectiveCost(CardInstance card, CardCatalog catalog) {
    final def = catalog.require(card.cardId);
    var cost = def.cost ?? 0;
    for (final mod in costModifiers) {
      if (mod.targetInstanceId == card.instanceId) {
        cost += mod.delta;
      }
    }
    return cost < 0 ? 0 : cost;
  }

  /// Returns unique temporary [CardKeyword]s currently granted to
  /// [cardInstanceId].
  Set<CardKeyword> grantedKeywordsFor(String cardInstanceId) => {
    for (final mod in keywordModifiers)
      if (mod.targetInstanceId == cardInstanceId) mod.keyword,
  };

  /// Finds a card instance currently in play (Leader, Character, or Stage).
  (PlayerSeat, CardInstance)? findInPlay(String instanceId) {
    for (final board in [p1, p2]) {
      if (board.leader.instanceId == instanceId) {
        return (board.seat, board.leader);
      }
      for (final character in board.characters) {
        if (character.instanceId == instanceId) {
          return (board.seat, character);
        }
      }
      if (board.stage?.instanceId == instanceId) {
        return (board.seat, board.stage!);
      }
    }
    return null;
  }
}

/// Precomputed legal action source and target IDs for highlighting and drag
/// validation on the playmat.
@immutable
final class TableLegalHints {
  /// Creates [TableLegalHints] with unmodifiable sets and maps.
  TableLegalHints({
    Set<String> playableHandIds = const {},
    Set<String> counterHandIds = const {},
    Set<String> energyTargetIds = const {},
    Map<String, Set<String>> attackTargetsByAttacker = const {},
    Set<String> blockerIds = const {},
    Set<String> promptTargetIds = const {},
  }) : playableHandIds = Set.unmodifiable(playableHandIds),
       counterHandIds = Set.unmodifiable(counterHandIds),
       energyTargetIds = Set.unmodifiable(energyTargetIds),
       attackTargetsByAttacker = Map.unmodifiable({
         for (final e in attackTargetsByAttacker.entries)
           e.key: Set<String>.unmodifiable(e.value),
       }),
       blockerIds = Set.unmodifiable(blockerIds),
       promptTargetIds = Set.unmodifiable(promptTargetIds);

  /// Derives exact legal hints from [GameEngine.legalActions].
  factory TableLegalHints.fromLegalActions(List<GameAction> actions) {
    final (play, cnt, nrg, blk, prm) = (
      <String>{},
      <String>{},
      <String>{},
      <String>{},
      <String>{},
    );
    final atk = <String, Set<String>>{};
    for (final a in actions) {
      switch (a) {
        case PlayCardAction(:final handInstanceId):
          play.add(handInstanceId);
        case PlayCounterCardAction(:final handInstanceId):
          cnt.add(handInstanceId);
        case AttachEnergyAction(:final targetInstanceId):
          nrg.add(targetInstanceId);
        case DeclareAttackAction(
          :final attackerInstanceId,
          :final targetInstanceId,
        ):
          atk.putIfAbsent(attackerInstanceId, () => {}).add(targetInstanceId);
        case DeclareBlockerAction(:final blockerInstanceId?):
          blk.add(blockerInstanceId);
        case SelectTargetsAction(:final targetInstanceIds):
          prm.addAll(targetInstanceIds);
        default:
          break;
      }
    }
    return TableLegalHints(
      playableHandIds: play,
      counterHandIds: cnt,
      energyTargetIds: nrg,
      attackTargetsByAttacker: atk,
      blockerIds: blk,
      promptTargetIds: prm,
    );
  }

  /// Fallback hints derived from [ProjectedGameState] when no local engine
  /// state is available (e.g. online matches).
  factory TableLegalHints.fromProjectedState(
    ProjectedGameState state,
    CardCatalog catalog,
  ) {
    final seat = state.viewer.seat;
    if (seat == null || state.isGameOver) return const TableLegalHints.empty();
    if (state.pendingPrompt
        case VisiblePrompt(prompt: final SelectTargetsPrompt p)
        when p.player == seat) {
      return TableLegalHints(promptTargetIds: p.candidateInstanceIds.toSet());
    }
    final own = state.boardOf(seat);
    final opp = state.boardOf(seat.opponent);
    if (state.battle case final b?) {
      if (b.defenderSeat != seat) return const TableLegalHints.empty();
      if (b.step == .block) {
        return TableLegalHints(
          blockerIds: {
            for (final c in own.characters)
              if (!c.rested &&
                  c.instanceId != b.targetInstanceId &&
                  catalog.require(c.cardId).hasKeyword(.blocker))
                c.instanceId,
          },
        );
      }
      if (b.step == .counter && own.visibleHand != null) {
        return TableLegalHints(
          counterHandIds: {
            for (final c in own.visibleHand!)
              if (_canCounter(state, own, c, catalog)) c.instanceId,
          },
        );
      }
      return const TableLegalHints.empty();
    }
    if (state.phase != .main ||
        state.activePlayer != seat ||
        state.pendingPrompt != null) {
      return const TableLegalHints.empty();
    }
    final targets = {
      opp.leader.instanceId,
      for (final c in opp.characters)
        if (c.rested) c.instanceId,
    };
    final canAtk = !(state.turnNumber == 1 && state.firstPlayer == seat);
    return TableLegalHints(
      playableHandIds: {
        for (final c in own.visibleHand ?? const <CardInstance>[])
          if (state.effectiveCost(c, catalog) <= own.activeEnergy &&
              catalog.require(c.cardId).type != .leader)
            c.instanceId,
      },
      energyTargetIds: own.activeEnergy > 0
          ? {
              own.leader.instanceId,
              for (final c in own.characters) c.instanceId,
            }
          : const {},
      attackTargetsByAttacker: {
        if (canAtk && !own.leader.rested) own.leader.instanceId: targets,
        if (canAtk)
          for (final c in own.characters)
            if (!c.rested &&
                (c.turnPlayed < state.turnNumber ||
                    catalog.require(c.cardId).hasKeyword(.rush)))
              c.instanceId: targets,
      },
    );
  }

  /// Empty legal hints.
  const TableLegalHints.empty()
    : playableHandIds = const {},
      counterHandIds = const {},
      energyTargetIds = const {},
      attackTargetsByAttacker = const {},
      blockerIds = const {},
      promptTargetIds = const {};

  final Set<String> playableHandIds;
  final Set<String> counterHandIds;
  final Set<String> energyTargetIds;
  final Map<String, Set<String>> attackTargetsByAttacker;
  final Set<String> blockerIds;
  final Set<String> promptTargetIds;

  static bool _canCounter(
    ProjectedGameState s,
    ProjectedPlayerBoard own,
    CardInstance c,
    CardCatalog cat,
  ) {
    final d = cat.require(c.cardId);
    return (d.type == .character && d.counter > 0) ||
        (d.type == .event &&
            d.abilitiesFor(.counter).isNotEmpty &&
            own.activeEnergy >= s.effectiveCost(c, cat));
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is TableLegalHints &&
          _setEq(playableHandIds, other.playableHandIds) &&
          _setEq(counterHandIds, other.counterHandIds) &&
          _setEq(energyTargetIds, other.energyTargetIds) &&
          _setEq(blockerIds, other.blockerIds) &&
          _setEq(promptTargetIds, other.promptTargetIds) &&
          attackTargetsByAttacker.length ==
              other.attackTargetsByAttacker.length &&
          attackTargetsByAttacker.entries.every(
            (e) =>
                other.attackTargetsByAttacker[e.key] != null &&
                _setEq(e.value, other.attackTargetsByAttacker[e.key]!),
          ));

  @override
  int get hashCode => Object.hash(
    Object.hashAllUnordered(playableHandIds),
    Object.hashAllUnordered(counterHandIds),
    Object.hashAllUnordered(energyTargetIds),
    Object.hashAllUnordered(blockerIds),
    Object.hashAllUnordered(promptTargetIds),
    attackTargetsByAttacker.length,
  );
}

bool _setEq(Set<String> a, Set<String> b) =>
    a.length == b.length && a.containsAll(b);
