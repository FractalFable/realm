import 'dart:async';
import 'dart:math' as math;

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../players/open_pair_player.dart'
    if (dart.library.js_interop) '../players/open_pair_player_web.dart';
import 'deck_names.dart';
import 'meta_state.dart';
import 'paced_run.dart';

/// Runs the meta simulator beside the app, so that the app stays usable.
class MetaCubit extends Cubit<MetaState> {
  /// [saveDeck] keeps a deck as a new one and returns what went wrong, or
  /// `null`. [effortOf] and `openPlayer` are for tests.
  MetaCubit({
    required this.catalog,
    required this.saveDeck,
    int Function()? newSeed,
    ImproverEffort Function(MetaEffort effort)? effortOf,
    PairPlayer Function(CardCatalog catalog) openPlayer = openPairPlayer,
  }) : _run = PacedRun(() => openPlayer(catalog)),
       _newSeed = newSeed ?? _randomSeed,
       _effortOf = effortOf ?? ((effort) => effort.effort),
       super(MetaState());

  /// Decks that take part from the start. More of them take long.
  static const int maxPreselected = 8;

  final CardCatalog catalog;
  final Future<String?> Function(DeckList deck) saveDeck;
  final int Function() _newSeed;
  final ImproverEffort Function(MetaEffort effort) _effortOf;
  final PacedRun _run;

  static int _randomSeed() => math.Random().nextInt(0x7FFFFFFF) + 1;

  /// Takes over the saved decks. Those that are not legal are left out. A run
  /// goes on with the decks that it started with.
  void setDecks(List<({String id, DeckList deck})> saved) {
    final old = {for (final deck in state.decks) deck.id: deck};
    var included = state.included.length;
    final decks = <MetaCandidate>[];
    for (final (:id, :deck) in saved) {
      if (validateDeck(deck, catalog).isNotEmpty) {
        continue;
      }
      if (old[id] case final known?) {
        decks.add(known.copyWith(deck: deck));
      } else {
        // Decks that come later are only offered, so that they don't change a
        // meta that somebody has put together.
        final isIncluded = old.isEmpty && included < maxPreselected;
        included += isIncluded ? 1 : 0;
        decks.add(MetaCandidate(id: id, deck: deck, isIncluded: isIncluded));
      }
    }
    emit(
      state.copyWith(
        decks: decks,
        improvements: [
          for (final i in state.improvements)
            if (_isCurrent(i, decks)) i,
        ],
      ),
    );
  }

  /// Whether the saved deck still has the cards that [improvement] started
  /// from. Otherwise the improvement says nothing about it any more.
  static bool _isCurrent(
    DeckImprovement improvement,
    List<MetaCandidate> decks,
  ) {
    final saved = decks.where((deck) => deck.id == improvement.id).firstOrNull;
    return saved != null &&
        saved.deck.leaderId == improvement.before.leaderId &&
        deckDifference(saved.deck, improvement.before).isEmpty;
  }

  /// Forgets all decks and results, because the next decks belong to somebody
  /// else. Call it before [setDecks] when the account changes.
  void reset() {
    _run.stop();
    emit(
      MetaState(
        gamesPerMatchup: state.gamesPerMatchup,
        players: state.players,
        effort: state.effort,
      ),
    );
  }

  void setIncluded(String id, {required bool isIncluded}) =>
      _change(id, (deck) => deck.copyWith(isIncluded: isIncluded));

  void setWeight(String id, int weight) => _change(
    id,
    (deck) => deck.copyWith(weight: weight.clamp(1, MetaCandidate.maxWeight)),
  );

  void _change(String id, MetaCandidate Function(MetaCandidate) change) {
    if (!state.isRunning) {
      emit(
        state.copyWith(
          decks: [
            for (final deck in state.decks)
              if (deck.id == id) change(deck) else deck,
          ],
        ),
      );
    }
  }

  void setGamesPerMatchup(int games) {
    if (!state.isRunning) {
      emit(state.copyWith(gamesPerMatchup: games));
    }
  }

  void setPlayers(MetaPlayers players) {
    if (!state.isRunning) {
      emit(state.copyWith(players: players));
    }
  }

  void setEffort(MetaEffort effort) {
    if (!state.isRunning) {
      emit(state.copyWith(effort: effort));
    }
  }

  /// Lets the chosen decks play each other. With [improved], decks that found
  /// improvements play with them.
  Future<void> simulate({bool improved = false}) async {
    if (!state.canRun) {
      return;
    }
    final better = {
      if (improved)
        for (final i in state.improvements)
          if (i.isBetter) i.id: i.after,
    };
    final decks = _metaOf([
      for (final deck in state.included) deck.copyWith(deck: better[deck.id]),
    ]);
    emit(state.copyWith(report: () => null));
    await _drive(
      (player) => MetaSimulator(
        catalog: catalog,
        decks: decks,
        gamesPerMatchup: state.gamesPerMatchup,
        difficulty: state.players.difficulty,
        // More guesses take much longer and hardly play better.
        effort: const PlanningEffort(guesses: 1),
        seed: _newSeed(),
      ).run(player: player),
      (report, timeLeft) => state.copyWith(
        report: () => report,
        job: MetaSimulating(
          gamesPlayed: report.gamesPlayed,
          totalGames: report.totalGames,
          timeLeft: timeLeft(report.gamesPlayed, report.totalGames),
        ),
      ),
      first: MetaSimulating(
        gamesPlayed: 0,
        totalGames:
            decks.length * (decks.length - 1) ~/ 2 * state.gamesPerMatchup,
        timeLeft: null,
      ),
    );
  }

