import 'dart:async';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_protocol/realm_protocol.dart';

import '../repositories/tournament_repository.dart';
import 'tournaments_state.dart';

/// Knows the tournaments, and above all the one of the player, on every page of
/// the app: their next game can begin while they look at something else.
class TournamentsCubit extends Cubit<TournamentsState> {
  /// Creates the cubit. Call [load] next.
  TournamentsCubit(
    this._repository, {
    this.onGameStarted,
    this.reconnect,
    this.clock = DateTime.now,
  }) : super(const TournamentsLoading()) {
    _changes = _repository.changes.listen((_) => unawaited(refresh()));
  }

  /// How often this asks while the player is in a tournament or looks at one.
  /// The server says when something changes, but the connection can be gone.
  static const askInterval = Duration(seconds: 15);

  final TournamentRepository _repository;

  /// Opens the match for which the player was ready. Their time already runs.
  final void Function(String matchId)? onGameStarted;

  /// Signs the player in again if the server could not be reached. See [retry].
  final Future<void> Function()? reconnect;

  /// The time on this device.
  final DateTime Function() clock;

  late final StreamSubscription<void> _changes;
  Timer? _nextAsk;

  /// Goes up when another player may be signed in, so that answers from before
  /// are dropped.
  int _turn = 0;

  /// Ends with the last request. They go one after another, because an older
  /// answer must not undo a newer one.
  Future<void> _requests = Future.value();

  /// The refresh that has not begun yet. One of them is enough.
  Future<void>? _nextRefresh;

  int _watchers = 0;

  /// Whether the last problem was on another page.
  bool _isProblemOld = false;
  String? _shownId;

  /// The tournament of each match that the player had in one.
  final Map<String, String> _matches = {};

  /// The tournament of each match of others that this has heard of.
  final Map<String, String> _others = {};

  /// The tournament to which the match with [matchId] belongs, as far as this
  /// has heard of it.
  // realm-allow-unused: the pages come in the next PRs.
  String? tournamentOf(String matchId) => _matches[matchId] ?? _others[matchId];

  /// Whether the player is in a tournament that goes on. Then the app stays
  /// open, because their next game can begin at any time.
  bool get isPlaying => switch (state) {
    TournamentsReady(:final mine?) => mine.tournament.status == .running,
    _ => false,
  };

  /// Says that a page shows the tournaments, all about the one with [id] among
  /// them if there is one. Call [unwatch] when it is gone.
  void watch([String? id]) {
    _watchers++;
    _isProblemOld = true;
    if (id != null) {
      _shownId = id;
    }
    unawaited(refresh());
  }

  /// Says that a page that called [watch] is gone.
  // realm-allow-unused: the pages come in the next PRs.
  void unwatch([String? id]) {
    _watchers--;
    if (id != null && _shownId == id) {
      _shownId = null;
    }
    _askLater();
  }

  /// Shows what there is for whoever is signed in now.
  Future<void> load() async {
    if (isClosed) {
      return;
    }
    _turn++;
    _nextAsk?.cancel();
    _nextRefresh = null;
    if (!_repository.isSignedIn) {
      emit(
        _repository.isServerGone
            ? const TournamentsFailure('The server cannot be reached.')
            : const TournamentsSignedOut(),
      );
      return;
    }
    emit(const TournamentsLoading());
    await refresh();
  }

  /// Asks how things stand.
  Future<void> refresh() {
    if (isClosed || !_repository.isSignedIn) {
      return Future.value(); // [load] comes when somebody has signed in.
    }
    return _nextRefresh ??= _queue((turn) async {
      _nextRefresh = null;
      if (await _fetch(turn) case final error?
          when state is! TournamentsReady) {
        emit(TournamentsFailure(error.message));
      }
      _askLater();
    });
  }

  /// Tries again after a failure.
  Future<void> retry() async {
    if (!_repository.isSignedIn && _repository.isServerGone) {
      final turn = ++_turn;
      emit(const TournamentsLoading());
      await reconnect?.call();
      if (isClosed || turn != _turn) {
        return; // Whoever is signed in now is shown already.
      }
    }
    await load();
  }

