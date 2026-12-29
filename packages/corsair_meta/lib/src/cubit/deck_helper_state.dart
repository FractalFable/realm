import 'package:corsair_core/corsair_core.dart';
import 'package:meta/meta.dart';

import 'meta_state.dart';

/// How far the helper may go from the deck that it got.
enum HelperReach {
  few('6 cards', 6),
  some('15 cards', 15),
  any('Any number', null);

  const HelperReach(this.label, this.cards);

  final String label;

  /// Most cards that may be others than before, or `null` for any number.
  final int? cards;
}

/// A deck of the meta that the helper plays against.
@immutable
class const HelperOpponent({
  required final MetaDeck meta,

  /// Whether the helper plays against it.
  required final bool isIncluded,

  /// How much more often the computer wins with this Leader than people do, or
  /// `null` if nobody knows.
  required final double? botAdvantage,
}) {
  /// From this difference on, matches against a deck say little.
  static const double tooFar = 0.2;

  /// Whether the computer plays this deck so differently from people that
  /// winning against it means little.
  bool get isMisplayed => (botAdvantage ?? 0).abs() >= tooFar;

  HelperOpponent copyWith({required bool isIncluded}) => HelperOpponent(
    meta: meta,
    isIncluded: isIncluded,
    botAdvantage: botAdvantage,
  );
}

/// What the helper found out about a deck.
@immutable
class const HelperAdvice({
  /// The deck that the search began with, filled up if cards were missing.
  required final DeckList start,

  /// The better deck, or [start] if there is none.
  required final DeckList deck,

  /// Whether [start] is only a first try of the helper, because the deck that
  /// it got was not whole.
  required final bool wasFilledUp,
  required final ImproverDone result,

  /// Who played the deck, and its opponents unless they were too strong.
  required final BotDifficulty bot,

  /// The opponents of the matches, in the order of the matchups in [result].
  required final List<MetaDeck> opponents,
  final ImprovementSaving saving = .notYet,
}) {
  bool get isBetter => result.swaps.isNotEmpty;

  /// Whether there is a new deck to keep.
  bool get hasNewDeck => isBetter || wasFilledUp;

  /// Whether the opponents had to play badly for the deck to win at all.
  bool get isAgainstWeakPlayers => result.opponents != bot;

  HelperAdvice withSaving(ImprovementSaving saving) => HelperAdvice(
    start: start,
    deck: deck,
    wasFilledUp: wasFilledUp,
    result: result,
    bot: bot,
    opponents: opponents,
    saving: saving,
  );
}

/// What the helper does now.
@immutable
class const HelperRun({
  required final double progress,

  /// Time that is left at the speed so far, or `null` while that is unknown.
  required final Duration? timeLeft,

  /// Changes that it has adopted so far.
  required final List<DeckSwap> swaps,

  /// Whether the search is over, and new matches check its result.
  required final bool isChecking,
});

/// Everything that the deck helper shows.
@immutable
class DeckHelperState {
  DeckHelperState({
    this.deck,
    this.format,
    this.next,
    List<DeckValidationIssue> issues = const [],
    this.missingCards = 0,
    Set<String> keep = const {},
    Set<String> avoid = const {},
    List<HelperOpponent> opponents = const [],
    this.reach = .some,
    this.effort = .quick,
    Map<String, int>? owned,
    this.isOwnedOnly = false,
    this.run,
    this.advice,
    this.hasFailed = false,
  }) : issues = List.unmodifiable(issues),
       keep = Set.unmodifiable(keep),
       avoid = Set.unmodifiable(avoid),
       opponents = List.unmodifiable(opponents),
       owned = owned == null ? null : Map.unmodifiable(owned);

  /// The deck to help with, as it was brought, or `null` before the first one.
  final DeckList? deck;
  final GameFormat? format;

  /// Another deck that was brought while the helper was busy with [deck].
  final ({DeckList deck, GameFormat? format})? next;

  /// What is wrong with [deck], apart from missing cards.
  final List<DeckValidationIssue> issues;

  /// How many cards [deck] needs before anybody can play it.
  final int missingCards;

  /// Base IDs of the cards that have to stay, with all their copies.
  final Set<String> keep;

  /// Base IDs of cards that the player does not want.
  final Set<String> avoid;
  final List<HelperOpponent> opponents;
  final HelperReach reach;
  final MetaEffort effort;

  /// How many copies of each card the player owns, by its base ID, as far as
  /// their lists say, or `null` while the lists are not loaded.
  final Map<String, int>? owned;

  /// Whether only [owned] cards may come into the deck.
  final bool isOwnedOnly;

  /// Whether the player owns any card, as far as anybody knows.
  bool get hasOwned => owned?.isNotEmpty ?? false;

  /// The limit for new cards, or `null` if there is none.
  Map<String, int>? get ownedLimit => isOwnedOnly ? owned ?? const {} : null;

  /// What it does now, or `null` if it waits for the player.
  final HelperRun? run;

  /// What the last whole run found. It stays until the next one ends.
  final HelperAdvice? advice;

  /// Whether the last run broke off because a card or the bot failed.
  final bool hasFailed;

  bool get isRunning => run != null;

  /// Whether [deck] is only a Leader.
  bool get isFromLeader => deck?.mainDeck.isEmpty ?? false;

  List<HelperOpponent> get included => [
    for (final opponent in opponents)
      if (opponent.isIncluded) opponent,
  ];

  bool get canRun =>
      deck != null &&
      !isRunning &&
      issues.isEmpty &&
      included.isNotEmpty &&
      !(isOwnedOnly && !hasOwned);

  DeckHelperState copyWith({
    ({DeckList deck, GameFormat? format})? Function()? next,
    Set<String>? keep,
    Set<String>? avoid,
    List<HelperOpponent>? opponents,
    HelperReach? reach,
    MetaEffort? effort,
    Map<String, int>? Function()? owned,
    bool? isOwnedOnly,
    HelperRun? Function()? run,
    HelperAdvice? Function()? advice,
    bool? hasFailed,
  }) => DeckHelperState(
    deck: deck,
    format: format,
    next: next == null ? this.next : next(),
    issues: issues,
    missingCards: missingCards,
    keep: keep ?? this.keep,
    avoid: avoid ?? this.avoid,
    opponents: opponents ?? this.opponents,
    reach: reach ?? this.reach,
    effort: effort ?? this.effort,
    owned: owned == null ? this.owned : owned(),
    isOwnedOnly: isOwnedOnly ?? this.isOwnedOnly,
    run: run == null ? this.run : run(),
    advice: advice == null ? this.advice : advice(),
    hasFailed: hasFailed ?? this.hasFailed,
  );
}
