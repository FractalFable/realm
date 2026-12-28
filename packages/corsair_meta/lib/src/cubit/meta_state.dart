import 'package:corsair_core/corsair_core.dart';
import 'package:meta/meta.dart';

/// A saved deck that can take part in the meta.
@immutable
class const MetaCandidate({
  /// Id of the saved deck.
  required final String id,
  required final DeckList deck,

  /// Whether the deck is part of the meta.
  final bool isIncluded = true,

  /// How common the deck is, from 1 to [maxWeight].
  final int weight = 1,
}) {
  static const int maxWeight = 5;

  MetaCandidate copyWith({DeckList? deck, bool? isIncluded, int? weight}) =>
      MetaCandidate(
        id: id,
        deck: deck ?? this.deck,
        isIncluded: isIncluded ?? this.isIncluded,
        weight: weight ?? this.weight,
      );
}

/// How well both sides play in a simulation.
enum MetaPlayers {
  quick('Quick', .tactical),
  strong('Strong', .planning);

  const MetaPlayers(this.label, this.difficulty);

  final String label;
  final BotDifficulty difficulty;
}

/// How long decks look for improvements.
enum MetaEffort {
  quick('Quick', ImproverEffort(rounds: 6, pairsPerSwap: 80, finalPairs: 150)),
  normal('Normal', ImproverEffort()),
  thorough(
    'Thorough',
    ImproverEffort(rounds: 40, pairsPerSwap: 300, finalPairs: 600),
  );

  const MetaEffort(this.label, this.effort);

  final String label;
  final ImproverEffort effort;
}

/// Whether changes made a deck better.
@immutable
class const DeckImprovement({
  /// Id of the saved deck that improved.
  required final String id,
  required final DeckList before,

  /// The improved deck, or [before] if the search found nothing better.
  required final DeckList after,

  /// Win rates against the meta, from 0 to 1.
  required final double winRateBefore,
  required final double winRateAfter,

  /// How exact the difference is, with 95% confidence.
  required final double margin,

  /// Whether the opponents had to play worse than the deck, because it had next
  /// to no chance otherwise. Its win rates are too high then.
  final bool isAgainstWeakPlayers = false,
  final ImprovementSaving saving = .notYet,
}) {
  bool get isBetter => !identical(before, after);

  DeckImprovement withSaving(ImprovementSaving saving) => DeckImprovement(
    id: id,
    before: before,
    after: after,
    winRateBefore: winRateBefore,
    winRateAfter: winRateAfter,
    margin: margin,
    isAgainstWeakPlayers: isAgainstWeakPlayers,
    saving: saving,
  );
}

/// Whether an improved deck is among the saved decks.
enum ImprovementSaving { notYet, now, done, failed }

/// What the simulator does now.
sealed class const MetaJob();

final class const MetaIdle() extends MetaJob;

/// Something runs, and can be stopped.
sealed class const MetaRunning({
  required final int gamesPlayed,
  required final int totalGames,

  /// Time that is left at the speed so far, or `null` while that is unknown.
  required final Duration? timeLeft,
}) extends MetaJob {
  double get progress => totalGames == 0 ? 0 : gamesPlayed / totalGames;
}

/// Decks play each other.
final class const MetaSimulating({
  required super.gamesPlayed,
  required super.totalGames,
  required super.timeLeft,
}) extends MetaRunning;

/// A deck looks for improvements.
final class const MetaImproving({
  required super.gamesPlayed,
  required super.totalGames,
  required super.timeLeft,

  /// The deck that improves now.
  required final String deckName,

  /// Whether the search is over, and new matches check its result.
  required final bool isChecking,
}) extends MetaRunning;

/// Everything that the simulator screen shows.
@immutable
class MetaState {
  MetaState({
    List<MetaCandidate> decks = const [],
    this.gamesPerMatchup = 200,
    this.players = .quick,
    this.effort = .quick,
    this.job = const MetaIdle(),
    this.report,
    List<DeckImprovement> improvements = const [],
    this.hasFailed = false,
  }) : decks = List.unmodifiable(decks),
       improvements = List.unmodifiable(improvements);

  /// The decks to choose from.
  final List<MetaCandidate> decks;
  final int gamesPerMatchup;

  /// Who plays the next simulation.
  final MetaPlayers players;
  final MetaEffort effort;
  final MetaJob job;

  /// Matchups so far. It keeps the decks that it was made with.
  final MetaReport? report;

  /// Decks that have looked for improvements, newest search last.
  final List<DeckImprovement> improvements;

  /// Whether the last run broke off because a card or the bot failed.
  final bool hasFailed;

  bool get isRunning => job is MetaRunning;

  /// The decks that take part.
  List<MetaCandidate> get included => [
    for (final deck in decks)
      if (deck.isIncluded) deck,
  ];

  /// Whether a deck that takes part has a better build.
  bool get hasBetterDecks => improvements.any(
    (i) => i.isBetter && included.any((deck) => deck.id == i.id),
  );

  /// Whether there are enough decks to play each other.
  bool get canRun => !isRunning && included.length >= 2;

  MetaState copyWith({
    List<MetaCandidate>? decks,
    int? gamesPerMatchup,
    MetaPlayers? players,
    MetaEffort? effort,
    MetaJob? job,
    MetaReport? Function()? report,
    List<DeckImprovement>? improvements,
    bool? hasFailed,
  }) => MetaState(
    decks: decks ?? this.decks,
    gamesPerMatchup: gamesPerMatchup ?? this.gamesPerMatchup,
    players: players ?? this.players,
    effort: effort ?? this.effort,
    job: job ?? this.job,
    report: report == null ? this.report : report(),
    improvements: improvements ?? this.improvements,
    hasFailed: hasFailed ?? this.hasFailed,
  );
}