  /// Opens a tournament. Returns its ID, or `null` if that did not work.
  Future<String?> create(CreateTournamentRequest request) async {
    String? id;
    final before = switch (state) {
      TournamentsReady(:final tournaments) => {
        for (final entry in tournaments) entry.id,
      },
      _ => const <String>{},
    };
    await _act(() => _repository.create(request), then: (made) => id = made.id);
    if (state case final TournamentsReady now
        when id == null && now.problem != null) {
      // The answer was lost if it is there all the same.
      id = now.tournaments
          .where(
            (entry) =>
                !before.contains(entry.id) &&
                entry.name == request.name.trim() &&
                entry.isMine == (request.deckId != null),
          )
          .firstOrNull
          ?.id;
      if (id != null) {
        emit(now.copyWith(isBusy: now.isBusy, problem: null));
      }
    }
    return id;
  }

  /// Signs up for the tournament with [id], or takes another deck there.
  Future<void> join(String id, {required String deckId}) {
    final isNew = switch (state) {
      final TournamentsReady ready =>
        ready.tournament(id)?.tournament.me == null,
      _ => false,
    };
    return _do(
      id,
      JoinTournament(deckId: deckId),
      // Nothing says for sure that another deck has arrived.
      isDone: isNew ? (tournament) => tournament.me != null : null,
    );
  }

  /// Takes the player out of the tournament with [id].
  Future<void> leave(String id) => _do(
    id,
    const LeaveTournament(),
    isDone: (tournament) => !tournament.isPlaying,
  );

  /// Begins the first round.
  Future<void> start(String id) => _do(
    id,
    const StartTournament(),
    isDone: (tournament) => tournament.status == .running,
  );

  /// Ends the tournament without a winner.
  Future<void> cancel(String id) => _do(
    id,
    const CancelTournament(),
    isDone: (tournament) => tournament.status == .cancelled,
  );

  /// Takes out another player.
  Future<void> remove(String id, int player) => _do(
    id,
    RemoveTournamentPlayer(player),
    isDone: (tournament) =>
        !tournament.players.containsKey(player) ||
        (tournament.tournament?.players.any(
              (entry) => entry.number == player && entry.isOut,
            ) ??
            false),
  );

  /// Says that the player is ready for the game that they see, or not yet.
  Future<void> setReady(TournamentDto seen, {bool isReady = true}) async {
    final TournamentDto(:myPairing, :me, :tournament) = seen;
    if (myPairing == null || tournament == null) {
      return;
    }
    final act = ReadyForGame(
      round: tournament.rounds.length - 1,
      game: myPairing.game,
      isReady: isReady,
    );
    await _do(
      seen.id,
      act,
      isDone: (now) =>
          now.tournament?.rounds.length != tournament.rounds.length ||
          now.myPairing?.game != myPairing.game ||
          now.myPairing?.matchId != null ||
          (now.myPairing?.ready.contains(me) ?? false) == isReady,
    );
  }

  Future<void> _do(
    String id,
    TournamentAct act, {
    bool Function(TournamentDto tournament)? isDone,
  }) => _act(() => _repository.act(id, act), id: id, isDone: isDone);

  /// Does what the player asked for, unless the last thing is still on its way.
  Future<void> _act(
    Future<ApiResult<TournamentDto>> Function() request, {
    String? id,

    /// Whether it has happened, if no answer came.
    bool Function(TournamentDto tournament)? isDone,
    void Function(TournamentDto tournament)? then,
  }) async {
    // A question can be open longer than this.
    if (isClosed) {
      return;
    }
    final before = state;
    if (before is! TournamentsReady || before.isBusy) {
      return;
    }
    _isProblemOld = false;
    emit(before.copyWith(isBusy: true, problem: null));
    await _queue((turn) async {
      final answer = await request();
      if (isClosed || turn != _turn) {
        return;
      }
      if (answer case Err(:final error) when error.code == .unauthorized) {
        emit(const TournamentsSignedOut());
        return;
      }
      TournamentDto? done;
      if (answer case Ok(:final value)) {
        done = value;
        then?.call(value);
      }
      // The list is different now, too. And without an answer, it may have
      // happened all the same.
      await _fetch(turn, answer: done);
      if (isClosed || turn != _turn) {
        return;
      }
      if (state case final TournamentsReady ready) {
        final problem = switch (answer) {
          Ok() => null,
          Err(:final error) => switch (id == null
              ? null
              : ready.tournament(id)) {
            final seen? when isDone?.call(seen.tournament) ?? false => null,
            _ => error.message,
          },
        };
        emit(ready.copyWith(isBusy: false, problem: problem));
      }
      _askLater();
    });
  }

