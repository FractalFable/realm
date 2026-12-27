import 'dart:async';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_meta/corsair_meta.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final catalog = buildDefaultCorsairCatalog();
  final red = (id: 'red', deck: buildStarterDeck(.red));
  final blue = (id: 'blue', deck: buildStarterDeck(.blue));

  /// The cards with the least power that fit one Leader, which are easy to
  /// improve.
  final leader = catalog.require('EX02-001');
  final cards = [
    for (final card in catalog.manifest.cards)
      if (card.type != .leader && card.colors.every(leader.colors.contains))
        card,
  ]..sort((a, b) => (a.power ?? 0).compareTo(b.power ?? 0));
  final tides = (
    id: 'tides',
    deck: DeckList(
      name: 'Tides',
      leaderId: leader.id,
      mainDeck: [
        for (final (i, card) in cards.take(13).indexed)
          DeckEntry(cardId: card.id, count: i == 12 ? 2 : 4),
      ],
    ),
  );

  const tiny = ImproverEffort(
    rounds: 4,
    swapsPerRound: 6,
    pairsPerSwap: 20,
    finalPairs: 60,
  );

  late List<DeckList> saved;
  late String? problem;

  MetaCubit build({ImproverEffort effort = tiny}) {
    saved = [];
    problem = null;
    final cubit = MetaCubit(
      catalog: catalog,
      saveDeck: (deck) async {
        saved.add(deck);
        return problem;
      },
      newSeed: () => 7,
      effortOf: (_) => effort,
    );
    addTearDown(cubit.close);
    return cubit..setDecks([red, blue, tides]);
  }

  test('offers legal decks, and keeps what was chosen about them', () {
    final cubit = build()
      ..setIncluded('blue', isIncluded: false)
      ..setWeight('red', 9);
    final illegal = DeckList(
      name: 'x',
      leaderId: 'EX01-001',
      mainDeck: const [],
    );
    final green = (id: 'green', deck: buildStarterDeck(.green));
    cubit.setDecks([blue, red, (id: 'bad', deck: illegal), green]);
    expect([for (final d in cubit.state.decks) d.id], ['blue', 'red', 'green']);
    final [blueNow, redNow, greenNow] = cubit.state.decks;
    expect(blueNow.isIncluded, isFalse);
    expect(redNow.weight, MetaCandidate.maxWeight);
    expect(greenNow.isIncluded, isFalse, reason: 'came later');
    expect(cubit.state.canRun, isFalse, reason: 'only one deck is left');
  });

  test('only so many decks take part from the start', () {
    final cubit = MetaCubit(catalog: catalog, saveDeck: (_) async => null)
      ..setDecks([for (var i = 0; i < 12; i++) (id: '$i', deck: red.deck)]);
    addTearDown(cubit.close);
    expect(cubit.state.decks.length, 12);
    expect(cubit.state.included.length, MetaCubit.maxPreselected);
  });

  test('simulates with the chosen decks and reports on the way', () async {
    final cubit = build()
      ..setGamesPerMatchup(50)
      ..setIncluded('tides', isIncluded: false)
      ..setWeight('red', 3);
    final states = <MetaState>[];
    final news = cubit.stream.listen(states.add);
    final run = cubit.simulate();
    expect(cubit.state.isRunning, isTrue);

    // Nothing that would mix up the run is possible now.
    cubit
      ..setIncluded('red', isIncluded: false)
      ..setGamesPerMatchup(1000)
      ..setEffort(.thorough);
    await cubit.simulate();
    await cubit.improveAll();
    expect(cubit.state.included.length, 2);
    expect(cubit.state.gamesPerMatchup, 50);

    await run;
    await news.cancel();
    final report = cubit.state.report!;
    expect(cubit.state.job, isA<MetaIdle>());
    expect(report.gamesPlayed, 50);
    expect(report.decks.first.weight, 3);
    expect(states.where((s) => s.job is MetaSimulating).length, lessThan(20));
  });

  test('strong players plan their turns', () async {
    Future<MetaReport> play(MetaPlayers players) async {
      final cubit = build()
        ..setGamesPerMatchup(50)
        ..setIncluded('tides', isIncluded: false)
        ..setPlayers(players);
      final run = cubit.simulate();
      cubit.setPlayers(.quick);
      expect(cubit.state.players, players, reason: 'it is running');
      await run;
      final report = cubit.state.report!;
      cubit.reset();
      expect(cubit.state.players, players);
      return report;
    }

    final quick = await play(.quick);
    final strong = await play(.strong);
    expect(strong.gamesPlayed, 50);
    expect(
      strong.matchup(0, 1).totalTurns,
      isNot(quick.matchup(0, 1).totalTurns),
    );
  });

  test('stopping keeps the matchups so far, and a new run is not mixed '
      'with the old one', () async {
    final cubit = build()..setGamesPerMatchup(1000);
    final first = cubit.simulate();
    await cubit.stream.firstWhere((s) => s.report != null);
    cubit.stop();
    expect(cubit.state.isRunning, isFalse);
    final partial = cubit.state.report!.gamesPlayed;
    expect(partial, inExclusiveRange(0, 3000));

    cubit.setGamesPerMatchup(50);
    await Future.wait([first, cubit.simulate()]);
    expect(cubit.state.report!.gamesPlayed, 150);
  });

  test('every run has its own player, which ends with it', () async {
    final players = <_Player>[];
    final cubit =
        MetaCubit(
            catalog: catalog,
            saveDeck: (_) async => null,
            effortOf: (_) => tiny,
            openPlayer: (catalog) {
              players.add(_Player(catalog));
              return players.last;
            },
          )
          ..setDecks([red, blue])
          ..setGamesPerMatchup(50);
    await cubit.simulate();
    expect(players.single.isClosed, isTrue, reason: 'the run is over');

    for (final end in <FutureOr<void> Function()>[
      cubit.stop,
      cubit.reset,
      cubit.close,
    ]) {
      cubit.setDecks([red, blue]);
      final run = cubit.improve('red');
      await Future<void>.delayed(Duration.zero);
      expect(players.last.isClosed, isFalse);
      await end();
      expect(players.last.isClosed, isTrue);
      await run;
    }
    expect(players.length, 4);
  });

  test('closing in the middle of a run is quiet', () async {
    final cubit = build();
    final run = cubit.simulate();
    await Future<void>.delayed(Duration.zero);
    await cubit.close();
    await run;
  });

  test('improves one deck, saves it once, and simulates with it', () async {
    final cubit = build();
    await cubit.improve('tides');
    final found = cubit.state.improvements.single;
    expect(found.id, 'tides');
    expect(found.isBetter, isTrue);
    expect(found.after.name, 'Tides (improved)');
    expect(found.winRateAfter, greaterThan(found.winRateBefore));
    expect(validateDeck(found.after, catalog), isEmpty);
    expect(cubit.state.decks.last.deck, same(tides.deck));

    problem = 'no connection';
    await cubit.save(found);
    expect(cubit.state.improvements.single.saving, ImprovementSaving.failed);
    problem = null;
    await Future.wait([cubit.save(found), cubit.save(found)]);
    await cubit.save(found);
    expect(cubit.state.improvements.single.saving, ImprovementSaving.done);
    expect(saved.length, 2, reason: 'one failed, one saved');

    cubit.setGamesPerMatchup(50);
    await cubit.simulate(improved: true);
    expect(
      [for (final d in cubit.state.report!.decks) d.deck.name],
      [red.deck.name, blue.deck.name, found.after.name],
    );
    await cubit.simulate();
    expect(cubit.state.report!.decks.last.deck, same(tides.deck));
  });

  test('improves all chosen decks in turn', () async {
    final cubit = build(
      effort: const ImproverEffort(
        rounds: 1,
        swapsPerRound: 2,
        pairsPerSwap: 4,
        finalPairs: 4,
      ),
    )..setIncluded('blue', isIncluded: false);
    await cubit.improveAll();
    expect([for (final i in cubit.state.improvements) i.id], ['red', 'tides']);
    // A second search replaces the result of the first.
    await cubit.improve('red');
    expect([for (final i in cubit.state.improvements) i.id], ['tides', 'red']);

    // Stopping early loses nothing that was found before.
    final again = cubit.improveAll();
    cubit.stop();
    await again;
    expect(cubit.state.improvements.length, 2);

    // A result says nothing about a deck that has changed or is gone.
    cubit.setDecks([(id: 'red', deck: blue.deck), blue]);
    expect(cubit.state.improvements, isEmpty);
    expect(cubit.state.hasBetterDecks, isFalse);
  });

  test('nothing of one account reaches the next', () async {
    final cubit = build()..setGamesPerMatchup(50);
    await cubit.simulate();
    final run = cubit.improve('red');
    cubit
      ..reset()
      ..setDecks([(id: 'account-1', deck: red.deck), blue]);
    await run;
    expect(cubit.state.isRunning, isFalse);
    expect(cubit.state.report, isNull);
    expect(cubit.state.improvements, isEmpty);
    expect(cubit.state.included.length, 2, reason: 'chosen from the start');
    expect(cubit.state.gamesPerMatchup, 50);
  });

  test('long names stay short enough for the server', () async {
    final long = DeckList(
      name: '😀' * 40,
      leaderId: tides.deck.leaderId,
      mainDeck: tides.deck.mainDeck,
    );
    final cubit = build()..setDecks([red, blue, (id: 'tides', deck: long)]);
    await cubit.improve('tides');
    final improved = cubit.state.improvements.single.after.name;
    expect(improved, '${'😀' * 34} (improved)');
    expect(improved.length, lessThanOrEqualTo(80));
  });

  test('a save that throws can be tried again', () async {
    final cubit = _Quiet(
      catalog: catalog,
      saveDeck: (_) async => throw StateError('broken'),
      newSeed: () => 7,
      effortOf: (_) => tiny,
    );
    addTearDown(cubit.close);
    cubit.setDecks([red, blue, tides]);
    await cubit.improve('tides');
    await cubit.save(cubit.state.improvements.single);
    expect(cubit.state.improvements.single.saving, ImprovementSaving.failed);
  });

  test('a failure ends the run and says so', () async {
    final cubit = _Quiet(
      catalog: catalog,
      saveDeck: (_) async => null,
      newSeed: () => throw StateError('broken'),
    );
    addTearDown(cubit.close);
    cubit.setDecks([red, blue]);
    await cubit.simulate();
    expect(cubit.state.hasFailed, isTrue);
    expect(cubit.state.isRunning, isFalse);
  });
}

class _Player extends LocalPairPlayer {
  _Player(super._catalog);

  bool isClosed = false;

  @override
  void close() {
    isClosed = true;
    super.close();
  }
}

class _Quiet extends MetaCubit {
  _Quiet({
    required super.catalog,
    required super.saveDeck,
    super.newSeed,
    super.effortOf,
  });

  @override
  // The base class would let the test fail.
  // ignore: must_call_super
  void onError(Object error, StackTrace stackTrace) {}
}
