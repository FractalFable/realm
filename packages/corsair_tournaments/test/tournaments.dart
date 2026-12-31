import 'dart:math';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';

/// When the server answers in the tests.
final serverTime = DateTime.utc(2026, 5, 1, 20);

const names = [
  'Anna',
  'Bertram of the Seven Lakes',
  'Clea',
  'Dora',
  'Emil',
  'Filomena',
  'Gus',
  'Hedda',
];

/// A tournament of [count] players that nobody has started. Whoever looks at it
/// is number [me].
TournamentDto signUp({
  int count = 4,
  int? me = 0,
  bool isHost = true,
  TournamentStatus status = .signUp,
}) => _dto(count: count, me: me, isHost: isHost, status: status);

/// A tournament of [count] players in which the lower number wins each game, up
/// to the round with the index [round]. With [end], that is over, too.
TournamentDto running({
  int count = 8,
  int? me = 0,
  bool isHost = true,
  int bracketSize = 0,
  int round = 0,
  bool end = false,
  Tournament Function(Tournament tournament)? then,
}) {
  final random = Random(1);
  var tournament = TournamentRules.start(
    [for (var i = 0; i < count; i++) i],
    random: random,
    now: serverTime,
    bracketSize: bracketSize,
  );
  while (!tournament.isOver && (end || tournament.rounds.length <= round)) {
    for (final pairing in tournament.rounds.last.pairings) {
      var now = pairing;
      while (!now.isOver) {
        final winner = min(now.first, now.second!);
        final id = 'match-${tournament.rounds.length}-$winner-${now.game}';
        tournament = playing(tournament, winner, matchId: id);
        tournament = TournamentRules.finishGame(
          tournament,
          id,
          winner: winner,
          now: serverTime,
        );
        now = tournament.pairingOf(winner)!;
      }
    }
    tournament = TournamentRules.advance(
      tournament,
      random: random,
      now: serverTime,
    );
  }
  tournament = then?.call(tournament) ?? tournament;
  return _dto(
    count: count,
    me: me,
    isHost: isHost,
    status: tournament.isOver ? .finished : .running,
    tournament: tournament,
  );
}

/// [tournament] when [player] says that they are ready.
Tournament readied(Tournament tournament, int player) =>
    TournamentRules.setReady(
      tournament,
      player,
      round: tournament.rounds.length - 1,
      game: tournament.pairingOf(player)!.game,
      now: serverTime,
    );

/// [tournament] when the game of [player] has begun.
Tournament playing(
  Tournament tournament,
  int player, {
  String matchId = 'match',
}) {
  final opponent = tournament.pairingOf(player)!.opponentOf(player)!;
  final ready = readied(readied(tournament, player), opponent);
  return TournamentRules.startGame(ready, ready.pairingOf(player)!, matchId);
}

TournamentDto _dto({
  required int count,
  required int? me,
  required bool isHost,
  required TournamentStatus status,
  Tournament? tournament,
}) => TournamentDto(
  id: status == .finished ? 'old-cup' : 'cup',
  name: 'Friday Night',
  status: status,
  hostHandle: 'Anna',
  isHost: isHost,
  players: {for (var i = 0; i < count; i++) i: names[i % names.length]},
  now: serverTime,
  me: me,
  deckName: me == null ? null : 'Crimson Fleet',
  tournament: tournament,
);
