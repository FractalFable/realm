import 'dart:math' as math;

import 'package:meta/meta.dart';

import '../card_catalog.dart';
import '../deck.dart';
import '../rng.dart';
import '../solo_bot.dart';
import 'match_simulation.dart';
import 'meta_simulator.dart';
import 'pair_player.dart';

/// How long a [DeckImprover] searches. More work finds smaller improvements.
@immutable
class const ImproverEffort({
  /// Times that the deck tries to change.
  final int rounds = 16,

  /// Card swaps that compete in one round.
  final int swapsPerRound = 12,

  /// Pairs of matches that a swap plays before the deck adopts it.
  final int pairsPerSwap = 150,

  /// Pairs of matches in the final check, for each of the two decks.
  final int finalPairs = 300,
}) {
  /// Pairs of matches that a swap has played by the end of each stage of a
  /// round, and how many swaps then go on.
  List<(int pairs, int survivors)> get stages => [
    (math.min(12, pairsPerSwap), 4),
    (math.min(48, pairsPerSwap), 1),
    (pairsPerSwap, 0),
  ];

  /// Most matches that one improvement can take. Nearly all of them do.
  int get maxGames {
    var pairs = finalPairs * 2;
    var played = 0;
    var competing = swapsPerRound;
    for (final (target, survivors) in stages) {
      pairs += rounds * (competing + 1) * (target - played);
      played = target;
      competing = math.min(competing, survivors);
    }
    return pairs * 2;
  }
}

/// Where a [DeckImprover] stands.
@immutable
sealed class const ImproverProgress({
  /// Best deck so far.
  required final DeckList deck,

  /// Matches played so far.
  required final int gamesPlayed,
});

/// The deck tries card swaps.
final class const ImproverSearching({
  required super.deck,
  required super.gamesPlayed,

  /// Round of the search, from 1.
  required final int round,
}) extends ImproverProgress;

/// The first and the last deck play the same new matches.
final class const ImproverChecking({
  required super.deck,
  required super.gamesPlayed,
}) extends ImproverProgress;

/// The search is over. If the final check could not confirm that the changes
/// help, [deck] is the deck from the start, and [after] equals [before].
final class const ImproverDone({
  required super.deck,
  required super.gamesPlayed,

  /// Win rate of the first deck against the meta, in the final check.
  required final double before,

  /// Win rate of [deck] against the meta, in the final check.
  required final double after,

  /// The real gain is within this distance of [gain] with 95% confidence.
  required final double gainMargin,
}) extends ImproverProgress {
  double get gain => after - before;
}

/// Swaps cards of a deck for as long as that wins it more matches in a meta.
///
/// The Leader stays, so the deck keeps its colors. Each round tries several
/// swaps in the same matches as the current deck, drops the weak ones early, and
/// adopts the best one only if its lead is too large to be luck. What a swap
/// shows about its two cards decides which swaps come next.
class DeckImprover {
  /// Throws [ArgumentError] if a deck of [meta] is not legal.
  DeckImprover({
    required this.catalog,
    required List<MetaDeck> meta,
    this.format,
    this.effort = const ImproverEffort(),
    this.difficulty = .tactical,
    this.seed = 1,
  }) : meta = List.unmodifiable(meta) {
    checkMetaDecks(meta, catalog, format: format);
  }

  final CardCatalog catalog;
  final List<MetaDeck> meta;
  final GameFormat? format;
  final ImproverEffort effort;
  final BotDifficulty difficulty;
  final int seed;

