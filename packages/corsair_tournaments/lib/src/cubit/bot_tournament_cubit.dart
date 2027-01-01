import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:meta/meta.dart';

import '../repositories/bot_tournament_store.dart';

/// The tournament against bots, as its page shows it.
@immutable
class const BotTournamentState({
  /// The one that goes on, or the last one. `null` before the first.
  final BotTournament? run,

  /// The numbers of those who still play and whose decks the current cards do
  /// not allow. Nothing goes on until the person decides about that.
  final List<int> illegal = const [],

  /// Whether the device had room for it.
  final bool isSaved = true,
});

/// Leads a person through a tournament against bots, keeps it after every game,
/// and lets the bots play each other meanwhile, whatever page is open.
class BotTournamentCubit extends Cubit<BotTournamentState> {
  /// Creates one that goes on with the tournament in `store`. `openPlayer` opens
  /// what plays the games between bots.
  BotTournamentCubit({
    required this.catalog,
    required this._store,
    required this._openPlayer,
    int Function()? newSeed,
  }) : _newSeed = newSeed ?? _randomSeed,
       super(const BotTournamentState()) {
    refresh();
  }

  static int _randomSeed() => 1 + Random().nextInt(0x7FFFFFFE);

  /// The cards of the app.
  final CardCatalog catalog;
  final BotTournamentStore _store;
  final PairPlayer Function(CardCatalog catalog) _openPlayer;
  final int Function() _newSeed;

  /// Unlike [state], these change after [close], too: a game can end then.
  BotTournament? _run;
  bool _isSaved = true;

  /// What the device kept when it had no room for [_run].
  String? _keptBefore;

  /// Plays the games between bots while there are any.
  PairPlayer? _player;
  bool _isPlaying = false;

  /// Whether a tournament can begin: there have to be decks for the bots.
  bool get canStart => BotTournamentRules.decksIn(catalog).isNotEmpty;

  /// The next game of the person, or `null` if there is none now.
  BotTournamentGame? get myGame => switch (state) {
    BotTournamentState(:final run?, illegal: []) => BotTournamentRules.myGame(
      run,
    ),
    _ => null,
  };

  /// Shows what the device has, which another tab can have changed.
  void refresh() {
    _run = _latest();
    _show();
  }

  /// What the device has. If it had no room for [_run], that one counts, unless
  /// something else was kept since, such as from a backup.
  BotTournament? _latest() {
    final stored = _store.load();
    if (!_isSaved && jsonEncode(stored) == _keptBefore) {
      return _run;
    }
    _isSaved = true;
    return stored;
  }

  /// Begins a tournament in the place of the one before.
  void start({
    required DeckList deck,
    required String playerName,
    required int players,
    required BotDifficulty difficulty,
    required int? bracketSize,
  }) => _keep(
    BotTournamentRules.start(
      catalog,
      deck: deck,
      playerName: playerName,
      players: players,
      difficulty: difficulty,
      seed: _newSeed(),
      bracketSize: bracketSize,
    ),
  );

  /// Counts the game [id] of the person, also if it ends after [close]. Each
  /// game counts once.
  void gameEnded(String id, {required bool hasWon}) => _change((run) {
    final game = BotTournamentRules.myGame(run);
    return game == null
        ? run
        : BotTournamentRules.finish(
            run,
            id,
            winner: hasWon ? game.p1 : game.p2,
          );
  });

  /// Takes the person out of the tournament that they [seen]. The bots play on.
  void leave(BotTournament seen) => _change(
    (run) => run.seed == seen.seed ? BotTournamentRules.leave(run) : run,
  );

  /// Goes on without the bots whose decks are not legal any more.
  void dropIllegal() =>
      _change((run) => BotTournamentRules.checked(run, catalog));

  /// Does [step] from what the device has, so that two tabs add up.
  void _change(BotTournament Function(BotTournament run) step) {
    final now = _latest();
    final next = now == null ? null : step(now);
    if (next == null || identical(next, now)) {
      _run = now;
      _show();
    } else {
      _keep(next);
    }
  }

  void _keep(BotTournament run) {
    _isSaved = _store.save(run);
    _keptBefore = _isSaved ? null : jsonEncode(_store.load());
    _run = run;
    _show();
  }

  void _show() {
    if (isClosed) {
      return;
    }
    final run = _run;
    emit(
      BotTournamentState(
        run: run,
        illegal: run == null ? const [] : _illegalIn(run),
        isSaved: _isSaved,
      ),
    );
    unawaited(_playBots());
  }

  /// By tournament and player, because this is asked after every game.
  final Map<(int, int), bool> _isLegal = {};

  List<int> _illegalIn(BotTournament run) => [
    if (!run.tournament.isOver)
      for (final player in run.tournament.players)
        if (!player.isOut &&
            !(_isLegal[(run.seed, player.number)] ??= validateDeck(
              run.entrants[player.number].deck,
              catalog,
            ).isEmpty))
          player.number,
  ];

  List<BotTournamentGame> get _due => switch (state) {
    BotTournamentState(:final run?, illegal: []) => BotTournamentRules.botGames(
      run,
    ),
    _ => const [],
  };

  Future<void> _playBots() async {
    if (_isPlaying || _due.isEmpty) {
      return;
    }
    _isPlaying = true;
    // A game that fails would fail again, and hold up everybody for ever. After
    // a failure, each is played alone, and then chance decides that one.
    var playsAlone = false;
    try {
      while (!isClosed && _due.isNotEmpty) {
        final run = state.run!;
        final games = playsAlone ? [_due.first] : _due;
        final player = _player ??= _openPlayer(catalog);
        try {
          await for (final (i, record) in player.play([
            for (final game in games) _pairOf(run, game),
          ])) {
            _count(games[i], switch (record) {
              MatchupRecord(wins: > 0) => games[i].p1,
              MatchupRecord(losses: > 0) => games[i].p2,
              _ => null,
            });
            if (isClosed || state.run?.seed != run.seed) {
              break;
            }
          }
        } on PairPlayerClosed {
          return;
        } on Object catch (error, stackTrace) {
          if (isClosed) {
            return;
          }
          addError(error, stackTrace);
          if (playsAlone) {
            _count(games.single, null);
          }
          playsAlone = true;
        }
      }
    } finally {
      _player?.close();
      _player = null;
      _isPlaying = false;
    }
  }

  void _count(BotTournamentGame game, int? winner) =>
      _change((run) => BotTournamentRules.finish(run, game.id, winner: winner));

  static MatchPair _pairOf(BotTournament run, BotTournamentGame game) =>
      MatchPair(
        deck: run.entrants[game.p1].deck,
        opponent: run.entrants[game.p2].deck,
        seed: game.seed,
        difficulty: run.difficulty,
        // More guesses take much longer and hardly play better.
        effort: const PlanningEffort(guesses: 1),
        isSingle: true,
      );

  @override
  Future<void> close() {
    _player?.close();
    return super.close();
  }
}
