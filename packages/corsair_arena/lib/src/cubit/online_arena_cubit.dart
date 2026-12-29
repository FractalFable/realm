import 'dart:async';
import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_protocol/realm_protocol.dart';

import '../repositories/online_arena_repository.dart';
import 'arena_game.dart';
import 'online_arena_state.dart';

/// Leads the player through a run that the server keeps, and looks for their
/// opponents. It goes on with that on every page of the app.
class OnlineArenaCubit extends Cubit<OnlineArenaState> implements ArenaGame {
  /// Creates the cubit. Call [load] next.
  OnlineArenaCubit({
    required this.engine,
    required this._repository,
    this.onMatchFound,
    this.reconnect,
    this._wasWaiting = false,
  }) : super(const OnlineArenaLoading());

  @override
  final ArenaEngine engine;

  final OnlineArenaRepository _repository;

  /// Opens the match that the player has waited for. Their time already runs.
  final void Function(String matchId)? onMatchFound;

  /// Signs the player in again if the server could not be reached. See [retry].
  final Future<void> Function()? reconnect;

  /// Goes up when another player may be signed in, so that answers from before
  /// are dropped.
  int _turn = 0;

  /// Ends with the last request. They go one after another, because an answer
  /// says how everything stands, and an older one must not undo a newer one.
  Future<void> _requests = Future.value();

  /// Whether the player waited for an opponent in the cubit before this one.
  /// Their match may have begun before the first answer to this one.
  bool _wasWaiting;

  /// Whether the player waits for an opponent, for the cubit after this one.
  bool get isWaiting => switch (state) {
    OnlineArenaReady(:final waited) => waited != null,
    OnlineArenaLoading() => _wasWaiting,
    OnlineArenaSignedOut() || OnlineArenaFailure() => false,
  };

  Timer? _nextSearch;
  final Set<String> _matches = {};

  /// Whether the match with [matchId] is one of these runs, as far as this has
  /// heard of it.
  bool hasMatch(String matchId) => _matches.contains(matchId);

  /// Shows the run of whoever is signed in now.
  Future<void> load() async {
    if (_turn++ > 0) {
      _wasWaiting = false; // That was perhaps somebody else.
    }
    _nextSearch?.cancel();
    if (isClosed) {
      return;
    }
    if (!_repository.isSignedIn) {
      emit(
        _repository.isServerGone
            ? const OnlineArenaFailure('The server cannot be reached.')
            : const OnlineArenaSignedOut(),
      );
      return;
    }
    emit(const OnlineArenaLoading());
    await _ask(_repository.load);
  }

  /// Asks how things stand, as after a match.
  Future<void> refresh() async {
    if (state is OnlineArenaLoading && !_repository.isSignedIn) {
      return; // It is not clear yet who is here. Then somebody calls [load].
    }
    if (state case OnlineArenaReady() || OnlineArenaLoading()) {
      await _ask(_repository.load);
    } else {
      await load();
    }
  }

  /// Tries again after a failure.
  Future<void> retry() async {
    if (!_repository.isSignedIn && _repository.isServerGone) {
      final turn = ++_turn;
      emit(const OnlineArenaLoading());
      await reconnect?.call();
      if (isClosed || turn != _turn) {
        return; // Whoever is signed in now is shown already.
      }
    }
    await load();
  }

  /// Begins a run.
  Future<void> start() => _act(_repository.start);

  @override
  void startAgain() => unawaited(start());

  @override
  void take(ArenaStep step, {required ArenaView seen}) => unawaited(
    _act(
      () => _repository.take(
        ArenaStepRequest(runId: seen.id, seen: seen.run.steps, step: step),
      ),
    ),
  );

  /// Looks for an opponent, until there is one or the player [stop]s.
  Future<void> find() => _act(_repository.find, isSearch: true);

  /// Stops looking for an opponent.
  Future<void> stop() => _act(_repository.stop, isSearch: true);

  /// Does what the player asked for, unless the last thing is still on its way.
  Future<void> _act(
    Future<ApiResult<OnlineArenaDto>> Function() request, {
    bool isSearch = false,
  }) async {
    // A question about the end of the run can be open longer than this.
    if (isClosed) {
      return;
    }
    if (state case final OnlineArenaReady ready when !ready.isBusy) {
      _nextSearch?.cancel();
      emit(ready.copyWith(isBusy: true, problem: null));
      await _ask(request, isAction: true, isSearch: isSearch);
    }
  }

