import 'package:meta/meta.dart';

/// Wins that end a run as well as it can.
const int maxArenaWins = 7;

/// Losses that end a run.
const int maxArenaLosses = 3;

/// One run through the arena, from the choice of a Leader over the draft to its
/// last match. `ArenaEngine` says what the player can do in it.
@immutable
class ArenaRun {
  /// Creates an [ArenaRun].
  ArenaRun({
    required this.seed,
    this.leaderId,
    Map<String, int> deck = const {},
    Map<String, int> joined = const {},
    this.steps = 0,
    this.trades = 0,
    this.wins = 0,
    this.losses = 0,
    this.wonLast = false,
    this.hasRetired = false,
  }) : deck = Map.unmodifiable(deck),
       joined = Map.unmodifiable(joined);

  /// Decodes what [toJson] wrote. Throws if [json] is something else.
  factory ArenaRun.fromJson(Map<String, Object?> json) => ArenaRun(
    seed: json['seed']! as int,
    leaderId: json['leaderId'] as String?,
    deck: (json['deck']! as Map<String, Object?>).cast<String, int>(),
    // Older runs do not have it.
    joined: (json['joined'] as Map<String, Object?>? ?? const {})
        .cast<String, int>(),
    steps: json['steps']! as int,
    trades: json['trades']! as int,
    wins: json['wins']! as int,
    losses: json['losses']! as int,
    wonLast: json['wonLast']! as bool,
    hasRetired: json['hasRetired']! as bool,
  );

  /// Decides everything that is random, so opening the app again changes
  /// nothing.
  final int seed;

  /// The Leader, or `null` until the player has chosen one.
  final String? leaderId;

  /// Copies of each card by its ID, in the order in which they came.
  final Map<String, int> deck;

  /// After how many matches the newest copy of a card came. Those from the
  /// start, and those of older runs, are missing.
  final Map<String, int> joined;

  /// How many offers the player has answered, in the draft and after matches.
  final int steps;

  /// How many cards the player may still trade before the next match.
  final int trades;

  /// Matches won.
  final int wins;

  /// Matches lost.
  final int losses;

  /// Whether the player won the match before these [trades].
  final bool wonLast;

  /// Whether the player has ended the run early.
  final bool hasRetired;

  /// How many cards the deck has.
  int get deckSize => deck.values.fold(0, (sum, count) => sum + count);

  /// Whether no match follows any more.
  bool get isOver =>
      hasRetired || wins >= maxArenaWins || losses >= maxArenaLosses;

  /// This run with other values.
  ArenaRun copyWith({
    String? leaderId,
    Map<String, int>? deck,
    Map<String, int>? joined,
    int? steps,
    int? trades,
    int? wins,
    int? losses,
    bool? wonLast,
    bool? hasRetired,
  }) => ArenaRun(
    seed: seed,
    leaderId: leaderId ?? this.leaderId,
    deck: deck ?? this.deck,
    joined: joined ?? this.joined,
    steps: steps ?? this.steps,
    trades: trades ?? this.trades,
    wins: wins ?? this.wins,
    losses: losses ?? this.losses,
    wonLast: wonLast ?? this.wonLast,
    hasRetired: hasRetired ?? this.hasRetired,
  );

  /// Encodes this run to JSON.
  Map<String, Object?> toJson() => {
    'seed': seed,
    'leaderId': ?leaderId,
    'deck': deck,
    if (joined.isNotEmpty) 'joined': joined,
    'steps': steps,
    'trades': trades,
    'wins': wins,
    'losses': losses,
    'wonLast': wonLast,
    'hasRetired': hasRetired,
  };
}
