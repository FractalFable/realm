import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

void main() {
  final catalog = buildDefaultCorsairCatalog();
  final meta = [
    for (final color in <CardColor>[.red, .black])
      MetaDeck(deck: buildStarterDeck(color)),
  ];

  /// Weak cards that fit one Leader, but not so weak that it never wins.
  DeckList weakDeck() {
    final leader = catalog.require('EX02-001');
    final cards = [
      for (final card in catalog.manifest.cards)
        if (card.type != .leader && card.colors.every(leader.colors.contains))
          card,
    ]..sort((a, b) => (a.power ?? 0).compareTo(b.power ?? 0));
    return DeckList(
      name: 'Weak',
      leaderId: leader.id,
      mainDeck: [
        for (final (i, card) in cards.skip(10).take(13).indexed)
          DeckEntry(cardId: card.id, count: i == 12 ? 2 : 4),
      ],
    );
  }

  test('a weak deck gets better, stays legal, and keeps its Leader', () async {
    final start = weakDeck();
    final improver = DeckImprover(
      catalog: catalog,
      meta: meta,
      effort: const ImproverEffort(
        rounds: 4,
        swapsPerRound: 8,
        pairsPerSwap: 40,
        finalPairs: 60,
      ),
    );
    final steps = await improver.run(start).toList();
    final done = steps.last as ImproverDone;
    expect(done.gain, greaterThan(0.1));
    expect(done.gain, greaterThan(done.gainMargin));
    expect(validateDeck(done.deck, catalog), isEmpty);
    expect(done.deck.leaderId, start.leaderId);
    expect(done.deck.name, start.name);
    final difference = deckDifference(start, done.deck);
    expect(difference, isNotEmpty);
    expect(difference.values.reduce((a, b) => a + b), 0);
    expect(steps.whereType<ImproverChecking>().length, 2 * 60);
    expect(done.gamesPlayed, lessThanOrEqualTo(improver.effort.maxGames));
    expect(done.gamesPlayed, greaterThan(improver.effort.maxGames * 0.7));
    var games = 0;
    for (final step in steps) {
      expect(step.gamesPlayed, greaterThanOrEqualTo(games));
      games = step.gamesPlayed;
      expect(step.deck.mainDeckCount, GameRules.builtIn.minDeckSize);
    }
    // It plays hundreds of matches.
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('a deck without any chance learns from weaker opponents', () async {
    final leader = catalog.require('EX02-001');
    final weakest = [
      for (final card in catalog.manifest.cards)
        if (card.type != .leader && card.colors.every(leader.colors.contains))
          card,
    ]..sort((a, b) => (a.power ?? 0).compareTo(b.power ?? 0));
    final start = DeckList(
      name: 'Weakest',
      leaderId: leader.id,
      mainDeck: [
        for (final (i, card) in weakest.take(13).indexed)
          DeckEntry(cardId: card.id, count: i == 12 ? 2 : 4),
      ],
    );
    final done =
        await DeckImprover(
              catalog: catalog,
              meta: meta,
              effort: const ImproverEffort(
                rounds: 6,
                swapsPerRound: 6,
                pairsPerSwap: 24,
                finalPairs: 60,
              ),
            ).run(start).last
            as ImproverDone;
    expect(done.gain, greaterThan(done.gainMargin));
    expect(done.swaps, isNotEmpty);
  });

  test('changes that do not hold up leave the deck as it was', () async {
    final start = buildStarterDeck(.blue);
    // So few matches decide that much of what the search adopts is luck.
    var undone = 0;
    for (var seed = 0; seed < 10; seed++) {
      final steps = await DeckImprover(
        catalog: catalog,
        meta: meta,
        difficulty: .standard,
        seed: seed,
        effort: const ImproverEffort(
          rounds: 6,
          swapsPerRound: 4,
          pairsPerSwap: 4,
          finalPairs: 4,
        ),
      ).run(start).toList();
      final done = steps.last as ImproverDone;
      if (done.after == done.before) {
        expect(done.deck, same(start));
        expect(done.gainMargin, 0);
        final found = steps.whereType<ImproverChecking>().last.deck;
        undone += deckDifference(start, found).isEmpty ? 0 : 1;
      } else {
        expect(done.gain, greaterThan(0.8 * done.gainMargin));
      }
    }
    expect(undone, greaterThan(0));
  });

  test('a format and its limits hold for every deck on the way', () async {
    // Without the format, blue decks take four of each of these two.
    final format = GameFormat(
      id: 'test',
      name: 'Test',
      bannedBaseIds: {'EX02-008'},
      restrictedBaseIds: {'EX02-012': 1},
    );
    final start = buildStarterDeck(.blue);
    var changed = false;
    final improver = DeckImprover(
      catalog: catalog,
      meta: meta,
      format: format,
      difficulty: .standard,
      effort: const ImproverEffort(
        rounds: 8,
        swapsPerRound: 6,
        pairsPerSwap: 40,
        finalPairs: 1,
      ),
    );
    await for (final step in improver.run(start)) {
      changed = changed || deckDifference(start, step.deck).isNotEmpty;
      expect(validateDeck(step.deck, catalog, format: format), isEmpty);
    }
    expect(changed, isTrue);
    expect(
      () => DeckImprover(
        catalog: catalog,
        meta: meta,
        format: catalog.formatById('ex02-only', now: DateTime.utc(2027)),
      ),
      throwsArgumentError,
    );
  });

  test('what the player wishes holds for every deck on the way', () async {
    final start = weakDeck();
    final kept = start.mainDeck.first.cardId;
    final partly = start.mainDeck[1].cardId;
    Future<List<ImproverProgress>> improve(DeckWishes? wishes) => DeckImprover(
      catalog: catalog,
      meta: meta,
      wishes: wishes,
      difficulty: .standard,
      effort: const ImproverEffort(
        rounds: 8,
        swapsPerRound: 6,
        pairsPerSwap: 12,
        finalPairs: 10,
      ),
    ).run(start).toList();

    int changes(DeckList deck) => deckDifference(
      start,
      deck,
    ).values.where((copies) => copies > 0).fold(0, (sum, n) => sum + n);

    final free = await improve(null);
    final found = deckDifference(start, free.last.deck);
    expect(changes(free.last.deck), greaterThan(5));

    final unwanted = {
      for (final MapEntry(:key, :value) in found.entries)
        if (value > 0) key,
    };
    final steps = await improve(
      DeckWishes(keep: {kept: 4, partly: 2}, avoid: unwanted, maxChanges: 5),
    );
    var hasChanged = false;
    for (final step in steps) {
      final difference = deckDifference(start, step.deck);
      hasChanged = hasChanged || difference.isNotEmpty;
      expect(difference[kept] ?? 0, 0);
      expect(difference[partly] ?? 0, greaterThanOrEqualTo(-2));
      expect(unwanted.any(difference.containsKey), isFalse);
      expect(changes(step.deck), lessThanOrEqualTo(5));
      expect(validateDeck(step.deck, catalog), isEmpty);
    }
    expect(hasChanged, isTrue);
    // Two whole searches, which take a slow computer 30 seconds.
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('only owned cards come in', () async {
    final start = weakDeck();
    final leader = catalog.require(start.leaderId);
    final owned = {
      for (final (i, card) in DeckForge(catalog).cardsFor(leader).indexed)
        if (i.isEven) card.baseCardId: 2,
    };
    final steps = await DeckImprover(
      catalog: catalog,
      meta: meta,
      wishes: DeckWishes(owned: owned),
      difficulty: .standard,
      effort: const ImproverEffort(
        rounds: 8,
        swapsPerRound: 6,
        pairsPerSwap: 12,
        finalPairs: 10,
      ),
    ).run(start).toList();
    final before = {for (final e in start.mainDeck) e.cardId: e.count};
    var hasChanged = false;
    for (final step in steps) {
      for (final entry in step.deck.mainDeck) {
        final had = before[entry.cardId] ?? 0;
        if (entry.count > had) {
          hasChanged = true;
          expect(entry.count, lessThanOrEqualTo(owned[entry.cardId] ?? 0));
        }
      }
    }
    expect(hasChanged, isTrue);
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('wishes below zero are refused', () {
    expect(() => DeckWishes(owned: {'EX01-013': -1}), throwsArgumentError);
    expect(() => DeckWishes(keep: {'EX01-013': -1}), throwsArgumentError);
    expect(() => DeckWishes(maxChanges: -1), throwsArgumentError);
  });

  test('at the limit, better cards still replace new ones', () async {
    final start = weakDeck();
    // More power always wins more.
    final original = _power(catalog, start);
    final player = _Scripted(
      (pair) => 0.3 + _power(catalog, pair.deck) - original,
    );
    final done =
        await DeckImprover(
              catalog: catalog,
              meta: meta,
              wishes: DeckWishes(maxChanges: 5),
              effort: const ImproverEffort(
                rounds: 60,
                swapsPerRound: 8,
                pairsPerSwap: 100,
                finalPairs: 100,
              ),
            ).run(start, player: player).last
            as ImproverDone;
    int newCards(Iterable<int> changes) =>
        changes.where((n) => n > 0).fold(0, (sum, n) => sum + n);
    expect(newCards(deckDifference(start, done.deck).values), 5);
    expect(
      newCards([for (final swap in done.swaps) ...swap.changes.values]),
      greaterThan(5),
    );
  });

  test('weaker opponents decide only if strong ones show nothing', () async {
    final start = weakDeck();
    final original = _power(catalog, start);
    Future<ImproverDone> improve(double Function(double gain) strong) async =>
        await DeckImprover(
                  catalog: catalog,
                  meta: meta,
                  effort: const ImproverEffort(
                    rounds: 8,
                    swapsPerRound: 8,
                    pairsPerSwap: 100,
                    finalPairs: 200,
                  ),
                )
                .run(
                  start,
                  player: _Scripted((pair) {
                    final gain = _power(catalog, pair.deck) - original;
                    return pair.opponentDifficulty == .tactical
                        ? strong(gain)
                        : 0.35 + gain / 10;
                  }),
                )
                .last
            as ImproverDone;

    final hopeless = await improve((_) => 0);
    expect(hopeless.opponents, isNot(BotDifficulty.tactical));
    expect(hopeless.gain, greaterThan(0));
    expect(hopeless.swaps, isNotEmpty);

    // Better against weak players, but worse against strong ones.
    final trap = await improve((gain) => gain > 0 ? 0.0 : 0.15);
    expect(trap.opponents, BotDifficulty.tactical);
    expect(trap.deck, same(start));
    expect(trap.swaps, isEmpty);
  });

  test('goes on with the best of several first decks', () async {
    final weak = weakDeck();
    final good = DeckForge(catalog).build(
      name: 'Weak',
      leader: catalog.require(weak.leaderId),
      seed: 1,
      strength: 1,
    );
    const effort = ImproverEffort(
      rounds: 1,
      swapsPerRound: 4,
      pairsPerSwap: 24,
      finalPairs: 30,
    );
    final improver = DeckImprover(catalog: catalog, meta: meta, effort: effort);
    final done =
        await improver.run(weak, others: [weak, good, weak]).last
            as ImproverDone;
    expect(deckDifference(good, done.first), isEmpty);
    expect(done.gamesPlayed, lessThanOrEqualTo(effort.maxGamesWith(4)));
    expect(effort.maxGamesWith(4), greaterThan(effort.maxGames));
    expect(effort.maxGamesWith(1), effort.maxGames);

    await expectLater(
      improver.run(weak, others: [meta.first.deck]),
      emitsError(isArgumentError),
    );
  });

  test('does not look for decks whose matches never end', () async {
    final start = weakDeck();
    final good = DeckForge(catalog).build(
      name: 'Weak',
      leader: catalog.require(start.leaderId),
      seed: 1,
      strength: 1,
    );
    final sign = start.mainDeck.first.cardId;
    expect(good.mainDeck.any((e) => e.cardId == sign), isFalse);
    bool isEndless(DeckList deck) => deck.mainDeck.first.cardId == sign;
    final done =
        await DeckImprover(
                  catalog: catalog,
                  meta: meta,
                  effort: const ImproverEffort(
                    rounds: 1,
                    swapsPerRound: 2,
                    pairsPerSwap: 48,
                    finalPairs: 10,
                  ),
                )
                .run(
                  start,
                  others: [good],
                  player: _Scripted((pair) => 0.3, isEndless: isEndless),
                )
                .last
            as ImproverDone;
    expect(deckDifference(good, done.first), isEmpty);
  });

  test('the result says which swaps led to it, and against whom', () async {
    final start = weakDeck();
    final weighted = [MetaDeck(deck: meta.first.deck, weight: 3), meta.last];
    final done =
        await DeckImprover(
              catalog: catalog,
              meta: weighted,
              difficulty: .standard,
              effort: const ImproverEffort(
                rounds: 4,
                swapsPerRound: 6,
                pairsPerSwap: 30,
                finalPairs: 40,
              ),
            ).run(start).last
            as ImproverDone;
    final difference = <String, int>{};
    for (final DeckSwap(:changes, :gain) in done.swaps) {
      expect(gain, greaterThan(0));
      expect(changes.values.reduce((a, b) => a + b), 0);
      for (final MapEntry(:key, :value) in changes.entries) {
        difference.update(key, (n) => n + value, ifAbsent: () => value);
      }
    }
    difference.removeWhere((_, copies) => copies == 0);
    expect(difference, isNotEmpty);
    expect(deckDifference(start, done.deck), difference);

    for (final (matchups, winRate) in [
      (done.matchupsBefore, done.before),
      (done.matchupsAfter, done.after),
    ]) {
      expect([for (final m in matchups) m.games], [60, 20]);
      final all = matchups.reduce((a, b) => a.plus(b));
      expect(all.wonShare, closeTo(winRate, 1e-9));
    }
  });

  test('in an evolving meta, each deck meets what the others became', () async {
    final start = [
      MetaDeck(deck: weakDeck(), weight: 3),
      MetaDeck(deck: buildStarterDeck(.green)),
    ];
    final steps = await MetaEvolution(
      catalog: catalog,
      meta: start,
      difficulty: .standard,
      effort: const ImproverEffort(
        rounds: 2,
        swapsPerRound: 6,
        pairsPerSwap: 20,
        finalPairs: 20,
      ),
    ).run().toList();
    final finished = [
      for (final step in steps)
        if (step.improvement is ImproverDone) step,
    ];
    expect(
      [for (final step in finished) (step.cycle, step.deck)],
      [(1, 0), (1, 1), (2, 0), (2, 1)],
    );
    final last = finished.last;
    expect(last.decks.first.weight, 3);
    expect(deckDifference(start.first.deck, last.decks.first.deck), isNotEmpty);
    expect(last.decks[1].deck, last.improvement.deck);
    // The first deck of a cycle stays in the meta of the next one.
    expect(finished[1].decks.first.deck, finished[0].improvement.deck);
  });
}

/// Average power of a card in [deck], in thousands.
double _power(CardCatalog catalog, DeckList deck) =>
    deck.mainDeck.fold<double>(
      0,
      (sum, e) => sum + e.count * (catalog.require(e.cardId).power ?? 0),
    ) /
    deck.mainDeckCount /
    1000;

/// Plays no real matches: [_chance] says how likely the deck wins a pair, and
/// the seed decides.
class _Scripted(
  final double Function(MatchPair pair) _chance, {
  final bool Function(DeckList deck)? isEndless,
}) implements PairPlayer {
  @override
  Stream<(int, MatchupRecord)> play(List<MatchPair> pairs) async* {
    for (final (i, pair) in pairs.indexed) {
      yield (
        i,
        isEndless?.call(pair.deck) ?? false
            ? const MatchupRecord(unfinished: 2)
            : pair.seed % 1000 < _chance(pair) * 1000
            ? const MatchupRecord(winsGoingFirst: 1, winsGoingSecond: 1)
            : const MatchupRecord(lossesGoingFirst: 1, lossesGoingSecond: 1),
      );
    }
  }

  @override
  void close() {}
}
