import 'dart:math' as math;

import 'package:meta/meta.dart';

import '../card_catalog.dart';
import '../card_fit.dart';
import '../deck.dart';
import '../planning_bot.dart';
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

  /// Pairs of matches that show how strong the opponents may be.
  int get _trialPairs => math.min(12, pairsPerSwap);

  /// Pairs of matches after which only one of several first decks is left.
  int get _draftPairs => math.min(48, pairsPerSwap);

  /// How many of [drafts] first decks play all of [_draftPairs].
  static int _goodDrafts(int drafts) => (drafts / 3).ceil();

  /// Most matches that one improvement can take. Most of them take nearly as
  /// many, and only weak decks need them all.
  int get maxGames => maxGamesWith(1);

  /// Like [maxGames], if the search first chooses one of [drafts] decks.
  int maxGamesWith(int drafts) {
    var pairs =
        finalPairs * 4 + _trialPairs * BotDifficulty.values.length * drafts;
    if (drafts > 1) {
      pairs += _goodDrafts(drafts) * (_draftPairs - _trialPairs);
    }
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

/// What the player wants of an improved deck, even if it costs wins. Cards are
/// named by their base IDs, so that every printing counts.
@immutable
class DeckWishes {
  DeckWishes({
    Map<String, int> keep = const {},
    Set<String> avoid = const {},
    this.maxChanges,
    Map<String, int>? owned,
  }) : keep = Map.unmodifiable({
         for (final MapEntry(:key, :value) in keep.entries)
           normalizeBaseCardId(key): value,
       }),
       avoid = Set.unmodifiable(avoid.map(normalizeBaseCardId)),
       owned = owned == null ? null : Map.unmodifiable(owned) {
    for (final copies in [...keep.values, ?maxChanges, ...?owned?.values]) {
      if (copies < 0) {
        throw ArgumentError.value(copies, 'wishes', 'Must not be negative.');
      }
    }
  }

  /// Cards that make the deck what it is, and how many copies have to stay. If
  /// the deck has fewer, all of them stay.
  final Map<String, int> keep;

  /// Cards that must not come into the deck. Copies that it has already may
  /// stay or go.
  final Set<String> avoid;

  /// How many cards may be others than at the start, or `null` for any number.
  final int? maxChanges;

  /// If it is there, only these cards may come in, and only until the deck has
  /// that many copies. Copies that it has already may stay or go.
  final Map<String, int>? owned;

  /// How many copies of [base] a deck may take, if the rules allow [most].
  int _most(String base, int most) =>
      owned == null ? most : math.min(most, owned![base] ?? 0);
}

/// One change that a [DeckImprover] adopted.
@immutable
class const DeckSwap({
  /// Copies of each card that came in (positive) or left (negative), by its base
  /// ID.
  required final Map<String, int> changes,

  /// How much more the deck won with it, from 0 to 1, in the matches that chose
  /// it. As the best of several, it looks a little better than it is.
  required final double gain,
});

/// Where a [DeckImprover] stands.
@immutable
sealed class const ImproverProgress({
  /// Best deck so far.
  required final DeckList deck,

  /// Matches played so far.
  required final int gamesPlayed,

  /// The changes from the first deck to the best one, in the order in which
  /// they were found. A later one can take back a part of an earlier one.
  required final List<DeckSwap> swaps,
});

/// The deck tries card swaps.
final class const ImproverSearching({
  required super.deck,
  required super.gamesPlayed,
  required super.swaps,

  /// Round of the search, from 1.
  required final int round,
}) extends ImproverProgress;

/// The first and the last deck play the same new matches.
final class const ImproverChecking({
  required super.deck,
  required super.gamesPlayed,
  required super.swaps,
}) extends ImproverProgress;

/// The search is over. If the final check could not confirm that the changes
/// help, [deck] is [first], and [after] equals [before].
final class const ImproverDone({
  required super.deck,
  required super.gamesPlayed,
  required super.swaps,

  /// The deck that the changes began with.
  required final DeckList first,

  /// Win rate of [first] against the meta, in the final check.
  required final double before,

  /// Win rate of [deck] against the meta, in the final check.
  required final double after,

  /// How well the opponents of the final check were played. Usually that is as
  /// well as the deck itself, and only for a deck that has next to no chance
  /// then, it is less. Its win rates are too high in that case, and only the
  /// [gain] means something.
  required final BotDifficulty opponents,

  /// The real gain is within this distance of [gain] with 95% confidence.
  required final double gainMargin,

  /// How the first deck did against each deck of the meta in the final check,
  /// in the order of the meta. The matches of all of them together are about
  /// [before].
  required final List<MatchupRecord> matchupsBefore,

  /// Like [matchupsBefore], for [deck].
  required final List<MatchupRecord> matchupsAfter,
}) extends ImproverProgress {
  double get gain => after - before;
}

/// Swaps cards of a deck for as long as that wins it more matches in a meta.
///
/// The Leader stays, so the deck keeps its colors. Each round tries several
/// swaps in the same matches as the current deck, drops the weak ones early, and
/// adopts the best one only if its lead is too large to be luck. What a swap
/// shows about its cards decides which swaps come next. The first ones are
/// guesses from what is printed on the cards, see [CardFit].
///
/// A deck that loses nearly every match shows no difference between two cards.
/// So its opponents play worse than it does at first, and better as soon as it
/// can keep up.
///
/// Its [wishes] hold in every round, so a deck with an unusual idea gets better
/// at that idea instead of turning into another deck.
class DeckImprover {
  /// Throws [ArgumentError] if a deck of [meta] is not legal.
  DeckImprover({
    required this.catalog,
    required List<MetaDeck> meta,
    this.format,
    this.effort = const ImproverEffort(),
    this.difficulty = .tactical,
    this.thinking = const PlanningEffort(),
    this.seed = 1,
    DeckWishes? wishes,
  }) : wishes = wishes ?? DeckWishes(),
       meta = List.unmodifiable(meta) {
    checkMetaDecks(meta, catalog, format: format);
  }

  final CardCatalog catalog;
  final List<MetaDeck> meta;
  final GameFormat? format;
  final ImproverEffort effort;
  final BotDifficulty difficulty;

  /// How long the bots think at [BotDifficulty.planning].
  final PlanningEffort thinking;
  final DeckWishes wishes;
  final int seed;

  /// Improves [start], with news after every pair of matches. The last item is
  /// an [ImproverDone]. [player] decides where the matches are played, and by
  /// default that is here.
  ///
  /// With [others], such as those of `DeckForge.drafts`, it first finds out which
  /// of all these decks for the same Leader wins most, and goes on with that.
  ///
  /// Fails with an [ArgumentError] if one of them is not legal.
  Stream<ImproverProgress> run(
    DeckList start, {
    List<DeckList> others = const [],
    PairPlayer? player,
  }) async* {
    final drafts = [start, ...others];
    checkMetaDecks(
      [for (final deck in drafts) MetaDeck(deck: deck)],
      catalog,
      format: format,
    );
    if (others.any((deck) => deck.leaderId != start.leaderId)) {
      throw ArgumentError.value(others, 'others', 'Need the same Leader.');
    }
    final opponents = _opponents(
      math.max(effort.pairsPerSwap, effort.finalPairs),
    );
    var first = start;
    var best = first.expandMainDeck();
    final swaps = <DeckSwap>[];
    var games = 0;

    final matches = player ?? LocalPairPlayer(catalog);

    // Lets each of [trials] play up to [count] pairs, those of all trials side
    // by side, with news after each.
    Stream<void> play(
      List<_Trial> trials,
      int count,
      int seed, {
      BotDifficulty? against,
    }) async* {
      final places = [
        for (final trial in trials)
          for (var pair = trial.scores.length; pair < count; pair++)
            (trial, pair),
      ];
      for (final trial in trials) {
        final missing = math.max(0, count - trial.scores.length);
        trial.records.addAll(List.filled(missing, const MatchupRecord()));
        trial.scores.addAll(List.filled(missing, 0));
      }
      final pairs = [
        for (final (trial, pair) in places)
          MatchPair(
            deck: _deck(start, trial.cards),
            opponent: meta[opponents[pair]].deck,
            seed: simulationSeed(seed, pair),
            difficulty: difficulty,
            opponentDifficulty: against,
            effort: thinking,
          ),
      ];
      await for (final (i, record) in matches.play(pairs)) {
        final (trial, pair) = places[i];
        trial.records[pair] = record;
        trial.scores[pair] = record.wonShare;
        games += 2;
        yield null;
      }
    }

    var level = difficulty;
    // Lower levels for as long as the deck has too few chances.
    while (level.index > 0 || drafts.length > 1) {
      final trials = [for (final deck in drafts) _Trial(deck.expandMainDeck())];
      final trialSeed = simulationSeed(seed, effort.rounds + 3 + level.index);
      Stream<ImproverProgress> tryOut(int count, int pairs) async* {
        final playing = trials.take(count).toList();
        await for (final _ in play(playing, pairs, trialSeed, against: level)) {
          yield ImproverSearching(
            deck: _grouped(start, best),
            gamesPlayed: games,
            swaps: const [],
            round: 1,
          );
        }
        // The first of equal ones stays the first.
        final places = {for (final (i, t) in trials.indexed) t: i};
        trials.sort((a, b) {
          final difference = b.average.compareTo(a.average);
          return difference != 0
              ? difference
              : places[a]!.compareTo(places[b]!);
        });
        best = trials.first.cards;
      }

      yield* tryOut(trials.length, effort._trialPairs);
      if (trials.first.average < _tooWeak && level.index > 0) {
        level = BotDifficulty.values[level.index - 1];
        continue;
      }
      if (drafts.length > 1) {
        final good = ImproverEffort._goodDrafts(drafts.length);
        trials.length = good;
        yield* tryOut(good, effort._draftPairs);
        first = _grouped(start, best);
      }
      break;
    }
    final original = best;
    final pool = _pool(first);
    final values = _CardValues(simulationSeed(seed, 0), _hunches(first, pool));

    for (var round = 1; round <= effort.rounds; round++) {
      // New matches each round, so that the deck can't adapt to old ones.
      final roundSeed = simulationSeed(seed, round);
      final current = _Trial(best);
      var trials = _propose(original, best, pool, values);
      if (trials.isEmpty) {
        continue;
      }
      for (final (pairs, survivors) in effort.stages) {
        await for (final _ in play(
          [current, ...trials],
          pairs,
          roundSeed,
          against: level,
        )) {
          yield ImproverSearching(
            deck: _grouped(start, best),
            gamesPlayed: games,
            swaps: List.unmodifiable(swaps),
            round: round,
          );
        }
        trials.sort((a, b) => b.lead(current).compareTo(a.lead(current)));
        if (survivors == 0 && trials.first.leads(current)) {
          final winner = trials.first;
          best = winner.cards;
          swaps.add(
            DeckSwap(
              changes: Map.unmodifiable(winner.changes),
              gain: winner.lead(current),
            ),
          );
        }
        trials.skip(survivors).forEach((t) => values.learn(t, current));
        trials = trials.take(survivors).toList();
      }
      if (current.average > _strongEnough && level != difficulty) {
        level = BotDifficulty.values[level.index + 1];
      } else if (current.average < _tooWeak && level.index > 0) {
        level = BotDifficulty.values[level.index - 1];
      }
    }

    // The search picked its winners, so its own numbers flatter them. Only
    // matches that it has never seen show what the changes are worth.
    Stream<ImproverProgress> check(
      _Trial first,
      _Trial last,
      BotDifficulty against,
    ) async* {
      final checkSeed = simulationSeed(
        seed,
        effort.rounds + (against == difficulty ? 1 : 2),
      );
      final pairs = effort.finalPairs;
      await for (final _ in play(
        [first, last],
        pairs,
        checkSeed,
        against: against,
      )) {
        yield ImproverChecking(
          deck: _grouped(start, best),
          gamesPlayed: games,
          swaps: List.unmodifiable(swaps),
        );
      }
    }

    var opponentsPlay = difficulty;
    var unchanged = _Trial(original);
    var last = _Trial(best);
    yield* check(unchanged, last, difficulty);
    if (level != difficulty &&
        !last.leads(unchanged) &&
        !unchanged.leads(last) &&
        last.average < _tooWeak) {
      // Strong opponents beat both decks. Weaker ones may show a difference,
      // and if they don't, the first check says more.
      final weakFirst = _Trial(original);
      final weakLast = _Trial(best);
      yield* check(weakFirst, weakLast, level);
      if (weakLast.leads(weakFirst)) {
        (unchanged, last, opponentsPlay) = (weakFirst, weakLast, level);
      }
    }
    final better = last.leads(unchanged);
    yield ImproverDone(
      deck: better ? _grouped(start, best) : first,
      gamesPlayed: games,
      swaps: better ? List.unmodifiable(swaps) : const [],
      first: first,
      before: unchanged.average,
      after: better ? last.average : unchanged.average,
      opponents: opponentsPlay,
      gainMargin: better ? 1.96 * last.leadError(unchanged) : 0,
      matchupsBefore: _byOpponent(unchanged, opponents),
      matchupsAfter: _byOpponent(better ? last : unchanged, opponents),
    );
  }

  /// A deck that wins less than this needs weaker opponents to learn anything,
  /// and one that wins more than the other can take stronger ones.
  static const _tooWeak = 0.2;
  static const _strongEnough = 0.7;

  /// The matches of [trial] against each deck of the meta.
  List<MatchupRecord> _byOpponent(_Trial trial, List<int> opponents) {
    final records = List.filled(meta.length, const MatchupRecord());
    for (final (pair, record) in trial.records.indexed) {
      records[opponents[pair]] = records[opponents[pair]].plus(record);
    }
    return List.unmodifiable(records);
  }

  /// What one copy of each card of [pool] may add, before any match.
  Map<String, double> _hunches(DeckList start, Map<String, String> pool) {
    // Without wishes, the whole deck is the idea.
    final kept = start.mainDeck.where(
      (entry) =>
          wishes.keep.isEmpty || wishes.keep.containsKey(_base(entry.cardId)),
    );
    final fit = CardFit([
      catalog.require(start.leaderId),
      for (final entry in kept) catalog.require(entry.cardId),
    ]);
    return {
      for (final MapEntry(key: base, value: id) in pool.entries)
        base: _CardValues.hunch * fit.of(catalog.require(id)),
    };
  }

  /// Opponents of the first [count] pairs, mixed evenly by their weight, as
  /// positions in [meta].
  List<int> _opponents(int count) {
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
      return next;
    });
  }

  /// Cards that [deck] may hold: one printing for each base ID, the deck's own
  /// if it has one. New ones are only cards that the engine can play as printed.
  Map<String, String> _pool(DeckList deck) {
    final leader = catalog.require(deck.leaderId);
    // Cards that stay whatever happens.
    final fixed = [leader.baseCardId, ...wishes.keep.keys];
    final pool = {
      for (final entry in deck.mainDeck.reversed)
        _base(entry.cardId): entry.cardId,
    };
    for (final card in catalog.manifest.cards) {
      final pack = catalog.packIdFor(card.id);
      if (card.type != .leader &&
          !card.isUnscripted &&
          !wishes.avoid.contains(card.baseCardId) &&
          wishes._most(card.baseCardId, 1) > 0 &&
          catalog.allowsInDeck(card, leader) &&
          (format == null ||
              format!.packIds.isEmpty ||
              (pack != null && format!.allowsPack(pack))) &&
          catalog.maxCopiesFor(card.baseCardId, format: format) > 0 &&
          (format?.foesOf(card.baseCardId, fixed).isEmpty ?? true)) {
        pool.putIfAbsent(card.baseCardId, () => card.id);
      }
    }
    return pool;
  }

  String _base(String cardId) => catalog.require(cardId).baseCardId;

  /// Different swaps for the deck [cards], those that look best first.
  List<_Trial> _propose(
    List<String> original,
    List<String> cards,
    Map<String, String> pool,
    _CardValues values,
  ) {
    final trials = <String, _Trial>{};
    for (
      var tries = 0;
      tries < effort.swapsPerRound * 5 && trials.length < effort.swapsPerRound;
      tries++
    ) {
      final swapped = _swapped(original, cards, pool, values);
      final changes = _changesOf(cards, swapped);
      if (changes.isNotEmpty) {
        trials.putIfAbsent(
          (swapped.map(_base).toList()..sort()).join(' '),
          () => _Trial(swapped, changes: changes),
        );
      }
    }
    return trials.values.toList();
  }

  /// [cards] with one to [_mostSwaps] kinds of cards replaced. Several at once
  /// make a difference that shows in few matches, and tell about more cards.
  List<String> _swapped(
    List<String> original,
    List<String> cards,
    Map<String, String> pool,
    _CardValues values,
  ) {
    // A guess for every card, wide for cards that are little known, so that the
    // search tries those too.
    final guess = {for (final base in pool.keys) base: values.guess(base)};
    final before = <String, int>{};
    for (final card in original) {
      before.update(_base(card), (n) => n + 1, ifAbsent: () => 1);
    }
    var result = cards;
    for (var left = values.random(_mostSwaps) + 1; left > 0; left--) {
      final copies = <String, int>{};
      for (final card in result) {
        copies.update(_base(card), (n) => n + 1, ifAbsent: () => 1);
      }
      int room(String base) =>
          wishes.avoid.contains(base) ||
              (format?.foesOf(base, copies.keys).isNotEmpty ?? false)
          ? 0
          : wishes._most(base, catalog.maxCopiesFor(base, format: format)) -
                (copies[base] ?? 0);
      // Close to the limit, mostly cards that are new already can go again.
      final changesLeft =
          (wishes.maxChanges ?? result.length) - _changes(original, result);
      int spare(String base) {
        final held = copies[base] ?? 0;
        final isNew = math.max(0, held - (before[base] ?? 0));
        final free = held - (wishes.keep[base] ?? 0);
        return math.max(0, math.min(free, isNew + changesLeft));
      }

      String? out;
      String? into;
      for (final MapEntry(key: base, :value) in guess.entries) {
        if (spare(base) > 0 && (out == null || value < guess[out]!)) {
          out = base;
        }
        if (room(base) > 0 && (into == null || value > guess[into]!)) {
          into = base;
        }
      }
      if (out == null || into == null || guess[into]! <= guess[out]!) {
        break;
      }
      final next = List.of(result);
      // The new cards take the places of the old ones, so that both decks draw
      // the same cards otherwise and the comparison is sharp.
      var count = [
        values.random(4) + 1,
        spare(out),
        room(into),
      ].reduce(math.min);
      for (var i = 0; count > 0; i++) {
        if (_base(next[i]) == out) {
          next[i] = pool[into]!;
          count--;
        }
      }
      result = next;
    }
    return result;
  }

  static const _mostSwaps = 4;

  /// Copies of each card, by its base ID, that [after] has more or fewer.
  Map<String, int> _changesOf(List<String> before, List<String> after) {
    final changes = <String, int>{};
    for (final (cards, sign) in [(before, -1), (after, 1)]) {
      for (final card in cards) {
        changes.update(_base(card), (n) => n + sign, ifAbsent: () => sign);
      }
    }
    return changes..removeWhere((_, n) => n == 0);
  }

  /// How many cards of [cards] are not in [original].
  int _changes(List<String> original, List<String> cards) {
    final left = original.map(_base).toList();
    return cards.where((card) => !left.remove(_base(card))).length;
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
  _Trial(this.cards, {this.changes = const {}});

  final List<String> cards;

  /// Copies of each card more or fewer than in the deck of the round.
  final Map<String, int> changes;

  /// Result of each pair, and the share of it that was won.
  final List<MatchupRecord> records = [];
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
  _CardValues(int seed, this._hunches) : _rng = SeededRng(seed);

  /// What the best fitting card may add to the win rate, compared to one that
  /// has nothing to do with the rest.
  static const hunch = 0.02;

  final Map<String, double> _hunches;

  /// Before any match, one copy is worth about 2 points of win rate more or
  /// less than another.
  ({double mean, double variance}) _known(String card) =>
      _values[card] ?? (mean: _hunches[card] ?? 0, variance: 0.0004);

  final Map<String, ({double mean, double variance})> _values = {};
  SeededRng _rng;

  int random(int max) {
    final (value, next) = _rng.nextInt(max);
    _rng = next;
    return value;
  }

  /// A random value for [card] that fits what is known about it.
  double guess(String card) {
    final (:mean, :variance) = _known(card);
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
    final known = {for (final card in trial.changes.keys) card: _known(card)};
    // A few equal results in a row don't make a small sample certain.
    final noise = math.max(
      trial.leadError(current) * trial.leadError(current),
      0.05 / trial.scores.length,
    );
    var expected = 0.0;
    var spread = noise;
    for (final MapEntry(key: card, value: n) in trial.changes.entries) {
      expected += n * known[card]!.mean;
      spread += n * n * known[card]!.variance;
    }
    final surprise = trial.lead(current) - expected;
    for (final MapEntry(key: card, value: n) in trial.changes.entries) {
      final (:mean, :variance) = known[card]!;
      _values[card] = (
        mean: mean + n * variance / spread * surprise,
        variance: variance * (1 - n * n * variance / spread),
      );
    }
  }
}
