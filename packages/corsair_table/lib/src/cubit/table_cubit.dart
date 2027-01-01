import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_looks/corsair_looks.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:meta/meta.dart';
import 'package:realm_protocol/realm_protocol.dart' show Err, Ok;

import '../repositories/local_match_store.dart';
import '../repositories/match_log_store.dart';
import '../repositories/match_picture_repository.dart';
import '../repositories/match_replay_repository.dart';
import '../repositories/match_repository.dart';
import '../repositories/replay_flag_store.dart';
import '../table_changes.dart';
import 'checkpoint.dart';
import 'goldfish_action.dart';
import 'match_logger.dart';
import 'open_replay.dart';
import 'replay_flags.dart';
import 'replay_turns.dart';
import 'table_state.dart';

part 'table/bot_turns.dart';
part 'table/choosing.dart';
part 'table/local_matches.dart';
part 'table/match_logs.dart';
part 'table/online_matches.dart';
part 'table/replays.dart';
part 'table/shared_looks.dart';
part 'table/table_emotes.dart';
part 'table/table_session.dart';

/// Maximum automated opponent actions stepped in a single turn sequence.
const int _maxBotStepsPerTurn = 512;

/// How long to wait before each try to get a lost connection back.
Iterable<Duration> get _reconnectDelays sync* {
  yield const Duration(milliseconds: 500);
  yield const Duration(seconds: 1);
  yield const Duration(seconds: 2);
  // For at least 10 minutes. The server says how the match ended if it did not
  // wait that long.
  for (var tries = 0; tries < 150; tries++) {
    yield const Duration(seconds: 4);
  }
}

/// A random seed for `TableCubit.startSoloBot` and `TableCubit.startGoldfish`,
/// so that each match has other cards.
// Not `1 << 32`, which is 0 in a browser.
int newMatchSeed() => 1 + Random().nextInt(0xFFFFFFFF);

/// Coordinates solo bot, goldfish, both sides, online WebSocket, and deterministic replay
/// match sessions for `GameTableScreen`.
class TableCubit extends _TableSession
    with
        _Emotes,
        _SharedLooks,
        _Choosing,
        _MatchLogs,
        _BotTurns,
        _LocalMatches,
        _Replays,
        _OnlineMatches {
  /// Creates a [TableCubit] backed by [catalog] and an optional
  /// online repository for online play.
  ///
  /// With a local match store, a solo or goldfish match that is still going on
  /// can be continued with [resumeLocalMatch] after the page has closed. The
  /// match log store keeps what [matchLog] gives, also of matches that are over.
  /// The match replay repository has the checkpoints and replays of online
  /// matches; without it, there are none.
  /// The flag store keeps the flags of replays; without it, they go with the
  /// replay.
  /// `appVersion` is the build of the app, for those logs. Tests can give
  /// another [engine].
  ///
  /// The `playerLooks` are what the opponent sees in an online match. Without
  /// the match picture repository, nobody's own pictures are shown there.
  ///
  /// With `openBotThinker`, the bot of a match plans its moves there, so that the
  /// table stays free. Otherwise all of them are made at once.
  TableCubit({
    required super.catalog,
    super.onlineRepository,
    super.matchReplays,
    super.localMatches,
    super.matchLogs,
    super.flagStore,
    super.appVersion,
    super.openBotThinker,
    super.playerLooks,
    super.matchPictures,
    super.engine,
    super.replayStepInterval,
    super.emoteDisplayDuration,
    super.botEmoteDelay,
    super.emoteCooldown,
    super.opponentStepInterval,
    super.reconnectDelay,
    super.nowMs,
  });

  /// How long the coach of an online match may take.
  static const coachPatience = Duration(seconds: 20);

  /// Submits [action] for the active player in local or online modes.
  @override
  Future<void> submitAction(GameAction action) async {
    final current = state;
    if (current is! TableActive || !current.isPlaying) {
      return;
    }
    // Nobody has to wait for the bot to give up.
    if ((current.opponentActing || current.isTurnStarting) &&
        action is! ConcedeAction) {
      return;
    }
    // The bot has already won, only it has not been seen yet.
    if (current.opponentActing && (_localState?.isGameOver ?? false)) {
      skipOpponentSteps();
      return;
    }

    switch (current.mode) {
      case .soloBot || .goldfish || .bothSides:
        _applyLocalPlayerAction(current, action);
      case .online:
        if (current.reconnecting) {
          emit(
            current.copyWith(
              errorBanner: 'Wait until the connection is back.',
              isErrorBrief: true,
            ),
          );
          return;
        }
        final repository = _onlineRepository;
        if (repository == null) {
          emit(
            current.copyWith(
              errorBanner: 'Online match transport is not configured.',
            ),
          );
          return;
        }
        emit(
          current.copyWith(
            clearSelectedHand: true,
            clearSelectedAttacker: true,
            attachingEnergy: false,
            clearErrorBanner: true,
          ),
        );
        try {
          await repository.send(
            SubmitMatchActionMessage(
              expectedSequence: current.projectedState.sequence,
              action: action,
            ),
          );
          // Transport send errors are surfaced cleanly in the banner.
          // ignore: avoid_catches_without_on_clauses
        } catch (error) {
          final latest = state;
          if (!isClosed && latest is TableActive) {
            emit(
              latest.copyWith(errorBanner: 'Failed to submit action: $error'),
            );
          }
        }
      case .replay:
        break;
    }
  }

  /// The table tells what it still shows. Nobody plays while a turn starts, and
  /// the bot and a replay go on once everything was seen.
  void tableShows(TableShowing showing) {
    if (isClosed) return;
    _showing = showing;
    final isStarting = showing == .turnStart;
    if (state case final TableActive table
        when table.isPlaying && table.isTurnStarting != isStarting) {
      emit(table.copyWith(isTurnStarting: isStarting));
    }
    if (showing != .nothing) return;
    final next = _afterShowing;
    _afterShowing = null;
    next?.call();
  }

  /// Dismisses any visible transient error banner.
  void clearErrorBanner() {
    final current = state;
    if (current is TableActive && current.errorBanner != null) {
      emit(current.copyWith(clearErrorBanner: true));
    }
  }

  /// Disconnects any active session and returns to [TableIdle].
  @override
  Future<void> reset() async {
    _stopSessionTimers();
    final generation = _reconnectGeneration;
    await _disconnectOnline();
    // Another match can have begun while the connection closed.
    if (generation != _reconnectGeneration) return;
    _closeBotThinker();
    _clearLocalMatch();
    if (!isClosed) {
      emit(const TableIdle());
    }
  }

  @override
  Future<void> close() async {
    _playerLooks?.removeListener(_updateLooks);
    _stopSessionTimers();
    _closeBotThinker();
    await _disconnectOnline();
    await super.close();
  }

  @override
  void _stopSessionTimers() {
    _stopBotTurn();
    _cancelReconnect();
    _stopEmoteTimers();
    _stopReplayTimer();
  }
}
