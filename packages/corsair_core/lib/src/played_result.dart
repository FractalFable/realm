import 'package:meta/meta.dart';

import 'card_catalog.dart';
import 'game_state.dart';
import 'match_record.dart';

/// How a match that a person played and finished ended for them.
///
/// Short on purpose: these stay long after the log of the match is gone.
@immutable
class const PlayedResult({
  /// The [MatchRecord.id], or that of the match on the server.
  required final String id,

  /// [soloMode], or how the server calls it, such as `ranked`.
  required final String mode,

  /// When it began, in milliseconds since 1970.
  required final int startedAt,
  required final String deckName,
  required final String leaderId,
  required final String opponentLeaderId,

  /// Whether the player had the first turn. `null` if nobody chose, as when
  /// somebody gave up before, or with rules that leave it to chance.
  required final bool? wentFirst,
  required final bool won,

  /// How well the bot played, if it was one.
  final String? difficulty,
}) {
  /// Decodes what [toJson] wrote.
  factory PlayedResult.fromJson(Map<String, Object?> json) => PlayedResult(
    id: json['id']! as String,
    mode: json['mode']! as String,
    difficulty: json['difficulty'] as String?,
    startedAt: json['startedAt']! as int,
    deckName: json['deckName']! as String,
    leaderId: json['leaderId']! as String,
    opponentLeaderId: json['opponentLeaderId']! as String,
    wentFirst: json['wentFirst'] as bool?,
    won: json['won']! as bool,
  );

  /// The [MatchRecord.mode] of a normal match against the bot.
  static const soloMode = 'soloBot';

  /// The [MatchRecord.mode] of a game of a tournament against bots. Its results
  /// are kept as [soloMode]: the decks are normal ones, and nobody has a head
  /// start.
  static const botTournamentMode = 'botTournament';

  /// The most results that are kept or sent. The oldest ones go.
  static const maxCount = 1000;

  /// How the match of [log] ended for the player, who sits at `p1`.
  ///
  /// `null` if it says nothing about a deck of theirs: it is not over, nobody
  /// played against them, or it belongs to a mode with head starts or decks of
  /// its own, such as a voyage.
  static PlayedResult? of(MatchRecord log) {
    final winner = log.result?.winner;
    final record = log.record;
    if (winner == null ||
        !const {soloMode, botTournamentMode}.contains(log.mode) ||
        !record.terms.isFair) {
      return null;
    }
    return PlayedResult(
      id: log.id,
      mode: soloMode,
      difficulty: log.difficulty,
      startedAt: log.startedAt,
      deckName: record.p1Deck.name,
      leaderId: record.p1Deck.leaderId,
      opponentLeaderId: record.p2Deck.leaderId,
      wentFirst: switch (record.firstPlayer) {
        final first? => first == PlayerSeat.p1,
        null => null,
      },
      won: winner == PlayerSeat.p1,
    );
  }

  /// Whether the opponent was the bot.
  bool get isAgainstBot => mode == soloMode;

  /// Encodes this result to JSON.
  Map<String, Object?> toJson() => {
    'id': id,
    'mode': mode,
    'difficulty': ?difficulty,
    'startedAt': startedAt,
    'deckName': deckName,
    'leaderId': leaderId,
    'opponentLeaderId': opponentLeaderId,
    'wentFirst': ?wentFirst,
    'won': won,
  };
}

/// How many matches were won, out of how many.
@immutable
class const WinCount({required final int wins, required final int matches}) {
  /// Counts [results].
  WinCount.of(Iterable<PlayedResult> results)
    : this(
        wins: results.where((result) => result.won).length,
        matches: results.length,
      );

  /// Share of the matches won, from 0 to 1, or `null` without a match.
  double? get rate => matches == 0 ? null : wins / matches;

  @override
  bool operator ==(Object other) =>
      other is WinCount && other.wins == wins && other.matches == matches;

  @override
  int get hashCode => Object.hash(wins, matches);

  @override
  String toString() => '$wins of $matches';
}

/// How a player did in some matches.
@immutable
class ResultTally {
  /// Counts [results].
  ResultTally(Iterable<PlayedResult> results)
    : all = .of(results),
      goingFirst = .of(results.where((r) => r.wentFirst ?? false)),
      goingSecond = .of(results.where((r) => !(r.wentFirst ?? true)));

  final WinCount all;

  /// Those in which the player had the first turn. Together with [goingSecond],
  /// these can be fewer than [all], see [PlayedResult.wentFirst].
  final WinCount goingFirst;
  final WinCount goingSecond;
}

/// A deck in the results. A match keeps the name of its deck and not which saved
/// deck it was, so two of the same name and Leader are one.
typedef PlayedDeck = ({String leaderId, String name});

/// The deck of [result], whichever printing its Leader is.
PlayedDeck playedDeckOf(PlayedResult result) => (
  leaderId: normalizeBaseCardId(result.leaderId),
  name: result.deckName.trim(),
);

/// How the player did with each deck, the most played one first.
List<(PlayedDeck, ResultTally)> talliesByDeck(Iterable<PlayedResult> results) =>
    _tallies(results, playedDeckOf);

/// How the player did against each Leader, the most frequent one first.
List<(String, ResultTally)> talliesByOpponent(Iterable<PlayedResult> results) =>
    _tallies(results, (r) => normalizeBaseCardId(r.opponentLeaderId));

List<(K, ResultTally)> _tallies<K>(
  Iterable<PlayedResult> results,
  K Function(PlayedResult result) keyOf,
) {
  final groups = <K, List<PlayedResult>>{};
  for (final result in results) {
    (groups[keyOf(result)] ??= []).add(result);
  }
  final tallies = [
    for (final MapEntry(:key, :value) in groups.entries)
      (key, ResultTally(value)),
  ];
  return tallies..sort((a, b) {
    final byCount = b.$2.all.matches.compareTo(a.$2.all.matches);
    // Or the order would change from one time to the next.
    return byCount != 0 ? byCount : '${a.$1}'.compareTo('${b.$1}');
  });
}
