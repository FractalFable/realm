import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

void main() {
  final base = buildStarterCatalog().manifest;
  final red = buildStarterDeck(.red);
  final blue = buildStarterDeck(.blue);

  Map<String, Object?> resultsOf(Object? matchups) => {
    'source': 'Counted by hand.',
    'matchups': matchups,
  };

  CardPackManifest packWith(Map<String, Object?> more) =>
      CardPackManifest.fromJson({...base.toJson(), ...more});

  test('real results go both ways and survive the wire', () {
    final pack = packWith({
      'results': resultsOf([
        ['A-001', 'B-001', 41.2, 817],
      ]),
    });
    final results = CardPackManifest.fromJson(pack.toJson()).results!;
    expect(results.source, 'Counted by hand.');
    final there = results.matchup('A-001', 'B-001')!;
    expect(there.winRate, closeTo(.412, 1e-9));
    expect(there.matches, 817);
    // Other artwork is the same Leader.
    final back = results.matchup('B-001', 'A-001_p1')!;
    expect(back.winRate, closeTo(.588, 1e-9));
    expect(back.matches, 817);
    expect(results.matchup('A-001', 'C-001'), isNull);
    expect(results.matchup('A-001', 'A-001_p1'), isNull);
    expect(base.toJson(), isNot(contains('results')));
  });

  test('results that make no sense are refused', () {
    for (final row in <Object?>[
      ['A-001', 'B-001', 41],
      ['A-001', 'B-001', 141, 10],
      ['A-001', 'B-001', -1, 10],
      ['A-001', 'B-001', 41, 0],
      'A-001',
    ]) {
      expect(
        () => packWith({
          'results': resultsOf([row]),
        }),
        throwsArgumentError,
        reason: '$row',
      );
    }
    for (final rows in [
      [
        ['A-001', 'A-001_p1', 52, 900],
      ],
      [
        ['A-001', 'B-001', 60, 10],
        ['B-001', 'A-001_p1', 60, 10],
      ],
      [
        ['A-001', 'B-001', 60, 10],
        ['A-001_p1', 'B-001', 55, 10],
      ],
    ]) {
      expect(
        () => packWith({'results': resultsOf(rows)}),
        throwsArgumentError,
        reason: '$rows',
      );
    }
    expect(
      () => packWith({
        'results': {'matchups': <Object?>[]},
      }),
      throwsArgumentError,
    );
    expect(
      () => packWith({
        'results': {...resultsOf(const <Object?>[]), 'more': 1},
      }),
      throwsArgumentError,
    );
  });

  test('a pack says what its bot cares about, and what people did', () {
    final pack = packWith({
      'bot': PlanningWeights.blank.toJson(),
      'results': resultsOf(const <Object?>[]),
    });
    final merged = CardCatalog.merge([pack, buildEx02PackManifest()]);
    expect(merged.manifest.bot!.now, PlanningWeights.blank.now);
    expect(merged.manifest.results!.source, 'Counted by hand.');

    SimulatedMatch play(CardCatalog catalog, [PlanningWeights? weights]) =>
        simulateMatch(
          catalog,
          first: red,
          second: blue,
          seed: 3,
          difficulty: .planning,
          effort: const PlanningEffort(guesses: 1, moves: 4),
          firstWeights: weights,
          secondWeights: weights,
        );
    final usual = play(CardCatalog.fromManifest(base));
    final fromPack = play(CardCatalog.fromManifest(pack));
    expect(fromPack.turns, isNot(usual.turns));
    expect(
      fromPack.turns,
      play(CardCatalog.fromManifest(base), PlanningWeights.blank).turns,
    );
  });

  test('a simulation lets others work after every move', () {
    final simulator = MetaSimulator(
      catalog: buildStarterCatalog(),
      decks: [
        MetaDeck(deck: red),
        MetaDeck(deck: blue),
      ],
      gamesPerMatchup: 4,
    );
    final steps = simulator.steps().toList();
    final reports = simulator.run().toList();
    expect(reports, hasLength(2));
    expect(steps.nonNulls, hasLength(2));
    expect(steps.length, greaterThan(100));
    expect(steps.last!.gamesPlayed, 4);
    expect(reports.last.matchup(0, 1).wins, steps.last!.matchup(0, 1).wins);
  });
}
