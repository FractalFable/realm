import 'dart:convert';
import 'dart:math';

import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

final _start = DateTime.utc(2026, 12, 31, 20);

/// Lets both players of each open game get ready, and [winnerOf] decide it.
Tournament playRound(
  Tournament tournament, {
  required int Function(TournamentPairing pairing) winnerOf,
  Random? random,
}) {
  var next = tournament;
  final index = next.rounds.length - 1;
  for (var i = 0; i < next.rounds[index].pairings.length; i++) {
    while (!next.rounds[index].pairings[i].isOver) {
      final pairing = next.rounds[index].pairings[i];
      for (final player in [pairing.first, pairing.second!]) {
        next = TournamentRules.setReady(
          next,
          player,
          round: index,
          game: pairing.game,
          now: _start,
        );
      }
      final ready = next.rounds[index].pairings[i];
      expect(ready.ready, hasLength(2));
      final id = 'r$index-t$i-g${ready.game}';
      next = TournamentRules.startGame(next, ready, id);
      next = TournamentRules.finishGame(
        next,
        id,
        winner: winnerOf(pairing),
        now: _start,
      );
    }
  }
  return TournamentRules.advance(
    next,
    random: random ?? Random(1),
    now: _start,
  );
}

/// The better player has the lower number.
int _better(TournamentPairing pairing) => min(pairing.first, pairing.second!);

Tournament _begin(int players, {int? bracket, int seed = 1}) =>
    TournamentRules.start(
      [for (var i = 1; i <= players; i++) i],
      random: Random(seed),
      now: _start,
      bracketSize: bracket,
    );

