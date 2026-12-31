// realm-allow-unused-file: the server's side of tournaments comes in the next PR.
import 'dart:math';

import '../game_state.dart';
import 'swiss.dart';
import 'tournament.dart';

/// How a [Tournament] goes on, as at a real one: Swiss rounds of one game, then
/// a bracket in which two of three games win.
///
/// Each step returns the next tournament. One that is not possible returns the
/// same.
abstract final class TournamentRules {
  /// The fewest players that can start one.
  static const minPlayers = 2;

  /// The most players that can sign up.
  static const maxPlayers = 64;

  /// How many players a bracket can have, apart from none.
  static const bracketSizes = [2, 4, 8, 16];

  /// How long players may take to get ready for a game before they lose it.
  static const timeToGetReady = Duration(minutes: 5);

  /// How long a game may take before the last turns begin.
  static const gameTime = Duration(minutes: 35);

  /// How many turns follow the one in which [gameTime] ends.
  static const lastTurns = 3;

  /// How long those may take together.
  static const lastTurnsTime = Duration(minutes: 5);

  /// Whoever does not come to so many games in a row is out.
  static const gamesToMiss = 2;

  /// How many Swiss rounds so many [players] play.
  static int swissRoundsFor(int players) {
    if (players <= 2) {
      return 1;
    }
    var rounds = 3;
    while (1 << rounds < players) {
      rounds++;
    }
    return rounds;
  }

  /// How many of so many [players] play the bracket, unless the host chooses.
  static int bracketSizeFor(int players) => switch (players) {
    <= 8 => 0,
    <= 16 => 2,
    <= 32 => 4,
    _ => 8,
  };

  /// The bracket for so many [players], if the host has [chosen] its size.
  static int fittingBracket(int players, int? chosen) {
    final size = chosen ?? bracketSizeFor(players);
    return _powerUpTo(min(size, players));
  }

  static int _powerUpTo(int count) {
    var power = 1;
    while (power * 2 <= count) {
      power *= 2;
    }
    return power < 2 ? 0 : power;
  }

  /// How many games win a pairing in [round].
  static int winsNeeded(TournamentRound round) => round.isBracket ? 2 : 1;

  /// Begins a tournament of the players with these numbers.
  static Tournament start(
    List<int> players, {
    required Random random,
    required DateTime now,
    int? bracketSize,
  }) => advance(
    Tournament(
      players: [
        for (final number in players)
          TournamentPlayer(number: number, lot: random.nextInt(1 << 31)),
      ],
      swissRounds: swissRoundsFor(players.length),
      bracketSize: fittingBracket(players.length, bracketSize),
    ),
    random: random,
    now: now,
  );

  /// Says that [player] is ready for [game] of their pairing in the round with
  /// the index [round], or not after all.
  static Tournament setReady(
    Tournament tournament,
    int player, {
    required int round,
    required int game,
    required DateTime now,
    bool isReady = true,
  }) {
    final pairing = tournament.pairingOf(player);
    if (pairing == null ||
        pairing.isOver ||
        pairing.matchId != null ||
        round != tournament.rounds.length - 1 ||
        game != pairing.game ||
        pairing.ready.contains(player) == isReady ||
        isReady && _isLate(pairing, now)) {
      return tournament;
    }
    final next = _withPairing(
      tournament,
      pairing,
      pairing.copyWith(
        ready: isReady
            ? {...pairing.ready, player}
            : pairing.ready.difference({player}),
      ),
    );
    return isReady
        ? _withPlayer(next, next.player(player).copyWith(missed: 0))
        : next;
  }

  static bool _isLate(TournamentPairing pairing, DateTime now) =>
      switch (pairing.since) {
        final since? => now.difference(since) >= timeToGetReady,
        null => false,
      };

  /// Says that the game of [pairing], for which both are ready, is played as the
  /// match with [matchId].
  static Tournament startGame(
    Tournament tournament,
    TournamentPairing pairing,
    String matchId,
  ) {
    // It may be from before something else happened.
    final current = tournament.pairingOf(pairing.first);
    return current == null ||
            current.isOver ||
            current.matchId != null ||
            current.second != pairing.second ||
            current.game != pairing.game ||
            current.ready.length < 2
        ? tournament
        : _withPairing(tournament, current, current.copyWith(matchId: matchId));
  }

  /// Who of [pairing] says whether they go first in the next game: in the
  /// bracket, the higher seed, then whoever lost the last game. `null` leaves it
  /// to chance.
  static int? turnOrderChooser(
    Tournament tournament,
    TournamentPairing pairing,
  ) {
    final isBracket = tournament.rounds.last.isBracket;
    return isBracket && pairing.firstWins + pairing.secondWins == 0
        ? pairing.first
        : pairing.lastLoser;
  }