  /// Improves [start], with news after every pair of matches. The last item is
  /// an [ImproverDone]. [player] decides where the matches are played, and by
  /// default that is here.
  ///
  /// Fails with an [ArgumentError] if [start] is not legal.
  Stream<ImproverProgress> run(DeckList start, {PairPlayer? player}) async* {
    checkMetaDecks([MetaDeck(deck: start)], catalog, format: format);
    final opponents = _opponents(
      math.max(effort.pairsPerSwap, effort.finalPairs),
    );
    final pool = _pool(start);
    final values = _CardValues(simulationSeed(seed, 0));
    var best = start.expandMainDeck();
    var games = 0;

    final matches = player ?? LocalPairPlayer(catalog);

    // Lets each of [trials] play up to [count] pairs, those of all trials side
    // by side, with news after each.
    Stream<void> play(List<_Trial> trials, int count, int seed) async* {
      final places = [
        for (final trial in trials)
          for (var pair = trial.scores.length; pair < count; pair++)
            (trial, pair),
      ];
      for (final trial in trials) {
        final missing = math.max(0, count - trial.scores.length);
        trial.scores.addAll(List.filled(missing, 0));
      }
      final pairs = [
        for (final (trial, pair) in places)
          MatchPair(
            deck: _deck(start, trial.cards),
            opponent: opponents[pair],
            seed: simulationSeed(seed, pair),
            difficulty: difficulty,
          ),
      ];
      await for (final (i, record) in matches.play(pairs)) {
        final (trial, pair) = places[i];
        trial.scores[pair] = record.winRate;
        games += 2;
        yield null;
      }
    }

    for (var round = 1; round <= effort.rounds; round++) {
      // New matches each round, so that the deck can't adapt to old ones.
      final roundSeed = simulationSeed(seed, round);
      final current = _Trial(best);
      var trials = _propose(best, pool, values);
      if (trials.isEmpty) {
        break;
      }
      for (final (pairs, survivors) in effort.stages) {
        await for (final _ in play([current, ...trials], pairs, roundSeed)) {
          yield ImproverSearching(
            deck: _grouped(start, best),
            gamesPlayed: games,
            round: round,
          );
        }
        trials.sort((a, b) => b.lead(current).compareTo(a.lead(current)));
        if (survivors == 0 && trials.first.leads(current)) {
          best = trials.first.cards;
        }
        trials.skip(survivors).forEach((t) => values.learn(t, current));
        trials = trials.take(survivors).toList();
      }
    }

    // The search picked its winners, so its own numbers flatter them. Only
    // matches that it has never seen show what the changes are worth.
    final checkSeed = simulationSeed(seed, effort.rounds + 1);
    final first = _Trial(start.expandMainDeck());
    final last = _Trial(best);
    await for (final _ in play([first, last], effort.finalPairs, checkSeed)) {
      yield ImproverChecking(deck: _grouped(start, best), gamesPlayed: games);
    }
    final better = last.leads(first);
    yield ImproverDone(
      deck: better ? _grouped(start, best) : start,
      gamesPlayed: games,
      before: first.average,
      after: better ? last.average : first.average,
      gainMargin: better ? 1.96 * last.leadError(first) : 0,
    );
  }

  /// Opponents of the first [count] pairs, mixed evenly by their weight.
  List<DeckList> _opponents(int count) {
    final total = meta.fold(0, (sum, d) => sum + d.weight);
    final credit = List.filled(meta.length, 0);
    return List.generate(count, (_) {
      var next = 0;
      for (var i = 0; i < meta.length; i++) {
        credit[i] += meta[i].weight;
        if (credit[i] > credit[next]) {
          next = i;
        }
      }
      credit[next] -= total;
      return meta[next].deck;
    });
  }

  /// Cards that [deck] may hold: one printing for each base ID, the deck's own
  /// if it has one.
  Map<String, String> _pool(DeckList deck) {
    final leader = catalog.require(deck.leaderId);
    final pool = {
      for (final entry in deck.mainDeck.reversed)
        _base(entry.cardId): entry.cardId,
    };
    for (final card in catalog.manifest.cards) {
      final pack = catalog.packIdFor(card.id);
      if (card.type != .leader &&
          catalog.allowsInDeck(card, leader) &&
          (format == null ||
              format!.packIds.isEmpty ||
              (pack != null && format!.allowsPack(pack))) &&
          catalog.maxCopiesFor(card.baseCardId, format: format) > 0) {
        pool.putIfAbsent(card.baseCardId, () => card.id);
      }
    }
    return pool;
  }

  String _base(String cardId) => catalog.require(cardId).baseCardId;

  /// Different swaps for the deck [cards], those that look best first.
  List<_Trial> _propose(
    List<String> cards,
    Map<String, String> pool,
    _CardValues values,
  ) {
    final copies = <String, int>{};
    for (final card in cards) {
      copies.update(_base(card), (n) => n + 1, ifAbsent: () => 1);
    }
    int room(String base) =>
        catalog.maxCopiesFor(base, format: format) - (copies[base] ?? 0);

    final trials = <(String, String, int), _Trial>{};
    for (
      var tries = 0;
      tries < effort.swapsPerRound * 5 && trials.length < effort.swapsPerRound;
      tries++
    ) {
      // A guess for every card, wide for cards that are little known, so that
      // the search tries those too.
      final guess = {for (final base in pool.keys) base: values.guess(base)};
      String? out;
      String? into;
      for (final MapEntry(key: base, :value) in guess.entries) {
        if (copies.containsKey(base) && (out == null || value < guess[out]!)) {
          out = base;
        }
        if (room(base) > 0 && (into == null || value > guess[into]!)) {
          into = base;
        }
      }
      if (out == null || into == null || out == into) {
        continue;
      }
      final (removed, added) = (out, into);
      final count = [
        values.random(4) + 1,
        copies[removed]!,
        room(added),
      ].reduce(math.min);
      trials.putIfAbsent((removed, added, count), () {
        final swapped = List.of(cards);
        // The new cards take the places of the old ones, so that both decks
        // draw the same cards otherwise and the comparison is sharp.
        for (var i = 0, left = count; left > 0; i++) {
          if (_base(swapped[i]) == removed) {
            swapped[i] = pool[added]!;
            left--;
          }
        }
        return _Trial(swapped, removed: removed, added: added, count: count);
      });
    }
    return trials.values.toList();
  }

