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

  test('simulated matchups show how far to trust the bot', () {
    final plain = RealResults.fromJson(
      resultsOf([
        ['A-001', 'B-001', 60, 100],
        ['C-001', 'A-001', 40, 300],
        ['B-001', 'C-001', 50, 50],
      ]),
    );
    expect(plain.simulationError, isNull);
    expect(plain.evenError, isNull);
    expect(plain.botAdvantage('A-001'), isNull);
    expect(plain.toJson(), isNot(contains('simulated')));

    final results = RealResults.fromJson({
      ...plain.toJson(),
      'simulated': [
        // The other way around than the real one.
        ['B-001', 'A-001', 70, 60],
        ['A-001', 'C-001', 40, 60],
        ['A-001', 'D-001', 1, 60],
      ],
    });
    // 30 instead of 60, and 40 instead of 60.
    expect(results.simulationError, closeTo(.25, 1e-9));
    expect(results.evenError, closeTo(.1, 1e-9));
    expect(results.botAdvantage('A-001_p1'), closeTo(-.25, 1e-9));
    expect(results.botAdvantage('B-001'), closeTo(.3, 1e-9));
    expect(results.botAdvantage('D-001'), isNull);
    expect(results.matchesOf('A-001'), 400);
    expect(results.matchesOf('D-001'), 0);
    expect(RealResults.fromJson(results.toJson()).toJson(), results.toJson());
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

    // How long a match takes can be the same by chance, but not three times.
    List<int> play(CardCatalog catalog, [PlanningWeights? weights]) => [
      for (final seed in [3, 4, 5])
        simulateMatch(
          catalog,
          first: red,
          second: blue,
          seed: seed,
          difficulty: .planning,
          effort: const PlanningEffort(guesses: 1, moves: 4),
          firstWeights: weights,
          secondWeights: weights,
        ).turns,
    ];
    final usual = play(CardCatalog.fromManifest(base));
    final fromPack = play(CardCatalog.fromManifest(pack));
    expect(fromPack, isNot(usual));
    expect(
      fromPack,
      play(CardCatalog.fromManifest(base), PlanningWeights.blank),
    );
  });
}