  /// Improves the deck [id] against the chosen decks.
  Future<void> improve(String id) async {
    final subject = state.decks.where((deck) => deck.id == id).firstOrNull;
    if (subject == null) {
      return;
    }
    final meta = _metaOf(state.included);
    final effort = _effortOf(state.effort);
    await _improve(
      [subject],
      (player) => DeckImprover(
        catalog: catalog,
        meta: meta,
        effort: effort,
        seed: _newSeed(),
      ).run(subject.deck, player: player).map((step) => (0, step)),
    );
  }

  /// Improves all chosen decks in turn, each against what the ones before it
  /// have become.
  Future<void> improveAll() async {
    final subjects = state.included;
    final effort = _effortOf(state.effort);
    await _improve(
      subjects,
      (player) => MetaEvolution(
        catalog: catalog,
        meta: _metaOf(subjects),
        cycles: 1,
        effort: effort,
        seed: _newSeed(),
      ).run(player: player).map((step) => (step.deck, step.improvement)),
    );
  }

  static List<MetaDeck> _metaOf(List<MetaCandidate> decks) => [
    for (final deck in decks) MetaDeck(deck: deck.deck, weight: deck.weight),
  ];

  /// [run] gives the position in [subjects] of the deck that improves, and how
  /// far it is.
  Future<void> _improve(
    List<MetaCandidate> subjects,
    Stream<(int, ImproverProgress)> Function(PairPlayer player) run,
  ) async {
    if (!state.canRun) {
      return;
    }
    final gamesPerDeck = _effortOf(state.effort).maxGames;
    final total = gamesPerDeck * subjects.length;
    await _drive(
      run,
      (step, timeLeft) {
        final (turn, progress) = step;
        final subject = subjects[turn];
        final games = turn * gamesPerDeck + progress.gamesPlayed;
        return state.copyWith(
          improvements: progress is! ImproverDone
              ? null
              : _withResult(_resultOf(subject, progress)),
          job: MetaImproving(
            gamesPlayed: games,
            totalGames: total,
            timeLeft: timeLeft(games, total),
            deckName: subject.deck.name,
            isChecking: progress is! ImproverSearching,
          ),
        );
      },
      isImportant: (step) => step.$2 is ImproverDone,
      first: MetaImproving(
        gamesPlayed: 0,
        totalGames: total,
        timeLeft: null,
        deckName: subjects.first.deck.name,
        isChecking: false,
      ),
    );
  }

  /// An older result of the same deck stays until this one replaces it.
  List<DeckImprovement> _withResult(DeckImprovement result) => [
    for (final i in state.improvements)
      if (i.id != result.id) i,
    if (_isCurrent(result, state.decks)) result,
  ];

  DeckImprovement _resultOf(MetaCandidate subject, ImproverDone done) {
    final before = subject.deck;
    final isBetter = deckDifference(before, done.deck).isNotEmpty;
    return DeckImprovement(
      id: subject.id,
      before: before,
      after: isBetter
          ? DeckList(
              name: nameWithSuffix(before.name, ' (improved)'),
              leaderId: done.deck.leaderId,
              mainDeck: done.deck.mainDeck,
            )
          : before,
      winRateBefore: done.before,
      winRateAfter: done.after,
      margin: done.gainMargin,
      isAgainstWeakPlayers: done.opponents != BotDifficulty.tactical,
    );
  }

  /// Follows [steps] to their end, and [show]s them.
  Future<void> _drive<T extends Object>(
    Stream<T> Function(PairPlayer player) steps,
    MetaState Function(T step, TimeLeft timeLeft) show, {
    required MetaJob first,
    bool Function(T step)? isImportant,
  }) async {
    emit(state.copyWith(job: first, hasFailed: false));
    try {
      final hasEnded = await _run.follow(
        steps,
        (step, timeLeft) => emit(show(step, timeLeft)),
        isImportant: isImportant,
      );
      if (!hasEnded) {
        return;
      }
    } on Object catch (error, stackTrace) {
      // An operator's own cards can hold combinations that nobody has tried.
      addError(error, stackTrace);
      emit(state.copyWith(hasFailed: true));
    }
    emit(state.copyWith(job: const MetaIdle()));
  }

  /// Ends the run. Matchups so far stay, and so do improvements that were
  /// already checked.
  void stop() {
    if (state.isRunning) {
      _run.stop();
      emit(state.copyWith(job: const MetaIdle()));
    }
  }

  /// Saves the improved deck of [improvement] as a new deck.
  Future<void> save(DeckImprovement improvement) async {
    void mark(ImprovementSaving saving) {
      if (!isClosed) {
        emit(
          state.copyWith(
            improvements: [
              for (final i in state.improvements)
                if (identical(i.after, improvement.after))
                  i.withSaving(saving)
                else
                  i,
            ],
          ),
        );
      }
    }

    final current = state.improvements
        .where((i) => identical(i.after, improvement.after))
        .firstOrNull;
    if (current == null ||
        !current.isBetter ||
        current.saving == .now ||
        current.saving == .done) {
      return;
    }
    mark(.now);
    try {
      final problem = await saveDeck(improvement.after);
      mark(problem == null ? .done : .failed);
    } on Object catch (error, stackTrace) {
      mark(.failed);
      addError(error, stackTrace);
    }
  }

  @override
  Future<void> close() {
    _run.stop();
    return super.close();
  }
}
