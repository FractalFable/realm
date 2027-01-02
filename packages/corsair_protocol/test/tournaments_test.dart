import 'dart:convert';
import 'dart:math';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:test/test.dart';

Map<String, Object?> _sent(Map<String, Object?> json) =>
    jsonDecode(jsonEncode(json)) as Map<String, Object?>;

void main() {
  final now = DateTime.utc(2026, 12, 31, 20);

  TournamentDto running({int me = 1}) => TournamentDto(
    id: 't1',
    name: 'New Year Cup',
    status: .running,
    hostHandle: 'Ada',
    isHost: true,
    players: const {1: 'Ada', 3: 'Ben'},
    now: now,
    bracketSize: 2,
    me: me,
    deckName: 'Red',
    formatId: 'standard',
    tournament: TournamentRules.start([1, 3], random: Random(1), now: now),
  );

  test('a tournament survives the wire', () {
    final response = TournamentsResponse(
      tournaments: const [
        TournamentSummaryDto(
          id: 't0',
          name: 'Old Cup',
          status: .finished,
          hostHandle: 'Ben',
          playerCount: 4,
          isMine: false,
          winnerHandle: 'Cleo',
          formatId: 'extra',
        ),
      ],
      mine: running(),
    );
    final back = TournamentsResponse.fromJson(_sent(response.toJson()));
    expect(back.toJson(), response.toJson());
    expect(back.tournaments.single.formatId, 'extra');
    expect(back.mine!.formatId, 'standard');
    expect(back.mine!.nameOf(3), 'Ben');
    expect(back.mine!.nameOf(2), 'Player 2');
    expect(back.mine!.myPairing!.since, now);
  });

  test('it knows whether the player still plays', () {
    final before = running();
    expect(before.isPlaying, isTrue);
    expect(before.myPairing!.has(1), isTrue);
    final json = before.toJson();
    json['tournament'] = TournamentRules.drop(before.tournament!, 1).toJson();
    final after = TournamentDto.fromJson(_sent(json));
    expect((after.isPlaying, after.myPairing), (false, null));
  });

  test('every act survives the wire', () {
    for (final act in const [
      JoinTournament(deckId: 'd'),
      LeaveTournament(),
      StartTournament(),
      CancelTournament(),
      RemoveTournamentPlayer(3),
      ReadyForGame(round: 2, game: 3, isReady: false),
    ]) {
      final request = TournamentActRequest(id: 't1', act: act);
      final back = TournamentActRequest.fromJson(_sent(request.toJson()));
      expect(back.act.runtimeType, act.runtimeType);
      expect(back.toJson(), request.toJson());
    }
    expect(
      () => TournamentAct.fromJson(const {'kind': 'win'}),
      throwsArgumentError,
    );
  });

  test('a name has one line of up to 60 characters', () {
    expect(checkTournamentName(' Cup '), isNull);
    expect(checkTournamentName('x' * 60), isNull);
    for (final name in ['', '  ', 'x' * 61, 'a\nb']) {
      expect(checkTournamentName(name), isNotNull);
    }
  });

  test('only brackets that exist can be asked for', () {
    const request = CreateTournamentRequest(
      name: 'Cup',
      bracketSize: 8,
      formatId: 'extra',
    );
    final back = CreateTournamentRequest.fromJson(_sent(request.toJson()));
    expect((back.name, back.bracketSize, back.deckId), ('Cup', 8, null));
    expect(back.formatId, 'extra');
    expect(
      () => CreateTournamentRequest.fromJson(const {
        'name': 'Cup',
        'bracketSize': 5,
      }),
      throwsArgumentError,
    );
  });

  test('the clock of a game is there only if it has one', () {
    const clock = GameClockDto(remainingMs: 1000, lastTurn: 9);
    expect(GameClockDto.fromJson(_sent(clock.toJson())).toJson(), {
      'remainingMs': 1000,
      'lastTurn': 9,
    });
  });
}
