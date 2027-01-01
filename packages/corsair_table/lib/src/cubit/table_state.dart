import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter/foundation.dart';

import 'replay_flags.dart';

/// Play mode active on the game table.
enum TableMode {
  soloBot,
  goldfish,

  /// One player plays both sides on this device. The table turns, so that the
  /// side that has to decide is always the viewer, at the bottom.
  bothSides,
  online,
  replay;

  /// Whether the match runs on this device, which keeps it.
  bool get isLocal => switch (this) {
    .soloBot || .goldfish || .bothSides => true,
    .online || .replay => false,
  };
}

/// A reaction that a player has just sent.
typedef ActiveEmote = ({MatchEmote emote, int sentAtMs});

/// Until when the player whose move it is has to make it, on the clock of this
/// device.
typedef TurnDeadline = ({PlayerSeat seat, int deadlineMs});

/// Until when a game of a tournament goes on, on the clock of this device, and
/// once that is over, the number of its last turn.
typedef GameDeadline = ({int deadlineMs, int? lastTurn});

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

/// What a player without an account is called. It is no name to put in a
/// sentence: see [TableActive.ownSeat] and [TableActive.ownerOf].
const namelessPlayer = 'You';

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

  /// `null` where players can take as long as they want.
  final TurnDeadline? turnDeadline,

  /// `null` where a game can take as long as it wants.
  final GameDeadline? gameDeadline,

  /// The reactions being shown, by who sent them.
  final Map<PlayerSeat, ActiveEmote> emotes = const {},

  /// Whether the reactions of others are hidden.
  final bool emotesMuted = false,

  /// Whether the viewer has to wait before the next reaction.
  final bool emoteCoolingDown = false,
  final String? selectedHandInstanceId,
  final String? selectedAttackerInstanceId,
  final bool attachingEnergy = false,
  final String? errorBanner,

  /// Whether [errorBanner] only says why nothing happened, so that it can go away
  /// by itself.
  final bool isErrorBrief = false,

  /// How many errors there were, so that the same one again is a new one.
  final int errorCount = 0,
  final int? replayStep,
  final int? replayTotalSteps,
  final ReplayRecord? replayRecord,

  /// Whether the match of the replay is not over yet: two bots play it, and the
  /// next step after the last one is their next move.
  final bool replayGoesOn = false,
  final bool replayPlaying = false,

  /// How many steps auto-play makes in the time of one, see
  /// [ReplayFlag.speeds].
  final num replaySpeed = 1,

  /// Where something happens while the replay plays.
  final ReplayFlags replayFlags = .none,
  final TableLegalHints? legalHints,

  /// Whether the steps of the bot are being shown, one after another. The match
  /// itself is already past them. In a match of [TableMode.bothSides], this is
  /// the moment before the table turns to the other side.
  final bool opponentActing = false,

  /// Whether the table still shows how the turn starts. Nobody plays before the
  /// cards are ready, the card is drawn, and the Energy is there.
  final bool isTurnStarting = false,

  /// Where the player sat in the match of this replay. `null` if they had both
  /// sides, or none.
  final PlayerSeat? replayOwnSeat,

  /// The step of the replay from which this match goes on, or `null` for a match
  /// from its beginning.
  final int? triedFrom,

  /// Whether there will be another match after this one, which was online. `null`
  /// until it is over, and where the server knows no rematch.
  final MatchRematchMessage? rematch,

  /// Whether the server of this online match lets players ask the bot for
  /// advice.
  final bool allowsCoach = false,

  /// Who has asked it so far in this online match.
  final Set<PlayerSeat> coachedSeats = const {},

  /// How each side looks in a match between people, who all have their own look.
  /// One that is missing looks as the app comes. `null` in every other match,
  /// where the player chooses the look of both sides.
  final Map<PlayerSeat, MatchLook>? looks,

  /// The pictures in [looks] that have come so far, by `lookPictureKey`.
  final Map<String, Uint8List> lookPictures = const {},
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

  /// Whether both hands are seen, as when two bots play each other.
  bool get hasOpenHands =>
      bottomBoard.visibleHand != null && topBoard.visibleHand != null;

  /// Display handle for [bottomSeat].
  String get bottomHandle => handleOf(bottomSeat);

  /// Display handle for [topSeat].
  String get topHandle => handleOf(topSeat);

  /// Returns the display handle for [seat].
  String handleOf(PlayerSeat seat) => seat == .p1 ? p1Handle : p2Handle;

  /// The side that is "you" to the player, or `null` if there is none: for
  /// somebody who only watches, and for one who plays both sides. In a replay,
  /// it stays the same from whichever side it is seen.
  PlayerSeat? get ownSeat => switch (mode) {
    .replay => replayOwnSeat,
    .bothSides => null,
    _ => projectedState.viewer.seat,
  };

  /// What starts a sentence about something of [seat]: "Your" or a name.
  String ownerOf(PlayerSeat seat) =>
      seat == ownSeat ? 'Your' : "${handleOf(seat)}'s";

  /// Whether the viewer plays in a match that is still going on.
  bool get isPlaying =>
      mode != .replay &&
      projectedState.viewer.seat != null &&
      !projectedState.isGameOver;

  /// Whether the player tries something else from a moment of a replay. Such a
  /// match counts nowhere.
  bool get isTry => triedFrom != null;

  /// Whether there is somebody to whom the viewer can send reactions.
  bool get hasReactions =>
      projectedState.viewer.seat != null &&
      (mode == .online || mode == .soloBot);

  /// Whether the viewer can currently submit gameplay actions.
  bool get isInteractive => canThink && !isTurnStarting;

  /// Whether the next choice of the viewer is known, also while the turn starts.
  bool get canThink => isPlaying && !opponentActing;

  /// Who has to act now, which is not always the player whose turn it is: the
  /// other one defends, and answers questions. Null after the match.
  PlayerSeat? get actingSeat => projectedState.isGameOver
      ? null
      : projectedState.pendingPrompt?.player ??
            projectedState.battle?.defenderSeat ??
            projectedState.activePlayer;

  /// Whether the viewer has to act in their turn, in any of its phases (no
  /// pending prompt or battle).
  bool get isViewerMainPhase =>
      isInteractive &&
      projectedState.phase == .main &&
      projectedState.pendingPrompt == null &&
      projectedState.battle == null &&
      projectedState.activePlayer == projectedState.viewer.seat;

  /// Whether the phase that the viewer's turn is in allows [action].
  bool allows(RulesAction action, CardCatalog catalog) =>
      isViewerMainPhase &&
      (projectedState.turnPhase(catalog.rules)?.actions.contains(action) ??
          false);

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
    Map<PlayerSeat, ActiveEmote>? emotes,
    bool? emotesMuted,
    bool? emoteCoolingDown,
    String? selectedHandInstanceId,
    bool clearSelectedHand = false,
    String? selectedAttackerInstanceId,
    bool clearSelectedAttacker = false,
    bool? attachingEnergy,
    String? errorBanner,

    /// Is about the new [errorBanner], and `false` for one without it.
    bool isErrorBrief = false,
    bool clearErrorBanner = false,
    int? replayStep,
    int? replayTotalSteps,
    ReplayRecord? replayRecord,
    bool? replayGoesOn,
    bool? replayPlaying,
    num? replaySpeed,
    ReplayFlags? replayFlags,
    TableLegalHints? legalHints,
    bool? opponentActing,
    bool? isTurnStarting,
    MatchRematchMessage? rematch,
    bool clearRematch = false,
    Map<PlayerSeat, MatchLook>? looks,
    Map<String, Uint8List>? lookPictures,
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
    turnDeadline: turnDeadline,
    gameDeadline: gameDeadline,
    emotes: emotes ?? this.emotes,
    emotesMuted: emotesMuted ?? this.emotesMuted,
    emoteCoolingDown: emoteCoolingDown ?? this.emoteCoolingDown,
    selectedHandInstanceId: clearSelectedHand
        ? null
        : (selectedHandInstanceId ?? this.selectedHandInstanceId),
    selectedAttackerInstanceId: clearSelectedAttacker
        ? null
        : (selectedAttackerInstanceId ?? this.selectedAttackerInstanceId),
    attachingEnergy: attachingEnergy ?? this.attachingEnergy,
    errorBanner: clearErrorBanner ? null : (errorBanner ?? this.errorBanner),
    isErrorBrief:
        !clearErrorBanner &&
        (errorBanner == null ? this.isErrorBrief : isErrorBrief),
    errorCount: errorBanner == null || clearErrorBanner
        ? errorCount
        : errorCount + 1,
    replayStep: replayStep ?? this.replayStep,
    replayTotalSteps: replayTotalSteps ?? this.replayTotalSteps,
    replayRecord: replayRecord ?? this.replayRecord,
    replayGoesOn: replayGoesOn ?? this.replayGoesOn,
    replayPlaying: replayPlaying ?? this.replayPlaying,
    replaySpeed: replaySpeed ?? this.replaySpeed,
    replayFlags: replayFlags ?? this.replayFlags,
    legalHints: legalHints ?? this.legalHints,
    opponentActing: opponentActing ?? this.opponentActing,
    isTurnStarting: isTurnStarting ?? this.isTurnStarting,
    replayOwnSeat: replayOwnSeat,
    triedFrom: triedFrom,
    rematch: clearRematch ? null : (rematch ?? this.rematch),
    allowsCoach: allowsCoach,
    coachedSeats: coachedSeats,
    looks: looks ?? this.looks,
    lookPictures: lookPictures ?? this.lookPictures,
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
          other.turnDeadline == turnDeadline &&
          other.gameDeadline == gameDeadline &&
          mapEquals(other.emotes, emotes) &&
          other.emotesMuted == emotesMuted &&
          other.emoteCoolingDown == emoteCoolingDown &&
          other.selectedHandInstanceId == selectedHandInstanceId &&
          other.selectedAttackerInstanceId == selectedAttackerInstanceId &&
          other.attachingEnergy == attachingEnergy &&
          other.errorBanner == errorBanner &&
          other.isErrorBrief == isErrorBrief &&
          other.errorCount == errorCount &&
          other.replayStep == replayStep &&
          other.replayTotalSteps == replayTotalSteps &&
          other.replayRecord == replayRecord &&
          other.replayGoesOn == replayGoesOn &&
          other.replayPlaying == replayPlaying &&
          other.replaySpeed == replaySpeed &&
          other.replayFlags == replayFlags &&
          other.legalHints == legalHints &&
          other.opponentActing == opponentActing &&
          other.isTurnStarting == isTurnStarting &&
          other.replayOwnSeat == replayOwnSeat &&
          other.triedFrom == triedFrom &&
          other.rematch == rematch &&
          other.allowsCoach == allowsCoach &&
          setEquals(other.coachedSeats, coachedSeats) &&
          mapEquals(other.looks, looks) &&
          mapEquals(other.lookPictures, lookPictures));

  @override
  int get hashCode => Object.hash(
    mode,
    projectedState,
    p1Handle,
    p2Handle,
    opponentConnected,
    reconnecting,
    opponentReconnectDeadlineMs,
    Object.hash(turnDeadline, gameDeadline),
    Object.hash(
      emotes[PlayerSeat.p1],
      emotes[PlayerSeat.p2],
      emotesMuted,
      emoteCoolingDown,
    ),
    selectedHandInstanceId,
    selectedAttackerInstanceId,
    attachingEnergy,
    Object.hash(errorBanner, isErrorBrief, errorCount),
    replayStep,
    replayTotalSteps,
    replayRecord,
    replayPlaying,
    replaySpeed,
    legalHints,
    Object.hash(
      opponentActing,
      isTurnStarting,
      replayOwnSeat,
      triedFrom,
      rematch,
      replayGoesOn,
      replayFlags,
    ),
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
              if (state.isBlocker(c, catalog)) c.instanceId,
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
    final rules = catalog.rules;
    final phase = state.turnPhase(rules);
    if (state.phase != .main ||
        phase == null ||
        state.activePlayer != seat ||
        state.pendingPrompt != null) {
      return const TableLegalHints.empty();
    }
    Set<String> targetsOf(CardInstance attacker) => {
      for (final c in [opp.leader, ...opp.characters])
        if (state.canBeAttacked(c, catalog, attacker: attacker)) c.instanceId,
    };
    final noRoom =
        rules.fullBoard == .refuse &&
        own.characters.length >= rules.maxCharacters;
    final mayPlay = phase.actions.contains(RulesAction.play);
    final mayAttach = phase.actions.contains(RulesAction.attach);
    final mayAttack = phase.actions.contains(RulesAction.attack);
    return TableLegalHints(
      playableHandIds: {
        for (final c in own.visibleHand ?? const <CardInstance>[])
          if (mayPlay &&
              state.playCost(own.seat, c, catalog) <= own.activeEnergy &&
              state.mayPlay(own.seat, c, catalog, fromHand: true) &&
              switch (catalog.require(c.cardId).type) {
                .leader => false,
                .character => !noRoom,
                .event || .stage => true,
              })
            c.instanceId,
      },
      energyTargetIds: mayAttach && own.activeEnergy > 0
          ? {
              own.leader.instanceId,
              for (final c in own.characters) c.instanceId,
            }
          : const {},
      attackTargetsByAttacker: {
        if (mayAttack)
          for (final c in [own.leader, ...own.characters])
            if (state.canAttack(c, catalog))
              if (targetsOf(c) case final targets when targets.isNotEmpty)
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
    return s.counterOf(c, cat) > 0 ||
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

/// What the table still shows of what has happened.
enum TableShowing {
  nothing,

  /// Cards move or do something. The player can go on, but the bot waits.
  moves,

  /// A turn starts, and nobody can play yet.
  turnStart,
}