  /// Counts the game that [winner] won in the match with [matchId]. Without a
  /// winner, it is played again.
  static Tournament finishGame(
    Tournament tournament,
    String matchId, {
    required int? winner,
    required DateTime now,
  }) {
    final round = tournament.rounds.lastOrNull;
    final pairing = round?.pairings
        .where((pairing) => pairing.matchId == matchId)
        .firstOrNull;
    if (round == null ||
        pairing == null ||
        pairing.isOver ||
        winner != null && !pairing.has(winner)) {
      return tournament;
    }
    return _withPairing(
      tournament,
      pairing,
      winner == null
          ? pairing.nextGame(now, lastLoser: pairing.lastLoser)
          : _afterGame(
              round,
              pairing,
              winner,
              now,
              loser: pairing.opponentOf(winner),
            ),
    );
  }

  static TournamentPairing _afterGame(
    TournamentRound round,
    TournamentPairing pairing,
    int winner,
    DateTime now, {
    int? loser,
  }) {
    final counted = pairing.wonBy(winner);
    return counted.winsOf(winner) >= winsNeeded(round)
        ? counted.over(winner)
        : counted.nextGame(now, lastLoser: loser);
  }

  /// Takes [player] out. Their opponent wins, and nobody is paired with them
  /// again.
  static Tournament drop(Tournament tournament, int player) {
    if (tournament.isOver ||
        !tournament.players.any(
          (entry) => entry.number == player && !entry.isOut,
        )) {
      return tournament;
    }
    final next = _withPlayer(
      tournament,
      tournament.player(player).copyWith(isOut: true),
    );
    final pairing = next.pairingOf(player);
    return pairing == null || pairing.isOver
        ? next
        : _withPairing(next, pairing, pairing.over(pairing.opponentOf(player)));
  }

  /// Counts the games for which somebody did not get ready in time.
  static Tournament passTime(Tournament tournament, DateTime now) {
    final round = tournament.rounds.lastOrNull;
    if (tournament.isOver || round == null) {
      return tournament;
    }
    var next = tournament;
    for (final pairing in round.pairings) {
      final TournamentPairing(:first, :second, :ready) = pairing;
      if (pairing.isOver ||
          second == null ||
          pairing.matchId != null ||
          ready.length == 2 ||
          !_isLate(pairing, now)) {
        continue;
      }
      for (final number in [first, second]) {
        if (!ready.contains(number)) {
          final player = next.player(number);
          final missed = player.missed + 1;
          next = _withPlayer(
            next,
            player.copyWith(
              missed: missed,
              isOut: player.isOut || missed >= gamesToMiss,
            ),
          );
        }
      }
      final isOut = {
        for (final number in [first, second])
          if (next.player(number).isOut) number,
      };
      next = _withPairing(next, pairing, switch (ready.firstOrNull) {
        // Nobody else comes any more.
        final winner? when isOut.isNotEmpty => pairing.over(winner),
        // Whoever waits stays ready.
        final winner? => switch (_afterGame(round, pairing, winner, now)) {
          final after when after.isOver => after,
          final after => after.copyWith(ready: {winner}),
        },
        null when !round.isBracket => pairing.over(null),
        // Somebody has to go on in the bracket.
        null => pairing.over(
          isOut.contains(first) && !isOut.contains(second) ? second : first,
        ),
      });
    }
    return next;
  }

  /// Gives everybody who is not ready the whole time again from [now] on.
  static Tournament waitAnew(Tournament tournament, DateTime now) {
    var next = tournament;
    for (final pairing in [...?tournament.rounds.lastOrNull?.pairings]) {
      if (!pairing.isOver && pairing.matchId == null) {
        next = _withPairing(next, pairing, pairing.copyWith(since: now));
      }
    }
    return next;
  }

  /// Begins the next round if the current one is over, or ends the tournament.
  static Tournament advance(
    Tournament tournament, {
    required Random random,
    required DateTime now,
  }) {
    var next = tournament;
    // A round in which nobody can play is over at once.
    while (!next.isOver && (next.rounds.lastOrNull?.isOver ?? true)) {
      next = _nextRound(next, random, now);
    }
    return next;
  }

