import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:postgres/postgres.dart' hide Endpoint;
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:test/test.dart';

import 'test_harness.dart';

const _deck = 'starter-red';

void main() {
  late TestPostgres postgres;
  late RunningCorsairServer server;
  late Pool<void> pool;
  late DateTime now;
  final players = <String, TestBrowser>{};

  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  setUp(() async {
    now = DateTime.utc(2026, 12, 31, 20);
    players.clear();
    final name = await postgres.createDatabase();
    server = await openCorsairServer(
      postgres,
      databaseName: name,
      clock: () => now,
    );
    pool = openDatabase(postgres.url(name));
    addTearDown(pool.close);
  });

  Future<void> pass(Duration time) async {
    now = now.add(time);
    await server.database.tournaments.tick();
  }

  Future<void> join(List<String> names) async {
    for (final name in names) {
      players[name] = (await registerTestPlayer(
        server,
        email: '$name@example.com',
        handle: name,
      )).$1;
    }
  }

  Future<TournamentsResponse> list(String name) async =>
      (await players[name]!.call(
        listTournaments,
        const EmptyPayload(),
      )).valueOrNull!;

  Future<TournamentDto> get(String name, String id) async =>
      (await players[name]!.call(
        getTournament,
        GetTournamentRequest(id: id),
      )).valueOrNull!;

  Future<ApiResult<TournamentDto>> tryAct(
    String name,
    String id,
    TournamentAct act,
  ) => players[name]!.call(
    actInTournament,
    TournamentActRequest(id: id, act: act),
  );

  Future<TournamentDto> act(String name, String id, TournamentAct act) async {
    final result = await tryAct(name, id, act);
    expect(result.errorOrNull?.message, isNull);
    return result.valueOrNull!;
  }

  Future<ApiResult<TournamentDto>> create(
    String name, {
    int? bracketSize,
    String? deckId = _deck,
    String title = 'New Year Cup',
  }) => players[name]!.call(
    createTournament,
    CreateTournamentRequest(
      name: title,
      bracketSize: bracketSize,
      deckId: deckId,
    ),
  );

  /// A tournament of [names] that has started.
  Future<String> begin(List<String> names, {int? bracketSize}) async {
    await join(names);
    final id = (await create(
      names.first,
      bracketSize: bracketSize,
    )).valueOrNull!.id;
    for (final name in names.skip(1)) {
      await act(name, id, const JoinTournament(deckId: _deck));
    }
    await act(names.first, id, const StartTournament());
    return id;
  }

  Future<TournamentDto> ready(String name, String id) async {
    final seen = await get(name, id);
    return await act(
      name,
      id,
      ReadyForGame(
        round: seen.tournament!.rounds.length - 1,
        game: seen.myPairing!.game,
      ),
    );
  }

  Future<void> giveUp(String name, String matchId) async {
    final result = await players[name]!.call(
      giveUpMatch,
      GiveUpMatchRequest(matchId: matchId),
    );
    expect(result.errorOrNull, isNull);
    await server.database.tournaments.settleAll();
  }

  /// Plays one game of each open pairing. The first of [order] who is in it
  /// wins.
  Future<void> playGames(String id, List<String> order) async {
    final seen = await get(order.first, id);
    for (final pairing in seen.tournament!.rounds.last.pairings) {
      if (pairing.isOver) {
        continue;
      }
      final names = [seen.nameOf(pairing.first), seen.nameOf(pairing.second!)]
        ..sort((a, b) => order.indexOf(a).compareTo(order.indexOf(b)));
      await ready(names.first, id);
      final matchId = (await ready(names.last, id)).myPairing!.matchId!;
      await giveUp(names.last, matchId);
    }
  }

  test('four sign up, play three rounds, and a bracket of all', () async {
    await join(['Ada', 'Ben', 'Cleo', 'Dora']);
    final created = (await create('Ada', bracketSize: 4)).valueOrNull!;
    final id = created.id;
    expect((created.isHost, created.me, created.isPlaying), (true, 1, true));
    for (final name in ['Ben', 'Cleo', 'Dora']) {
      await act(name, id, const JoinTournament(deckId: _deck));
    }
    // Another deck, but still the same player.
    final again = await act(
      'Ben',
      id,
      const JoinTournament(deckId: 'starter-blue'),
    );
    expect((again.me, again.players.length), (2, 4));
    expect(again.deckName, buildStarterDeck(.blue).name);

    final refused = await tryAct('Ben', id, const StartTournament());
    expect(refused.errorOrNull?.code, ApiErrorCode.forbidden);
    final started = await act('Ada', id, const StartTournament());
    expect(started.status, TournamentStatus.running);
    expect(started.tournament!.swissRounds, 3);
    // Asked again, as when the first answer got lost.
    final twice = await act('Ada', id, const StartTournament());
    expect(twice.tournament!.toJson(), started.tournament!.toJson());
    final late = await tryAct(
      'Dora',
      id,
      const JoinTournament(deckId: 'starter-blue'),
    );
    expect(late.errorOrNull?.code, ApiErrorCode.conflict);

    const order = ['Cleo', 'Ada', 'Dora', 'Ben'];
    for (var round = 1; round <= 3; round++) {
      expect((await get('Ada', id)).tournament!.rounds, hasLength(round));
      await playGames(id, order);
    }
    var seen = await get('Ada', id);
    expect([
      for (final number in seen.tournament!.seeds) seen.nameOf(number),
    ], order);
    expect(seen.tournament!.rounds.last.pairings.first.second, 2);

    // Two of three: one game does not end the semifinals.
    await playGames(id, order);
    seen = await get('Ada', id);
    expect(seen.tournament!.rounds, hasLength(4));
    final chooser = await _chooserOf(pool, server, id, seen, ready);
    // The loser of the last game chooses.
    expect(chooser, 'Ben');
    await giveUp('Ben', (await get('Ben', id)).myPairing!.matchId!);
    await playGames(id, order);
    await playGames(id, order);
    await playGames(id, order);

    final over = await list('Dora');
    expect(over.mine, isNull);
    expect(over.tournaments.single.status, TournamentStatus.finished);
    expect(over.tournaments.single.winnerHandle, 'Cleo');
    final end = (await get('Dora', id)).tournament!;
    expect([
      for (final number in TournamentRules.ranking(end)) seen.nameOf(number),
    ], order);
  });

  test('a match of a tournament is without coach and rematch', () async {
    final id = await begin(['Ada', 'Ben']);
    await ready('Ada', id);
    final matchId = (await ready('Ben', id)).myPairing!.matchId!;
    final socket = await players['Ada']!.connectMatch(matchId);
    final messages = <Map<String, Object?>>[];
    final done = socket.listen((data) {
      messages.add(jsonDecode(data as String) as Map<String, Object?>);
    }).asFuture<void>();
    await pumpUntil(() => messages.any((m) => m['type'] == 'snapshot'));
    final snapshot = MatchServerMessage.fromJson(
      messages.firstWhere((m) => m['type'] == 'snapshot'),
    ) as MatchSnapshotMessage;
    expect(snapshot.allowsCoach, isFalse);
    expect(
      snapshot.gameClock!.remainingMs,
      TournamentRules.gameTime.inMilliseconds,
    );
    await giveUp('Ben', matchId);
    await pumpUntil(
      () => messages.any((m) => (m['state'] as Map?)?['phase'] == 'gameOver'),
    );
    expect(messages.any((m) => m['type'] == 'rematch'), isFalse);
    await socket.close();
    await done;
    expect((await list('Ada')).tournaments.single.winnerHandle, 'Ada');
  });

  test('a game that takes too long ends after its last turns', () async {
    final id = await begin(['Ada', 'Ben']);
    await ready('Ada', id);
    final matchId = (await ready('Ben', id)).myPairing!.matchId!;
    await pass(TournamentRules.gameTime - const Duration(seconds: 1));
    final matches = server.database.matches;
    expect((await matches.loadMatch(matchId))!.meta.lastTurn, isNull);
    await pass(const Duration(seconds: 1));
    expect(
      (await matches.loadMatch(matchId))!.meta.lastTurn,
      TournamentRules.lastTurns,
    );
    await pass(TournamentRules.lastTurnsTime);
    final row = await server.database.matchRepository.findById(matchId);
    expect((row!.isFinished, row.endReason), (true, EndReason.roundTime));
    expect((await list('Ada')).tournaments.single.winnerHandle, isNotNull);
    // Both can still see how it went.
    final replay = await players['Ada']!.call(
      getReplay,
      GetReplayRequest(matchId: matchId),
    );
    expect(replay.valueOrNull?.summary.endReason, EndReason.roundTime);
  });

  test('whoever does not come loses, and whoever waits goes on', () async {
    final id = await begin(['Ada', 'Ben'], bracketSize: 2);
    await ready('Ada', id);
    await pass(const Duration(minutes: 4, seconds: 59));
    expect((await get('Ada', id)).tournament!.rounds, hasLength(1));
    await pass(const Duration(seconds: 1));
    expect((await get('Ada', id)).tournament!.rounds, hasLength(2));
    // Ben has missed one, and is out after the second.
    await ready('Ada', id);
    await pass(const Duration(minutes: 5));
    final end = await get('Ada', id);
    expect(end.tournament!.player(2).isOut, isTrue);
    expect((await list('Ben')).mine, isNull);
    await pass(const Duration(minutes: 5));
    expect((await list('Ada')).tournaments.single.winnerHandle, 'Ada');
  });

  test('after a restart, everybody has the whole time again', () async {
    final id = await begin(['Ada', 'Ben']);
    await ready('Ada', id);
    now = now.add(const Duration(hours: 1));
    await server.database.tournaments.open(interval: const Duration(days: 1));
    await pass(const Duration(minutes: 4));
    expect((await get('Ada', id)).myPairing!.ready, {1});
    expect((await ready('Ben', id)).myPairing!.matchId, isNotNull);
  });

  test('whoever leaves in a game loses it, and the others go on', () async {
    final id = await begin(['Ada', 'Ben', 'Cleo']);
    final seen = await get('Ada', id);
    final pairing = seen.tournament!.rounds.last.pairings.first;
    final [one, other] = [
      seen.nameOf(pairing.first),
      seen.nameOf(pairing.second!),
    ];
    await ready(one, id);
    final matchId = (await ready(other, id)).myPairing!.matchId!;
    final left = await act(one, id, const LeaveTournament());
    expect(left.isPlaying, isFalse);
    final row = await server.database.matchRepository.findById(matchId);
    expect(row!.isFinished, isTrue);
    // They can sign up elsewhere, and the round went on without them.
    expect((await list(one)).mine, isNull);
    final next = (await get(other, id)).tournament!;
    expect(next.rounds, hasLength(2));
    expect(next.rounds.last.pairings, hasLength(1));
  });

  test('a game goes on without a player who is out, whatever failed', () async {
    final id = await begin(['Ada', 'Ben', 'Cleo', 'Dora']);
    await ready('Ada', id);
    final seen = await get('Ada', id);
    final other = seen.nameOf(seen.myPairing!.opponentOf(seen.me!)!);
    final matchId = (await ready(other, id)).myPairing!.matchId!;
    // As if the server had stopped before it could end the match.
    await pool.execute(
      Sql.named('''
UPDATE tournaments SET tournament_jsonb = jsonb_set(
  tournament_jsonb, ARRAY['players', @at, 'isOut'], 'true'
)'''),
      parameters: {'at': '${seen.me! - 1}'},
    );
    await server.database.tournaments.settleAll();
    final row = await server.database.matchRepository.findById(matchId);
    expect(row!.isFinished, isTrue);
    await server.database.tournaments.settleAll();
    final after = (await get(other, id)).tournament!;
    final pairing = after.rounds.first.pairings.firstWhere(
      (pairing) => pairing.has(seen.me!),
    );
    expect(pairing.winner, isNot(seen.me));
  });

  test('while it goes on, nobody can look up the deck of others', () async {
    final id = await begin(['Ada', 'Ben', 'Cleo', 'Dora']);
    const order = ['Ada', 'Ben', 'Cleo', 'Dora'];
    await playGames(id, order);
    final rows = await pool.execute('SELECT id::text FROM matches');
    for (final row in rows) {
      for (final name in order) {
        final replay = await players[name]!.call(
          getReplay,
          GetReplayRequest(matchId: row[0]! as String),
        );
        expect(replay.errorOrNull?.code, ApiErrorCode.forbidden);
      }
    }
    await playGames(id, order);
    await playGames(id, order);
    final replay = await players['Dora']!.call(
      getReplay,
      GetReplayRequest(matchId: rows.first[0]! as String),
    );
    expect(replay.isOk, isTrue);
    // Wins and losses count, ratings do not change.
    final ratings = await pool.execute(
      'SELECT sum(wins)::integer, sum(losses)::integer, '
      'count(DISTINCT (mmr_casual, mmr_ranked))::integer '
      'FROM player_profiles',
    );
    expect(ratings.single.toList(), [6, 6, 1]);
  });

  test('new cards after a restart make nobody late', () async {
    final id = await begin(['Ada', 'Ben', 'Cleo', 'Dora']);
    final first = await get('Ada', id);
    await ready('Ada', id);
    await ready(first.nameOf(first.myPairing!.opponentOf(first.me!)!), id);
    now = now.add(const Duration(hours: 1));
    final tournaments = server.database.tournaments;
    await tournaments.close();
    // The server ends a match before it opens the tournaments again.
    await pool.execute(
      "UPDATE matches SET status = 'finished', ended_at = now()",
    );
    await tournaments.settleAll();
    await tournaments.open(interval: const Duration(days: 1));
    await tournaments.tick();
    final after = (await get('Ada', id)).tournament!;
    expect(after.rounds, hasLength(1));
    expect(after.players.any((player) => player.missed > 0), isFalse);
    // The game without a winner is played again.
    expect((await get('Ada', id)).myPairing!.game, 2);
  });

  test('a removed player is not there at the start', () async {
    await join(['Ada', 'Ben', 'Cleo']);
    final id = (await create('Ada')).valueOrNull!.id;
    await act('Ben', id, const JoinTournament(deckId: _deck));
    await pool.execute(
      "UPDATE accounts SET disabled_at = now() WHERE email = 'ben@example.com'",
    );
    final alone = await tryAct('Ada', id, const StartTournament());
    expect(alone.errorOrNull?.code, ApiErrorCode.conflict);
    // Nobody gets the number of Ben, whom the host may take out only now.
    expect((await act('Cleo', id, const JoinTournament(deckId: _deck))).me, 3);
    await act('Ada', id, const RemoveTournamentPlayer(2));
    final started = await act('Ada', id, const StartTournament());
    expect(started.players.keys, [1, 3]);
    expect(started.tournament!.players, hasLength(2));

    // And one who is removed later loses.
    await pool.execute(
      "UPDATE accounts SET disabled_at = now() WHERE email = 'cleo@example.com'",
    );
    await server.database.tournaments.tick();
    expect((await list('Ada')).tournaments.single.winnerHandle, 'Ada');
  });

  test('nobody is in two at once', () async {
    await join(['Ada', 'Ben']);
    final first = (await create('Ada')).valueOrNull!;
    expect((await create('Ada')).errorOrNull?.code, ApiErrorCode.conflict);
    final second = (await create('Ben', deckId: null)).valueOrNull!;
    expect((second.isHost, second.me), (true, null));
    final refused = await tryAct(
      'Ada',
      second.id,
      const JoinTournament(deckId: _deck),
    );
    expect(refused.errorOrNull?.message, contains('New Year Cup'));
    await act('Ada', first.id, const LeaveTournament());
    await act('Ada', second.id, const JoinTournament(deckId: _deck));
    expect((await list('Ada')).mine!.id, second.id);

    final alone = await tryAct('Ben', second.id, const StartTournament());
    expect(alone.errorOrNull?.code, ApiErrorCode.conflict);
    await act('Ben', second.id, const RemoveTournamentPlayer(1));
    expect((await list('Ada')).mine, isNull);
    await act('Ben', second.id, const CancelTournament());
    expect(
      [for (final entry in (await list('Ben')).tournaments) entry.id],
      [first.id],
    );
    await pass(const Duration(days: 8));
    expect((await list('Ben')).tournaments, isEmpty);
  });

  test('another match keeps nobody waiting for a game', () async {
    final id = await begin(['Ada', 'Ben']);
    await ready('Ada', id);
    // Ada begins something else after all.
    final room = (await players['Ada']!.call(
      createRoom,
      const CreateRoomRequest(
        title: 'Room',
        visibility: .publicRoom,
        deckId: _deck,
      ),
    )).valueOrNull!;
    await join(['Cleo']);
    final joined = await players['Cleo']!.call(
      joinRoom,
      JoinRoomRequest(code: room.code, deckId: _deck),
    );
    final other = joined.valueOrNull!.matchId!;
    final seen = await ready('Ben', id);
    expect(seen.myPairing!.matchId, isNull);
    expect(seen.myPairing!.ready, {2});
    final refused = await tryAct(
      'Ada',
      id,
      const ReadyForGame(round: 0, game: 1),
    );
    expect(refused.errorOrNull?.code, ApiErrorCode.conflict);
    await giveUp('Cleo', other);
    expect((await ready('Ada', id)).myPairing!.matchId, isNotNull);
  });

  test('two who get ready at once get one match', () async {
    final id = await begin(['Ada', 'Ben']);
    await Future.wait([ready('Ada', id), ready('Ben', id)]);
    final rows = await pool.execute('SELECT count(*)::int FROM matches');
    expect(rows.single.single, 1);
  });

  test('bad input is refused', () async {
    await join(['Ada']);
    final nameless = await create('Ada', title: '  ');
    expect(nameless.errorOrNull?.code, ApiErrorCode.validationFailed);
    final unknown = await create('Ada', deckId: 'nothing');
    expect(unknown.isOk, isFalse);
    for (final id in ['x', '00000000-0000-4000-8000-000000000000']) {
      final missing = await tryAct('Ada', id, const LeaveTournament());
      expect(missing.errorOrNull?.code, ApiErrorCode.notFound);
    }
    expect(
      () => CreateTournamentRequest.fromJson(const {
        'name': 'Cup',
        'bracketSize': 3,
      }),
      throwsArgumentError,
    );
  });
}

/// Lets the players of the first pairing begin their next game, and returns who
/// of them says who goes first.
Future<String> _chooserOf(
  Pool<void> pool,
  RunningCorsairServer server,
  String id,
  TournamentDto seen,
  Future<TournamentDto> Function(String name, String id) ready,
) async {
  final pairing = seen.tournament!.rounds.last.pairings.first;
  final [one, other] = [
    seen.nameOf(pairing.first),
    seen.nameOf(pairing.second!),
  ];
  await ready(one, id);
  final matchId = (await ready(other, id)).myPairing!.matchId!;
  final match = (await server.database.matches.loadMatch(matchId))!;
  return match.state.waitsFor == .p1 ? match.p1Handle : match.p2Handle;
}

/// Waits until [isDone], for at most five seconds.
Future<void> pumpUntil(bool Function() isDone) async {
  for (var i = 0; i < 250 && !isDone(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
  expect(isDone(), isTrue);
}