void main() {
  test('rounds and brackets are those of real tournaments', () {
    expect(TournamentRules.fittingBracket(8, 3), 2);
    expect(TournamentRules.fittingBracket(9, 7), 4);
    const expected = {
      2: (1, 0),
      3: (3, 0),
      4: (3, 0),
      8: (3, 0),
      9: (4, 2),
      16: (4, 2),
      17: (5, 4),
      32: (5, 4),
      33: (6, 8),
      64: (6, 8),
    };
    for (final MapEntry(key: players, value: (rounds, bracket))
        in expected.entries) {
      expect(TournamentRules.swissRoundsFor(players), rounds);
      expect(TournamentRules.bracketSizeFor(players), bracket);
    }
    expect(TournamentRules.fittingBracket(4, 8), 4);
    expect(TournamentRules.fittingBracket(3, 4), 2);
    expect(TournamentRules.fittingBracket(20, 0), 0);
  });

  test('four players all meet once, and the best one wins', () {
    var tournament = _begin(4);
    final met = <String>{};
    for (var round = 0; round < 3; round++) {
      expect(tournament.rounds, hasLength(round + 1));
      for (final pairing in tournament.rounds.last.pairings) {
        met.add(([pairing.first, pairing.second!]..sort()).join('-'));
      }
      tournament = playRound(tournament, winnerOf: _better);
    }
    expect(met, hasLength(6));
    expect(tournament.isOver, isTrue);
    expect(TournamentRules.ranking(tournament), [1, 2, 3, 4]);
    final first = standingsOf(tournament).first;
    expect((first.points, first.wins, first.losses), (9, 3, 0));
    // The others won 2, 1, and 0 of 3, and 0 counts as a third.
    expect(first.opponentsWinRate, closeTo((2 / 3 + 1 / 3 + 1 / 3) / 3, 1e-9));
  });

  test('a bye is a win that does not count in the win rates', () {
    var tournament = _begin(3);
    final byes = <int>[];
    while (!tournament.isOver) {
      final bye = tournament.rounds.last.pairings.last;
      expect((bye.isBye, bye.isOver, bye.winner), (true, true, bye.first));
      byes.add(bye.first);
      tournament = playRound(tournament, winnerOf: _better);
    }
    expect(byes.toSet(), hasLength(3));
    final [first, second, last] = standingsOf(tournament);
    expect((first.points, second.points, last.points), (9, 6, 3));
    // Player 2 won 1 of 2, player 3 none.
    expect(first.opponentsWinRate, closeTo((1 / 2 + 1 / 3) / 2, 1e-9));
  });

  test('the bracket keeps the best two apart, and two games win', () {
    var tournament = _begin(8, bracket: 8);
    for (var i = 0; i < 3; i++) {
      tournament = playRound(tournament, winnerOf: _better);
    }
    final seeds = tournament.seeds;
    expect(seeds, hasLength(8));
    final quarters = tournament.rounds.last;
    expect(quarters.isBracket, isTrue);
    expect(
      [
        for (final pairing in quarters.pairings)
          (pairing.first, pairing.second),
      ],
      [
        (seeds[0], seeds[7]),
        (seeds[3], seeds[4]),
        (seeds[1], seeds[6]),
        (seeds[2], seeds[5]),
      ],
    );
    int bySeed(TournamentPairing pairing) => pairing.first;
    tournament = playRound(tournament, winnerOf: bySeed);
    expect(quarters.pairings.first.firstWins, 0);
    expect(tournament.rounds[3].pairings.first.firstWins, 2);
    expect(
      [
        for (final pairing in tournament.rounds.last.pairings)
          (pairing.first, pairing.second),
      ],
      [(seeds[0], seeds[3]), (seeds[1], seeds[2])],
    );
    tournament = playRound(tournament, winnerOf: bySeed);
    // The lower seed wins the final.
    tournament = playRound(tournament, winnerOf: (pairing) => pairing.second!);
    expect(tournament.isOver, isTrue);
    expect(TournamentRules.ranking(tournament).take(4), [
      seeds[1],
      seeds[0],
      seeds[2],
      seeds[3],
    ]);
  });

  test('in the bracket, the higher seed chooses first, then the loser', () {
    var tournament = _begin(2, bracket: 2);
    expect(
      TournamentRules.turnOrderChooser(
        tournament,
        tournament.rounds.last.pairings.single,
      ),
      isNull,
    );
    tournament = playRound(tournament, winnerOf: _better);
    TournamentPairing pairing() => tournament.rounds.last.pairings.single;
    int? chooser() => TournamentRules.turnOrderChooser(tournament, pairing());
    expect(pairing().first, 1);
    expect(chooser(), 1);
    void readyBoth() {
      for (final player in [1, 2]) {
        tournament = TournamentRules.setReady(
          tournament,
          player,
          round: 1,
          game: pairing().game,
          now: _start,
        );
      }
    }

    readyBoth();
    tournament = TournamentRules.finishGame(
      TournamentRules.startGame(tournament, pairing(), 'final'),
      'final',
      winner: 1,
      now: _start,
    );
    expect(chooser(), 2);
    // The same result again changes nothing.
    expect(
      TournamentRules.finishGame(tournament, 'final', winner: 1, now: _start),
      same(tournament),
    );
    // A game without a winner is played again.
    readyBoth();
    tournament = TournamentRules.finishGame(
      TournamentRules.startGame(tournament, pairing(), 'again'),
      'again',
      winner: null,
      now: _start,
    );
    expect((pairing().firstWins, pairing().game, chooser()), (1, 3, 2));
  });

  group('whoever does not come', () {
    final late = _start.add(TournamentRules.timeToGetReady);

    test('loses in the Swiss rounds, and is out the second time', () {
      var tournament = _begin(4);
      final [pairing, empty] = tournament.rounds.last.pairings;
      tournament = TournamentRules.setReady(
        tournament,
        pairing.second!,
        round: 0,
        game: 1,
        now: _start,
      );
      expect(
        TournamentRules.passTime(
          tournament,
          late.subtract(const Duration(seconds: 1)),
        ),
        same(tournament),
      );
      tournament = TournamentRules.passTime(tournament, late);
      final [won, bothLost] = tournament.rounds.last.pairings;
      expect((won.isOver, won.winner), (true, pairing.second));
      expect((bothLost.isOver, bothLost.winner), (true, null));
      expect(tournament.player(pairing.first).missed, 1);

      tournament = TournamentRules.advance(
        tournament,
        random: Random(1),
        now: late,
      );
      tournament = TournamentRules.passTime(
        tournament,
        late.add(TournamentRules.timeToGetReady),
      );
      expect(tournament.player(empty.first).isOut, isTrue);
      // This one was there the first time.
      expect(tournament.player(pairing.second!).isOut, isFalse);
    });

    test('loses one game after another in the bracket', () {
      var tournament = playRound(_begin(2, bracket: 2), winnerOf: _better);
      tournament = TournamentRules.setReady(
        tournament,
        2,
        round: 1,
        game: 1,
        now: _start,
      );
      tournament = TournamentRules.passTime(tournament, late);
      expect(tournament.rounds.last.pairings.single.secondWins, 1);
      expect(tournament.rounds.last.pairings.single.ready, {2});
      tournament = TournamentRules.passTime(
        tournament,
        late.add(TournamentRules.timeToGetReady),
      );
      expect(tournament.rounds.last.pairings.single.winner, 2);
    });

    test('and nobody else either: the higher seed goes on', () {
      final tournament = TournamentRules.passTime(
        playRound(_begin(2, bracket: 2), winnerOf: _better),
        late,
      );
      expect(tournament.rounds.last.pairings.single.winner, 1);
    });
  });

  test('an old answer does not make anybody ready for a later game', () {
    var tournament = _begin(4);
    final player = tournament.rounds.last.pairings.first.first;
    expect(
      TournamentRules.setReady(
        tournament,
        player,
        round: 0,
        game: 2,
        now: _start,
      ),
      same(tournament),
    );
    tournament = playRound(tournament, winnerOf: _better);
    expect(
      TournamentRules.setReady(
        tournament,
        player,
        round: 0,
        game: 1,
        now: _start,
      ),
      same(tournament),
    );
  });

  test('a step that comes too late, twice, or for nobody does nothing', () {
    final tournament = _begin(2, bracket: 2);
    final pairing = tournament.rounds.single.pairings.single;
    Tournament ready(Tournament from, int player, {required DateTime now}) =>
        TournamentRules.setReady(from, player, round: 0, game: 1, now: now);
    final late = _start.add(TournamentRules.timeToGetReady);
    expect(ready(tournament, 1, now: late), same(tournament));
    expect(
      TournamentRules.startGame(tournament, pairing, 'm'),
      same(tournament),
    );
    final both = ready(ready(tournament, 1, now: _start), 2, now: _start);
    final begun = TournamentRules.startGame(both, pairing, 'm');
    expect(TournamentRules.startGame(begun, pairing, 'n'), same(begun));
    expect(
      TournamentRules.finishGame(begun, 'm', winner: 7, now: _start),
      same(begun),
    );
    expect(TournamentRules.drop(begun, 7), same(begun));
    final left = TournamentRules.drop(both, 1);
    expect(TournamentRules.startGame(left, pairing, 'm'), same(left));
    final empty = _begin(0);
    expect(empty.isOver, isTrue);
    expect(TournamentRules.waitAnew(empty, late), same(empty));
  });

  test('whoever is out by staying away loses the whole pairing', () {
    var tournament = _begin(2, bracket: 2);
    // Player 1 misses the Swiss round and the first game of the bracket.
    tournament = TournamentRules.setReady(
      tournament,
      2,
      round: 0,
      game: 1,
      now: _start,
    );
    final late = _start.add(TournamentRules.timeToGetReady);
    tournament = TournamentRules.advance(
      TournamentRules.passTime(tournament, late),
      random: Random(1),
      now: _start,
    );
    tournament = TournamentRules.setReady(
      tournament,
      2,
      round: 1,
      game: 1,
      now: _start,
    );
    tournament = TournamentRules.passTime(tournament, late);
    expect(tournament.player(1).isOut, isTrue);
    expect(tournament.rounds.last.pairings.single.winner, 2);
  });

  test('if somebody has to meet again, only as few as possible do', () {
    for (var seed = 0; seed < 200; seed++) {
      final random = Random(seed);
      var tournament = _begin(10, bracket: 0, seed: seed);
      while (tournament.rounds.length < 4) {
        tournament = playRound(
          tournament,
          random: random,
          winnerOf: (pairing) =>
              random.nextBool() ? pairing.first : pairing.second!,
        );
        if (tournament.rounds.length < 4) {
          tournament = TournamentRules.drop(
            tournament,
            tournament.players.firstWhere((player) => !player.isOut).number,
          );
        }
      }
      final met = <(int?, int?)>{
        for (final round in tournament.rounds.take(3))
          for (final TournamentPairing(:first, :second) in round.pairings) ...[
            (first, second),
            (second, first),
          ],
      };
      final last = tournament.rounds.last.pairings;
      final again = last
          .where((pairing) => met.contains((pairing.first, pairing.second)))
          .length;
      final players = [
        for (final pairing in last) ...[pairing.first, ?pairing.second],
      ];
      int fewest(List<int> rest) => rest.length < 2
          ? 0
          : [
              if (rest.length.isOdd) fewest(rest.sublist(1)),
              for (final other in rest.skip(1))
                (met.contains((rest.first, other)) ? 1 : 0) +
                    fewest([
                      for (final player in rest.skip(1))
                        if (player != other) player,
                    ]),
            ].reduce(min);
      expect(again, fewest(players), reason: 'seed $seed');
    }
  });

  test('whoever leaves loses, and the others go on without them', () {
    var tournament = _begin(5);
    final pairing = tournament.rounds.last.pairings.first;
    tournament = TournamentRules.drop(tournament, pairing.first);
    expect(tournament.rounds.last.pairings.first.winner, pairing.second);
    while (!tournament.isOver) {
      tournament = playRound(tournament, winnerOf: _better);
      if (!tournament.isOver) {
        expect(tournament.pairingOf(pairing.first), isNull);
      }
    }
    expect(TournamentRules.ranking(tournament).last, pairing.first);
  });

  test('a winner who leaves before the final gives it away', () {
    var tournament = _begin(4, bracket: 4);
    for (var i = 0; i < 3; i++) {
      tournament = playRound(tournament, winnerOf: _better);
    }
    final [one, other] = tournament.rounds.last.pairings;
    tournament = TournamentRules.finishGame(
      TournamentRules.startGame(tournament, one, 'a'),
      'a',
      winner: one.first,
      now: _start,
    );
    tournament = TournamentRules.drop(tournament, one.second!);
    tournament = TournamentRules.drop(tournament, one.first);
    tournament = TournamentRules.drop(tournament, other.first);
    tournament = TournamentRules.advance(
      tournament,
      random: Random(1),
      now: _start,
    );
    expect(tournament.isOver, isTrue);
    expect(TournamentRules.ranking(tournament).first, other.second);
  });

  test('any tournament comes to its end', () {
    for (var seed = 0; seed < 300; seed++) {
      final random = Random(seed);
      final players = 2 + random.nextInt(seed.isEven ? 11 : 63);
      final bracket = [null, 0, 2, 4, 8, 16][random.nextInt(6)];
      final reason = 'seed $seed, $players players, bracket $bracket';
      var tournament = _begin(players, bracket: bracket, seed: seed);
      var rounds = 0;
      while (!tournament.isOver) {
        expect(++rounds, lessThan(12), reason: reason);
        final round = tournament.rounds.last;
        final seen = <int>{};
        for (final pairing in round.pairings) {
          expect(seen.add(pairing.first), isTrue, reason: reason);
          if (pairing.second case final second?) {
            expect(seen.add(second), isTrue, reason: reason);
          }
        }
        if (!round.isBracket) {
          expect(seen, {
            for (final player in tournament.players)
              if (!player.isOut) player.number,
          }, reason: reason);
        }
        // It can be kept and read again at any time.
        final json = jsonEncode(tournament.toJson());
        tournament = Tournament.fromJson(
          jsonDecode(json) as Map<String, Object?>,
        );
        expect(jsonEncode(tournament.toJson()), json);
        if (random.nextInt(4) == 0) {
          tournament = TournamentRules.drop(
            tournament,
            1 + random.nextInt(players),
          );
        }
        if (random.nextInt(3) == 0) {
          // Some stay away.
          for (final player in tournament.players) {
            if (tournament.pairingOf(player.number) case final pairing?
                when random.nextBool()) {
              tournament = TournamentRules.setReady(
                tournament,
                player.number,
                round: tournament.rounds.length - 1,
                game: pairing.game,
                now: _start,
              );
            }
          }
          tournament = TournamentRules.passTime(
            tournament,
            _start.add(TournamentRules.timeToGetReady),
          );
          for (final pairing in tournament.rounds.last.pairings) {
            if (!pairing.isOver) {
              expect(
                [
                  pairing.first,
                  pairing.second!,
                ].any((player) => tournament.player(player).isOut),
                isFalse,
                reason: reason,
              );
            }
          }
        }
        tournament = playRound(
          tournament,
          random: random,
          winnerOf: (pairing) =>
              random.nextBool() ? pairing.first : pairing.second!,
        );
      }
      final ranking = TournamentRules.ranking(tournament);
      expect(ranking.toSet(), hasLength(players), reason: reason);
      expect(ranking, hasLength(players), reason: reason);
      if (tournament.rounds.last.isBracket) {
        expect(
          ranking.first,
          tournament.rounds.last.pairings.single.winner,
          reason: reason,
        );
      }
    }
  });

  test('without anybody leaving, nobody meets twice', () {
    for (var seed = 0; seed < 200; seed++) {
      final random = Random(seed);
      final players = 4 + seed % 61;
      var tournament = _begin(players, bracket: 0, seed: seed);
      while (!tournament.isOver) {
        tournament = playRound(
          tournament,
          random: random,
          winnerOf: (pairing) =>
              random.nextBool() ? pairing.first : pairing.second!,
        );
      }
      final met = <String>{};
      for (final round in tournament.rounds) {
        for (final TournamentPairing(:first, :second) in round.pairings) {
          final names = second == null
              ? 'bye $first'
              : ([first, second]..sort()).join('-');
          expect(met.add(names), isTrue, reason: 'seed $seed: $names');
        }
      }
    }
  });

  test('a game that takes too long goes to whoever has more Life', () {
    final deck = buildStarterDeck(.red);
    final state = switch (GameEngine(buildDefaultCorsairCatalog())
        .createMatch(matchId: 'm', p1Deck: deck, p2Deck: deck, seed: 5)) {
      EngineOk(:final value) => value,
      EngineErr(:final error) => throw StateError(error.message),
    };
    final card = state.p1.deck.first;
    expect(
      TournamentRules.winnerOnTime(
        state.copyWith(
          p1: state.p1.copyWith(life: [card]),
          p2: state.p2.copyWith(life: [card, card]),
        ),
      ),
      PlayerSeat.p2,
    );
    expect(
      TournamentRules.winnerOnTime(
        state.copyWith(
          p1: state.p1.copyWith(life: [], deck: [card, card]),
          p2: state.p2.copyWith(life: [], deck: [card]),
        ),
      ),
      PlayerSeat.p1,
    );
  });
}