  static Tournament _nextRound(
    Tournament tournament,
    Random random,
    DateTime now,
  ) {
    final last = tournament.rounds.lastOrNull;
    if (last != null && last.isBracket) {
      final winners = [for (final pairing in last.pairings) pairing.winner!];
      return winners.length < 2
          ? tournament.copyWith(isOver: true)
          : _bracketRound(tournament, winners, now);
    }
    final active = tournament.players.where((player) => !player.isOut).length;
    if (active >= 2 && tournament.rounds.length < tournament.swissRounds) {
      return tournament.copyWith(
        rounds: [
          ...tournament.rounds,
          TournamentRound(
            isBracket: false,
            pairings: [
              for (final (first, second) in pairSwiss(tournament, random))
                TournamentPairing(
                  first: first,
                  second: second,
                  since: second == null ? null : now,
                  winner: second == null ? first : null,
                  isOver: second == null,
                ),
            ],
          ),
        ],
      );
    }
    final size = min(tournament.bracketSize, _powerUpTo(active));
    if (size < 2) {
      return tournament.copyWith(isOver: true);
    }
    final seeds = [
      for (final standing in standingsOf(tournament).take(size))
        standing.player,
    ];
    return _bracketRound(tournament.copyWith(seeds: seeds), [
      for (final place in _bracketOrder(size)) seeds[place],
    ], now);
  }

  /// The places of the seeds in a bracket of [size], so that the best two can
  /// only meet in the final.
  static List<int> _bracketOrder(int size) {
    var order = [0];
    while (order.length < size) {
      final last = order.length * 2 - 1;
      order = [
        for (final place in order) ...[place, last - place],
      ];
    }
    return order;
  }

  static Tournament _bracketRound(
    Tournament tournament,
    List<int> players,
    DateTime now,
  ) => tournament.copyWith(
    rounds: [
      ...tournament.rounds,
      TournamentRound(
        isBracket: true,
        pairings: [
          for (var i = 0; i < players.length; i += 2)
            _bracketPairing(tournament, players[i], players[i + 1], now),
        ],
      ),
    ],
  );

  static TournamentPairing _bracketPairing(
    Tournament tournament,
    int one,
    int other,
    DateTime now,
  ) {
    final seeds = tournament.seeds;
    final [first, second] = [one, other]
      ..sort((a, b) => seeds.indexOf(a).compareTo(seeds.indexOf(b)));
    final pairing = TournamentPairing(first: first, second: second, since: now);
    // Somebody can leave after they have won.
    return tournament.player(second).isOut
        ? pairing.over(first)
        : tournament.player(first).isOut
        ? pairing.over(second)
        : pairing;
  }

  /// [tournament] with [next] in the place of [pairing] in the current round.
  static Tournament _withPairing(
    Tournament tournament,
    TournamentPairing pairing,
    TournamentPairing next,
  ) {
    final [...before, round] = tournament.rounds;
    return tournament.copyWith(
      rounds: [
        ...before,
        TournamentRound(
          isBracket: round.isBracket,
          pairings: [
            for (final other in round.pairings)
              if (other.first == pairing.first) next else other,
          ],
        ),
      ],
    );
  }

  static Tournament _withPlayer(Tournament tournament, TournamentPlayer next) =>
      tournament.copyWith(
        players: [
          for (final player in tournament.players)
            if (player.number == next.number) next else player,
        ],
      );

  /// The numbers of all players, the best one first. After the bracket, whoever
  /// got further in it is higher.
  static List<int> ranking(Tournament tournament) {
    final standings = [
      for (final standing in standingsOf(tournament)) standing.player,
    ];
    if (tournament.seeds.isEmpty) {
      return standings;
    }
    final ranking = <int>[];
    void add(Iterable<int> players) {
      ranking.addAll(
        tournament.seeds.where(
          (seed) => players.contains(seed) && !ranking.contains(seed),
        ),
      );
    }

    for (final round in tournament.rounds.reversed) {
      if (round.isBracket) {
        // Whoever goes on in it is there already, or is above its losers.
        add([for (final pairing in round.pairings) ?pairing.winner]);
        add([
          for (final pairing in round.pairings) ...[
            pairing.first,
            ?pairing.second,
          ],
        ]);
      }
    }
    return [
      ...ranking,
      ...standings.where((player) => !ranking.contains(player)),
    ];
  }

  /// Who wins a game that did not end in time: whoever has more Life, then more
  /// cards in the deck, then more Characters. If all are equal, it is chance.
  static PlayerSeat winnerOnTime(GameState state) {
    final (p1, p2) = (state.p1, state.p2);
    for (final (one, other) in [
      (p1.life.length, p2.life.length),
      (p1.deck.length, p2.deck.length),
      (p1.characters.length, p2.characters.length),
    ]) {
      if (one != other) {
        return one > other ? .p1 : .p2;
      }
    }
    return state.rngState.isEven ? .p1 : .p2;
  }
}