  /// Runs [action] after everything else that is on its way, unless somebody
  /// else is signed in by then.
  Future<void> _queue(Future<void> Function(int turn) action) {
    final turn = _turn;
    return _requests = _requests.then((_) async {
      if (isClosed || turn != _turn) {
        return;
      }
      try {
        await action(turn);
      } on Object catch (error, stackTrace) {
        // What comes next must not wait for this for ever.
        if (!isClosed && turn == _turn) {
          addError(error, stackTrace);
          const problem = 'That did not work. Try again.';
          emit(switch (state) {
            final TournamentsReady ready when ready.isBusy => ready.copyWith(
              isBusy: false,
              problem: problem,
            ),
            TournamentsLoading() => const TournamentsFailure(problem),
            final now => now,
          });
          _askLater();
        }
      }
    });
  }

  /// Shows the tournaments as they are, or [answer] if they do not come.
  /// Returns what went wrong.
  Future<ApiError?> _fetch(int turn, {TournamentDto? answer}) async {
    final list = await _repository.list();
    if (isClosed || turn != _turn) {
      return null;
    }
    final before = switch (state) {
      final TournamentsReady ready => ready,
      _ => null,
    };
    switch (list) {
      case Err(:final error):
        if (error.code == .unauthorized) {
          emit(const TournamentsSignedOut());
          return null;
        }
        if (before != null && answer != null) {
          final seen = SeenTournament(tournament: answer, at: clock());
          final isMine = answer.isPlaying;
          final wasMine = before.mine?.tournament.id == answer.id;
          _show(
            TournamentsReady(
              tournaments: before.tournaments,
              mine: isMine
                  ? seen
                  : wasMine
                  ? null
                  : before.mine,
              shown: isMine ? before.shown : seen,
              isBusy: before.isBusy,
            ),
          );
        }
        return error;
      case Ok(:final value):
        final mine = switch (value.mine) {
          null => null,
          final mine => SeenTournament(tournament: mine, at: clock()),
        };
        final id = _shownId;
        SeenTournament? shown;
        var isMissing = false;
        if (id != null && id != mine?.tournament.id) {
          final one = await _repository.get(id);
          if (isClosed || turn != _turn) {
            return null;
          }
          switch (one) {
            case Ok(:final value):
              shown = SeenTournament(tournament: value, at: clock());
            case Err(:final error):
              isMissing = error.code == .notFound;
              shown = isMissing ? null : before?.tournament(id);
          }
        }
        final now = state;
        _show(
          TournamentsReady(
            tournaments: value.tournaments,
            mine: mine,
            shown: shown,
            missingId: isMissing ? id : null,
            isBusy: now is TournamentsReady && now.isBusy,
            problem: now is TournamentsReady && !_isProblemOld
                ? now.problem
                : null,
          ),
        );
        return null;
    }
  }

  void _show(TournamentsReady next) {
    final before = state;
    emit(next);
    for (final seen in [next.mine, next.shown].nonNulls) {
      for (final pairing
          in seen.tournament.tournament?.rounds.lastOrNull?.pairings ??
              const <TournamentPairing>[]) {
        if (pairing.matchId case final matchId?) {
          _others[matchId] = seen.tournament.id;
        }
      }
    }
    final mine = next.mine?.tournament;
    if (mine?.myPairing?.matchId case final matchId?
        when !_matches.containsKey(matchId)) {
      _matches[matchId] = mine!.id;
      // One that went on before the app opened is only opened when the player
      // says so.
      if (before is TournamentsReady) {
        onGameStarted?.call(matchId);
      }
    }
  }

  void _askLater() {
    _nextAsk?.cancel();
    // After a failure, nobody knows whether the player is in a tournament.
    final hasFailed = state is TournamentsFailure && _repository.isSignedIn;
    if (!isClosed && (_watchers > 0 || isPlaying || hasFailed)) {
      _nextAsk = Timer(askInterval, () => unawaited(refresh()));
    }
  }

  @override
  Future<void> close() async {
    _nextAsk?.cancel();
    await _changes.cancel();
    await super.close();
  }
}