  DeckList _deck(DeckList start, List<String> cards) => DeckList(
    name: start.name,
    leaderId: start.leaderId,
    mainDeck: [for (final card in cards) DeckEntry(cardId: card, count: 1)],
  );

  DeckList _grouped(DeckList start, List<String> cards) {
    final counts = <String, int>{};
    for (final card in cards) {
      counts.update(card, (n) => n + 1, ifAbsent: () => 1);
    }
    return DeckList(
      name: start.name,
      leaderId: start.leaderId,
      mainDeck: [
        for (final id in counts.keys.toList()..sort())
          DeckEntry(cardId: id, count: counts[id]!),
      ],
    );
  }
}

/// Copies of each card that [after] has more (positive) or fewer (negative)
/// than [before].
Map<String, int> deckDifference(DeckList before, DeckList after) {
  final difference = <String, int>{};
  for (final (deck, sign) in [(before, -1), (after, 1)]) {
    for (final entry in deck.mainDeck) {
      difference.update(
        entry.cardId,
        (n) => n + sign * entry.count,
        ifAbsent: () => sign * entry.count,
      );
    }
  }
  return difference..removeWhere((_, n) => n == 0);
}

/// A deck that plays the matches of a round, and its score in each pair.
class _Trial {
  _Trial(this.cards, {this.removed = '', this.added = '', this.count = 0});

  final List<String> cards;
  final String removed;
  final String added;
  final int count;
  final List<double> scores = [];

  double get average => scores.isEmpty
      ? 0.5
      : scores.fold<double>(0, (sum, s) => sum + s) / scores.length;

  /// How much more of the same matches this deck wins than [other] does.
  double lead(_Trial other) {
    final n = math.min(scores.length, other.scores.length);
    var sum = 0.0;
    for (var i = 0; i < n; i++) {
      sum += scores[i] - other.scores[i];
    }
    return n == 0 ? 0 : sum / n;
  }

  /// Whether [lead] is too large to be luck, with 95% confidence.
  bool leads(_Trial other) => lead(other) > 1.64 * leadError(other);

  /// Standard error of [lead].
  double leadError(_Trial other) {
    final n = math.min(scores.length, other.scores.length);
    if (n < 2) {
      return 1;
    }
    final mean = lead(other);
    var squares = 0.0;
    for (var i = 0; i < n; i++) {
      final d = scores[i] - other.scores[i] - mean;
      squares += d * d;
    }
    return math.sqrt(squares / (n - 1) / n);
  }
}

/// What the search has learned about each card: how much one copy adds to the
/// win rate compared to an average card, and how sure that is.
class _CardValues {
  _CardValues(int seed) : _rng = SeededRng(seed);

  /// Before any match, one copy is worth about 2 points of win rate more or
  /// less than another.
  static const _unknown = (mean: 0.0, variance: 0.0004);

  final Map<String, ({double mean, double variance})> _values = {};
  SeededRng _rng;

  int random(int max) {
    final (value, next) = _rng.nextInt(max);
    _rng = next;
    return value;
  }

  /// A random value for [card] that fits what is known about it.
  double guess(String card) {
    final (:mean, :variance) = _values[card] ?? _unknown;
    // Twelve uniform numbers add up to a normal one, without functions whose
    // last digit differs between platforms.
    var normal = -6.0;
    for (var i = 0; i < 12; i++) {
      normal += random(1 << 20) / (1 << 20);
    }
    return mean + normal * math.sqrt(variance);
  }

  /// Learns from the lead of [trial] over the deck that it changed.
  void learn(_Trial trial, _Trial current) {
    final added = _values[trial.added] ?? _unknown;
    final removed = _values[trial.removed] ?? _unknown;
    final n = trial.count;
    // A few equal results in a row don't make a small sample certain.
    final noise = math.max(
      trial.leadError(current) * trial.leadError(current),
      0.05 / trial.scores.length,
    );
    final spread = n * n * (added.variance + removed.variance) + noise;
    final surprise = trial.lead(current) - n * (added.mean - removed.mean);
    ({double mean, double variance}) update(
      ({double mean, double variance}) old,
      int sign,
    ) => (
      mean: old.mean + sign * n * old.variance / spread * surprise,
      variance: old.variance * (1 - n * n * old.variance / spread),
    );
    _values[trial.added] = update(added, 1);
    _values[trial.removed] = update(removed, -1);
  }
}
