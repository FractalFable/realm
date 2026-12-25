import 'package:corsair_core/corsair_core.dart';
import 'package:meta/meta.dart';

/// Play mode active on the game table.
enum TableMode { soloBot, goldfish, online, replay }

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
  final String? selectedHandInstanceId,
  final String? selectedAttackerInstanceId,
  final bool attachingEnergy = false,
  final String? errorBanner,
  final int? replayStep,
  final int? replayTotalSteps,
  final ReplayRecord? replayRecord,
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
  }) => TableActive(
    mode: mode ?? this.mode,
    projectedState: projectedState ?? this.projectedState,
    p1Handle: p1Handle ?? this.p1Handle,
    p2Handle: p2Handle ?? this.p2Handle,
    opponentConnected: opponentConnected ?? this.opponentConnected,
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
          other.selectedHandInstanceId == selectedHandInstanceId &&
          other.selectedAttackerInstanceId == selectedAttackerInstanceId &&
          other.attachingEnergy == attachingEnergy &&
          other.errorBanner == errorBanner &&
          other.replayStep == replayStep &&
          other.replayTotalSteps == replayTotalSteps &&
          other.replayRecord == replayRecord);

  @override
  int get hashCode => Object.hash(
    mode,
    projectedState,
    p1Handle,
    p2Handle,
    opponentConnected,
    selectedHandInstanceId,
    selectedAttackerInstanceId,
    attachingEnergy,
    errorBanner,
    replayStep,
    replayTotalSteps,
    replayRecord,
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
