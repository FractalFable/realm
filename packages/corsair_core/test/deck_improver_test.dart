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
    expect(done.gamesPlayed, improver.effort.maxGames);
    var games = 0;
    for (final step in steps) {
      expect(step.gamesPlayed, greaterThanOrEqualTo(games));
      games = step.gamesPlayed;
      expect(step.deck.mainDeckCount, GameRules.builtIn.minDeckSize);
    }
    // It plays hundreds of matches.
  }, timeout: const Timeout(Duration(minutes: 2)));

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
        format: catalog.formatById('ex02-only'),
      ),
      throwsArgumentError,
    );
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
