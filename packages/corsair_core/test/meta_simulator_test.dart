import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_core/testing.dart';
import 'package:test/test.dart';

void main() {
  final catalog = buildDefaultCorsairCatalog();
  final blue = buildStarterDeck(.blue);
  final green = buildStarterDeck(.green);
  final red = buildStarterDeck(.red);

  test('a match is the same every time, and other seeds give others', () {
    SimulatedMatch play(int seed) =>
        simulateMatch(catalog, first: blue, second: red, seed: seed);
    expect(play(5).turns, play(5).turns);
    expect(play(5).winner, play(5).winner);
    final turns = {
      for (var i = 0; i < 12; i++) play(simulationSeed(1, i)).turns,
    };
    expect(turns.length, greaterThan(2));
  });

  test('everybody gets each move of a match from a server', () {
    final other = CardCatalog.fromManifest(lanternPack());
    final states = <GameState>[];
    simulateMatch(
      catalog,
      first: blue,
      second: red,
      seed: 5,
      onState: states.add,
    );
    expect(states.last.isGameOver, isTrue);
    expect(states.last.log, isNotEmpty);
    for (final state in states) {
      expect(sendingProblem(state, catalog), isNull);
    }
    expect(
      sendingProblem(states.first, other),
      allOf(contains('do not exist'), contains(blue.leaderId)),
    );
  });

  test('an illegal deck is refused', () {
    final short = DeckList(name: 'Short', leaderId: red.leaderId, mainDeck: []);
    expect(
      () => simulateMatch(catalog, first: short, second: red, seed: 1),
      throwsArgumentError,
    );
    MetaSimulator meta(List<MetaDeck> decks, {int games = 2}) =>
        MetaSimulator(catalog: catalog, decks: decks, gamesPerMatchup: games);
    expect(
      () => meta([MetaDeck(deck: short), MetaDeck(deck: red)]),
      throwsArgumentError,
    );
    expect(() => meta([MetaDeck(deck: red)]), throwsArgumentError);
    expect(
      () => meta([MetaDeck(deck: red), MetaDeck(deck: blue)], games: 3),
      throwsArgumentError,
    );
    expect(
      () => meta([
        MetaDeck(deck: red, weight: 0),
        MetaDeck(deck: blue, weight: 0),
      ]),
      throwsArgumentError,
    );
    expect(
      () => meta([MetaDeck(deck: red, weight: -1), MetaDeck(deck: blue)]),
      throwsArgumentError,
    );
  });

  test('a format limits the decks', () {
    expect(
      () => MetaSimulator(
        catalog: catalog,
        decks: [
          MetaDeck(deck: red),
          MetaDeck(deck: buildEx02StarterDeck()),
        ],
        format: catalog.formatById('ex02-only', now: DateTime.utc(2027)),
      ),
      throwsArgumentError,
    );
  });

  test('seeds are the same in JavaScript, and never repeat nearby', () {
    // Also what Node prints for the compiled function.
    expect(simulationSeed(1, 0), 229898442);
    expect(simulationSeed(0xFFFFFFFF, 123456), 1753402994);
    expect({for (var i = 0; i < 5000; i++) simulationSeed(9, i)}.length, 5000);
  });

  test('records count both turn orders and mirror exactly', () {
    const first = SimulatedMatch(winner: .p1, turns: 8);
    const second = SimulatedMatch(winner: .p2, turns: 10);
    const stopped = SimulatedMatch(winner: null, turns: 90);
    final record = const MatchupRecord()
        .add(first, wentFirst: true)
        .add(second, wentFirst: true)
        .add(second, wentFirst: false)
        .add(stopped, wentFirst: false);
    expect(record.winsGoingFirst, 1);
    expect(record.lossesGoingFirst, 1);
    expect(record.winsGoingSecond, 1);
    expect(record.lossesGoingSecond, 0);
    expect(record.games, 4);
    expect(record.winRate, 2.5 / 4);
    expect(record.averageTurns, 118 / 4);
    final other = record.reversed;
    expect(other.wins, record.losses);
    expect(other.lossesGoingSecond, record.winsGoingFirst);
    expect(other.lossesGoingFirst, record.winsGoingSecond);
    expect(other.winRate + record.winRate, 1);
  });

  test('turn orders count apart, without the same deck', () {
    const record = MatchupRecord(
      winsGoingFirst: 8,
      lossesGoingFirst: 2,
      winsGoingSecond: 6,
      lossesGoingSecond: 4,
      unfinished: 2,
    );
    const stopped = MatchupRecord(unfinished: 2);
    expect(record.winRateGoingFirst, 0.8);
    expect(record.winRateGoingSecond, 0.6);
    expect(record.reversed.winRateGoingFirst, closeTo(0.4, 1e-9));
    expect(stopped.winRateGoingFirst, isNull);

    final report = MetaReport(
      decks: [
        MetaDeck(deck: red),
        MetaDeck(deck: blue, weight: 3),
        MetaDeck(deck: green),
      ],
      records: [
        [const MatchupRecord(), record, record.reversed],
        [record.reversed, const MatchupRecord(), stopped],
        [record, stopped, const MatchupRecord()],
      ],
      gamesPerMatchup: 22,
    );
    // Blue counts three times, and a matchup without a winner not at all.
    expect(report.winRateGoingFirst(0), closeTo((3 * 0.8 + 0.4) / 4, 1e-9));
    expect(report.winRateGoingSecond(0), closeTo((3 * 0.6 + 0.2) / 4, 1e-9));
    expect(report.winRateGoingFirst(1), closeTo(0.4, 1e-9));
    // 8 of 10 and 4 of 10, twice.
    expect(report.firstTurnWinRate, closeTo(0.6, 1e-9));

    final empty = MetaReport(
      decks: [
        MetaDeck(deck: red),
        MetaDeck(deck: blue),
      ],
      records: List.filled(2, List.filled(2, const MatchupRecord())),
      gamesPerMatchup: 2,
    );
    expect(empty.winRateGoingFirst(0), isNull);
    expect(empty.firstTurnWinRate, isNull);
  });

  test('the range narrows with more matches and stays between 0 and 1', () {
    const few = MatchupRecord(winsGoingFirst: 6, lossesGoingFirst: 4);
    const many = MatchupRecord(winsGoingFirst: 600, lossesGoingFirst: 400);
    // Published Wilson interval for 6 of 10.
    expect(few.winRateRange.low, closeTo(0.313, 0.001));
    expect(few.winRateRange.high, closeTo(0.832, 0.001));
    expect(many.winRateRange.low, greaterThan(few.winRateRange.low));
    const all = MatchupRecord(winsGoingFirst: 10);
    expect(all.winRateRange.high, lessThanOrEqualTo(1));
    expect(all.winRateRange.low, lessThan(1));
    expect(const MatchupRecord().winRateRange, (low: 0, high: 1));
  });

  test('every pair plays, and the ranking follows the weights', () async {
    final simulator = MetaSimulator(
      catalog: catalog,
      decks: [
        MetaDeck(deck: green),
        MetaDeck(deck: blue),
        MetaDeck(deck: red),
      ],
      gamesPerMatchup: 20,
    );
    final reports = await simulator.run().toList();
    expect(reports.length, 30);
    expect(reports.first.gamesPlayed, 2);
    final report = reports.last;
    expect(report.gamesPlayed, 60);
    expect(report.totalGames, 60);
    for (var i = 0; i < 3; i++) {
      for (var j = 0; j < 3; j++) {
        final record = report.matchup(i, j);
        expect(record.games, i == j ? 0 : 20);
        expect(record.winRate + report.matchup(j, i).winRate, closeTo(1, 1e-9));
        expect(
          record.winsGoingFirst + record.lossesGoingFirst,
          i == j ? 0 : 10,
        );
      }
    }
    // Hundreds of matches show that blue beats green nine times in ten.
    expect(report.ranking.first, 1);
    expect(report.ranking.last, 0);

    MetaReport weighted(int greenShare) => MetaReport(
      decks: [
        MetaDeck(deck: green, weight: greenShare),
        MetaDeck(deck: blue),
        MetaDeck(deck: red, weight: 0),
      ],
      records: [
        for (var i = 0; i < 3; i++)
          [for (var j = 0; j < 3; j++) report.matchup(i, j)],
      ],
      gamesPerMatchup: 20,
    );
    expect(weighted(9).winRate(1), greaterThan(weighted(1).winRate(1)));
    expect(
      weighted(1).winRate(1),
      closeTo((report.matchup(1, 0).winRate + 0.5) / 2, 1e-9),
    );
  });
}