  /// Asks again for an opponent, so that the server knows that somebody waits.
  Future<void> _searchOn() => _ask(_repository.find, isSearch: true);

  Future<void> _ask(
    Future<ApiResult<OnlineArenaDto>> Function() request, {
    bool isAction = false,
    bool isSearch = false,
  }) {
    final turn = _turn;
    Future<void> run() async {
      if (isClosed || turn != _turn) {
        return;
      }
      _nextSearch?.cancel();
      final answer = await request();
      if (isClosed || turn != _turn) {
        return;
      }
      switch (answer) {
        case Ok(:final value):
          _show(value, isAction: isAction, isSearch: isSearch);
        case Err(:final error):
          await _onError(error, turn, isAction: isAction, isSearch: isSearch);
      }
    }

    return _requests = _requests.then((_) => run());
  }

  Future<void> _onError(
    ApiError error,
    int turn, {
    required bool isAction,
    required bool isSearch,
  }) async {
    if (error.code == .unauthorized) {
      emit(const OnlineArenaSignedOut());
      return;
    }
    final before = state;
    if (before is! OnlineArenaReady) {
      emit(OnlineArenaFailure(error.message));
      return;
    }
    // It may have arrived although no answer came, or the player is somewhere
    // else by now, as in another match. So ask before saying that it failed.
    final check = await _repository.load();
    if (isClosed || turn != _turn) {
      return;
    }
    // A step of the player that waits for this one is still on its way.
    final isBusy = !isAction && before.isBusy;
    if (check case Ok(:final value)) {
      _show(value, isAction: isAction, isSearch: isSearch);
      if (state case final OnlineArenaReady after
          when _textOf(after) == _textOf(before)) {
        emit(after.copyWith(isBusy: isBusy, problem: error.message));
      }
      return;
    }
    emit(before.copyWith(isBusy: isBusy, problem: error.message));
    if (before.waited != null) {
      _searchLater();
    }
  }

  /// All that a step or a search can change.
  static String _textOf(OnlineArenaReady state) => jsonEncode([
    state.view?.id,
    state.view?.run.toJson(),
    state.waited != null,
    state.matchId,
  ]);

  void _searchLater() {
    _nextSearch?.cancel();
    _nextSearch = Timer(
      OnlineArenaDto.askInterval,
      () => unawaited(_searchOn()),
    );
  }

  void _show(
    OnlineArenaDto arena, {
    required bool isAction,
    required bool isSearch,
  }) {
    final before = state;
    final hasWaited = isWaiting;
    final isBusy = !isAction && before is OnlineArenaReady && before.isBusy;
    final run = arena.run;
    ArenaView? view;
    if (run != null) {
      final names = {
        ?run.run.leaderId,
        ...run.run.deck.keys,
        ...run.leaderIds,
        ...run.cardIds,
      };
      if (names.any((id) => engine.catalog[id] == null)) {
        emit(
          const OnlineArenaFailure(
            'The server has other cards than this page. Load the page again.',
          ),
        );
        return;
      }
      view = ArenaView(
        id: run.id,
        run: run.run,
        leaders: [for (final id in run.leaderIds) engine.catalog.require(id)],
        offer: run.cardIds.isEmpty
            ? null
            : ArenaOffer(
                tier: run.tier,
                cards: [
                  for (final id in run.cardIds) engine.catalog.require(id),
                ],
              ),
        best: arena.best,
        isBusy: isBusy,
      );
    }
    final waited = arena.waitedMs;
    emit(
      OnlineArenaReady(
        view: view,
        best: arena.best,
        isLost: arena.isLost,
        waited: waited == null ? null : Duration(milliseconds: waited),
        matchId: arena.matchId,
        isBusy: isBusy,
      ),
    );
    if (waited != null) {
      _searchLater();
    }
    if (arena.matchId case final matchId? when _matches.add(matchId)) {
      // One that went on before is only opened when the player says so.
      if (isSearch || hasWaited) {
        onMatchFound?.call(matchId);
      }
    }
  }

  @override
  Future<void> close() {
    _nextSearch?.cancel();
    return super.close();
  }
}
