import 'dart:async';
import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_core/testing.dart';
import 'package:test/test.dart';

void main() {
  final catalog = buildDefaultCorsairCatalog();
  final red = buildStarterDeck(.red);
  final blue = buildStarterDeck(.blue);
  final pairs = [
    for (var i = 0; i < 12; i++)
      MatchPair(
        deck: red,
        opponent: blue,
        seed: simulationSeed(3, i),
        difficulty: .standard,
      ),
  ];

  Map<int, Object?> byIndex(List<(int, MatchupRecord)> results) => {
    for (final (i, record) in results) i: record.toJson(),
  };
  final expected = {
    for (final (i, pair) in pairs.indexed) i: pair.play(catalog).toJson(),
  };

  PooledPairPlayer pool(List<PairWorker> workers) {
    final player = PooledPairPlayer(catalog, workers);
    addTearDown(player.close);
    return player;
  }

  test('pairs, records, and the catalog survive the way to a worker', () {
    final there = CardCatalog.fromJson(
      (jsonDecode(jsonEncode(catalog)) as Map).cast(),
    );
    expect(there.fingerprint, catalog.fingerprint);
    expect(there.manifest.toJson(), catalog.manifest.toJson());
    final other = CardCatalog.fromManifest(lanternPack());
    final otherThere = CardCatalog.fromJson(
      (jsonDecode(jsonEncode(other)) as Map).cast(),
    );
    expect(otherThere.rules.toJson(), other.rules.toJson());

    final pair = MatchPair(
      deck: red,
      opponent: blue,
      seed: 0xFFFFFFFF,
      difficulty: .planning,
      effort: const PlanningEffort(guesses: 1, moves: 3, answer: .25),
    );
    final copy = MatchPair.fromJson(
      (jsonDecode(jsonEncode(pair)) as Map).cast(),
    );
    expect(copy.toJson(), pair.toJson());
    final record = pair.play(catalog);
    expect(record.games, 2);
    expect(copy.play(there).toJson(), record.toJson());
    expect(MatchupRecord.fromJson(record.toJson()).toJson(), record.toJson());
  });

  test('a match lets others work after every move', () async {
    expect(pairs.first.steps(catalog).length, greaterThan(100));
    var turns = 0;
    final timer = Timer.periodic(Duration.zero, (_) => turns++);
    final results = await LocalPairPlayer(catalog).play(pairs).toList();
    timer.cancel();
    expect(byIndex(results), expected);
    expect(turns, greaterThan(1));
  });

  test('workers share the pairs, each one at a time', () async {
    final workers = [for (var i = 0; i < 3; i++) _Worker(catalog)];
    final player = pool(workers);
    expect(byIndex(await player.play(pairs).toList()), expected);
    expect([for (final w in workers) w.played], everyElement(greaterThan(1)));
    expect([for (final w in workers) w.mostAtOnce], everyElement(1));
    expect(await player.play(const []).toList(), isEmpty);
    // It can be used again, also for two things at the same time.
    final both = await Future.wait([
      player.play(pairs).toList(),
      player.play(pairs.reversed.toList()).toList(),
    ]);
    expect(byIndex(both.first), expected);
    expect(both.last, hasLength(pairs.length));
    player.close();
    expect([for (final w in workers) w.isClosed], everyElement(isTrue));
  });

  test('the order in which matches end changes no result', () async {
    final meta = [MetaDeck(deck: red), MetaDeck(deck: blue, weight: 2)];
    MetaEvolution evolution() => MetaEvolution(
      catalog: catalog,
      meta: meta,
      cycles: 1,
      difficulty: .standard,
      seed: 5,
      effort: const ImproverEffort(
        rounds: 3,
        swapsPerRound: 5,
        pairsPerSwap: 16,
        finalPairs: 10,
      ),
    );
    MetaSimulator simulator() => MetaSimulator(
      catalog: catalog,
      decks: meta,
      gamesPerMatchup: 20,
      difficulty: .standard,
    );
    final player = pool([
      // The first ones take the longest, so that later ones overtake them.
      for (var i = 0; i < 4; i++)
        _Worker(catalog, delay: Duration(milliseconds: 8 - 2 * i)),
    ]);
    List<Object?> told(List<MetaEvolutionProgress> steps) => [
      for (final step in steps)
        if (step.improvement case final ImproverDone done)
          [done.deck.toJson(), done.before, done.after, done.gainMargin],
      steps.length,
      steps.last.improvement.gamesPlayed,
    ];
    expect(
      told(await evolution().run(player: player).toList()),
      told(await evolution().run().toList()),
    );
    final here = await simulator().run().last;
    final there = await simulator().run(player: player).last;
    expect(there.matchup(0, 1).toJson(), here.matchup(0, 1).toJson());
    expect(there.matchup(1, 0).toJson(), here.matchup(1, 0).toJson());
  });

  test('others play for a worker that breaks or never starts', () async {
    final good = _Worker(catalog);
    final broken = _Worker(catalog, breaksAfter: 2);
    final player = pool([
      _Worker(catalog, starting: Future.error(StateError('no'))),
      broken,
      good,
    ]);
    expect(byIndex(await player.play(pairs).toList()), expected);
    expect(broken.isClosed, isTrue);
    expect(good.played, pairs.length - 2);
  });

  test('without any worker, this thread plays', () async {
    final player = pool([
      _Worker(catalog, starting: Future.error(StateError('no'))),
      _Worker(catalog, breaksAfter: 1),
    ]);
    expect(byIndex(await player.play(pairs).toList()), expected);
    expect(byIndex(await player.play(pairs).toList()), expected);
    expect(byIndex(await pool([]).play(pairs).toList()), expected);
  });

  test('many short pairs let others work, too', () async {
    var turns = 0;
    final timer = Timer.periodic(Duration.zero, (_) => turns++);
    final quick = [for (var i = 0; i < 25; i++) ...pairs];
    for (final player in [pool([]), LocalPairPlayer(catalog)]) {
      for (final batches in [
        [
          for (final pair in quick) [pair],
        ],
        [quick],
      ]) {
        turns = 0;
        final time = Stopwatch()..start();
        for (final batch in batches) {
          await player.play(batch).drain<void>();
        }
        expect(turns, greaterThan(time.elapsedMilliseconds ~/ 60));
      }
    }
    timer.cancel();
  });

  test('a match that fails ends its stream, and the workers go on', () async {
    final illegal = MatchPair(
      deck: DeckList(name: 'x', leaderId: red.leaderId, mainDeck: const []),
      opponent: blue,
      seed: 1,
    );
    for (final workers in [
      [_Worker(catalog)],
      <PairWorker>[],
    ]) {
      final player = pool(workers);
      await expectLater(
        player.play([illegal, ...pairs]).toList(),
        throwsArgumentError,
      );
      expect(byIndex(await player.play(pairs).toList()), expected);
    }
  });

  test('closing ends what is being played', () async {
    final starting = _Worker(catalog, starting: Completer<void>().future);
    final worker = _Worker(catalog, delay: const Duration(hours: 1));
    for (final player in [
      pool([worker, starting]),
      pool([]),
      LocalPairPlayer(catalog),
    ]) {
      final run = expectLater(
        MetaSimulator(
          catalog: catalog,
          decks: [
            MetaDeck(deck: red),
            MetaDeck(deck: blue),
          ],
        ).run(player: player),
        emitsThrough(emitsError(isA<PairPlayerClosed>())),
      );
      await Future<void>.delayed(const Duration(milliseconds: 30));
      player.close();
      await run;
      await expectLater(
        player.play(pairs).toList(),
        throwsA(isA<PairPlayerClosed>()),
      );
    }
    expect(worker.isClosed, isTrue);
    expect(starting.isClosed, isTrue, reason: 'nobody else would end it');
  });

  test('who stops listening frees the workers', () async {
    final worker = _Worker(catalog);
    final player = pool([worker]);
    await player.play(pairs).first;
    final before = worker.played;
    expect(byIndex(await player.play(pairs).toList()), expected);
    expect(worker.played - before, lessThanOrEqualTo(pairs.length + 1));
  });
}

class _Worker implements PairWorker {
  _Worker(
    this._catalog, {
    this.delay = Duration.zero,
    this.breaksAfter,
    this.starting,
  });

  final CardCatalog _catalog;
  final Duration delay;
  final int? breaksAfter;
  final Future<void>? starting;
  int played = 0;
  int mostAtOnce = 0;
  int _now = 0;
  bool isClosed = false;

  @override
  Future<void> start() async => await starting;

  @override
  Future<MatchupRecord> play(MatchPair pair) async {
    if (played == breaksAfter) {
      throw const PairWorkerLost('broken');
    }
    _now++;
    mostAtOnce = mostAtOnce < _now ? _now : mostAtOnce;
    try {
      await Future<void>.delayed(delay);
      final record = pair.play(_catalog);
      played++;
      return record;
    } finally {
      _now--;
    }
  }

  @override
  void close() => isClosed = true;
}
