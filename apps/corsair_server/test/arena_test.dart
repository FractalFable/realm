import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_server/corsair_server.dart';
import 'package:postgres/postgres.dart' hide Endpoint;
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:test/test.dart';

import 'test_harness.dart';

void main() {
  late TestPostgres postgres;
  late RunningCorsairServer server;
  late Pool<void> pool;
  late DateTime now;
  final engine = ArenaEngine(buildDefaultCorsairCatalog());

  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  setUp(() async {
    now = DateTime.utc(2026, 12, 29, 12);
    final name = await postgres.createDatabase();
    server = await openCorsairServer(
      postgres,
      databaseName: name,
      clock: () => now,
    );
    pool = openDatabase(postgres.url(name));
    addTearDown(pool.close);
  });

  void pass(Duration time) => now = now.add(time);

  Future<TestBrowser> join(String name) async => (await registerTestPlayer(
    server,
    email: '$name@example.com',
    handle: name,
  )).$1;

  Future<OnlineArenaDto> ask(
    TestBrowser player,
    Endpoint<EmptyPayload, OnlineArenaDto> endpoint,
  ) async {
    final result = await player.call(endpoint, const EmptyPayload());
    expect(result.errorOrNull, isNull);
    return result.valueOrNull!;
  }

  Future<ApiResult<OnlineArenaDto>> send(
    TestBrowser player,
    OnlineArenaRunDto seen,
    ArenaStep step,
  ) => player.call(
    takeArenaStep,
    ArenaStepRequest(runId: seen.id, seen: seen.run.steps, step: step),
  );

  Future<OnlineArenaRunDto> take(
    TestBrowser player,
    OnlineArenaRunDto seen,
    ArenaStep step,
  ) async => (await send(player, seen, step)).valueOrNull!.run!;

  /// Drafts a whole deck, as the app does.
  Future<OnlineArenaRunDto> draft(TestBrowser player) async {
    var run = (await ask(player, startOnlineArena)).run!;
    run = await take(player, run, ChooseArenaLeader(run.leaderIds.first));
    while (run.run.deckSize < engine.deckSize) {
      run = await take(player, run, PickArenaCard(run.cardIds.first));
    }
    return run;
  }

  /// A new player with a deck and such a result so far.
  Future<TestBrowser> enter(String name, {int wins = 0, int losses = 0}) async {
    final player = await join(name);
    await draft(player);
    await pool.execute(
      Sql.named('''
UPDATE arena_runs
SET run_jsonb = run_jsonb || jsonb_build_object(
  'wins', @wins:integer, 'losses', @losses:integer)
WHERE account_id = (SELECT id FROM accounts WHERE email = @email)'''),
      parameters: {
        'wins': wins,
        'losses': losses,
        'email': '${name.toLowerCase()}@example.com',
      },
    );
    return player;
  }

  test('a run is drafted on the server, which keeps its seed', () async {
    final ada = await join('Ada');
    expect((await ask(ada, getOnlineArena)).run, isNull);

    final begun = (await ask(ada, startOnlineArena)).run!;
    expect(begun.leaderIds, hasLength(arenaOffers));
    // Asked again, as when the first answer got lost.
    final again = (await ask(ada, startOnlineArena)).run!;
    expect(again.id, begun.id);
    expect(again.leaderIds, begun.leaderIds);

    // Only what is on offer can be taken, and only once.
    final other = engine.leaders.firstWhere(
      (leader) => !begun.leaderIds.contains(leader.id),
    );
    final refused = await take(ada, begun, ChooseArenaLeader(other.id));
    expect(refused.run.leaderId, isNull);
    final led = await take(
      ada,
      begun,
      ChooseArenaLeader(begun.leaderIds.first),
    );
    expect(led.cardIds, hasLength(arenaOffers));
    final picked = await take(ada, led, PickArenaCard(led.cardIds.first));
    final twice = await take(ada, led, PickArenaCard(led.cardIds.last));
    expect(picked.run.deckSize, copiesPerPick);
    expect(twice.run.deck, picked.run.deck);
    expect(twice.cardIds, picked.cardIds);

    final (_, json) = await ada.getJson('/api/v1/arena');
    expect((json['run']! as Map)['run'], isNot(contains('seed')));

    // Without a whole deck, nobody looks for an opponent.
    expect((await ask(ada, findArenaOpponent)).waitedMs, isNull);
  });

  test('two with as many wins meet, and the match counts once', () async {
    final ada = await enter('Ada', wins: 2);
    final ben = await enter('Ben', wins: 2, losses: 1);

    expect((await ask(ada, findArenaOpponent)).waitedMs, 0);
    pass(const Duration(seconds: 4));
    expect((await ask(ada, findArenaOpponent)).waitedMs, 4000);
    final matchId = (await ask(ben, findArenaOpponent)).matchId!;
    // Whose answer got lost gets the same match, and so does who waited.
    expect((await ask(ben, findArenaOpponent)).matchId, matchId);
    final found = await ask(ada, findArenaOpponent);
    expect((found.matchId, found.waitedMs), (matchId, null));
    final active = await ada.call(getMyActiveMatch, const EmptyPayload());
    expect(active.valueOrNull!.match!.mode, 'arena');

    // Nobody gets out of a match by ending the run.
    final kept = await send(ada, found.run!, const RetireFromArena());
    expect(kept.errorOrNull?.code, ApiErrorCode.conflict);

    final row = (await server.database.matchRepository.findById(matchId))!;
    expect(row.p1Deck.leaderId, found.run!.run.leaderId);
    // Ben joined second.
    await server.database.matches.forfeitDisconnected(matchId, .p2);
    for (var i = 0; i < 2; i++) {
      final won = await ask(ada, getOnlineArena);
      expect(won.matchId, isNull);
      expect((won.run!.run.wins, won.run!.run.losses), (3, 0));
      expect((won.run!.run.wonLast, won.run!.run.trades), (true, 1));
      final lost = (await ask(ben, getOnlineArena)).run!;
      expect((lost.run.wins, lost.run.losses), (2, 2));
      expect((lost.run.trades, lost.cardIds.length), (3, arenaOffers));
    }
    final profile = (await ada.call(
      getMyProfile,
      const EmptyPayload(),
    )).valueOrNull!;
    expect((profile.wins, profile.losses), (0, 0));
    // It is no result of a deck of the player.
    final results = await ada.call(listMatchResults, const EmptyPayload());
    expect(results.valueOrNull!.results, isEmpty);
  });

  test('a match at the table counts, and has no rematch', () async {
    final ada = await enter('Ada');
    final ben = await enter('Ben');
    await ask(ada, findArenaOpponent);
    final matchId = (await ask(ben, findArenaOpponent)).matchId!;
    final heard = <MatchServerMessage>[];
    final sockets = [
      for (final player in [ada, ben]) await player.connectMatch(matchId),
    ];
    for (final socket in sockets) {
      addTearDown(socket.close);
      socket.cast<String>().listen(
        (text) => heard.add(
          MatchServerMessage.fromJson(jsonDecode(text) as Map<String, Object?>),
        ),
      );
    }
    void say(MatchClientMessage message, {required int from}) =>
        sockets[from].add(jsonEncode(message.toJson()));
    Future<void> until(bool Function() isSo) async {
      for (var tries = 0; !isSo() && tries < 100; tries++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(isSo(), isTrue);
    }

    say(
      const SubmitMatchActionMessage(
        expectedSequence: 0,
        action: ConcedeAction(),
      ),
      from: 0,
    );
    await until(
      () =>
          heard
              .whereType<MatchSnapshotMessage>()
              .where((message) => message.state.isGameOver)
              .length ==
          2,
    );
    // By the time that the players see the end, it counts.
    expect((await ask(ada, getOnlineArena)).run!.run.losses, 1);
    expect((await ask(ben, getOnlineArena)).run!.run.wins, 1);
    for (final from in [0, 1]) {
      say(const AskForRematchMessage(), from: from);
      say(const PingMatchMessage(), from: from);
    }
    await until(() => heard.whereType<MatchPongMessage>().length == 2);
    expect(heard.whereType<MatchRematchMessage>(), isEmpty);
    final active = await ada.call(getMyActiveMatch, const EmptyPayload());
    expect(active.valueOrNull!.match, isNull);
  });

  test('wins may differ more the longer somebody waits', () async {
    final ada = await enter('Ada');
    final ben = await enter('Ben', wins: 2, losses: 1);
    final cleo = await enter('Cleo', wins: 1, losses: 1);

    expect((await ask(ada, findArenaOpponent)).matchId, isNull);
    pass(const Duration(seconds: 1));
    expect((await ask(ben, findArenaOpponent)).matchId, isNull);
    expect((await ask(cleo, findArenaOpponent)).matchId, isNull);
    await ask(cleo, stopFindingArenaOpponent);
    pass(const Duration(seconds: 30));
    for (final player in [ada, ben]) {
      expect((await ask(player, findArenaOpponent)).matchId, isNull);
    }
    // Both are one win away by now. Ben has lost as often, and that counts more
    // than that Ada has waited longer.
    final matchId = (await ask(cleo, findArenaOpponent)).matchId;
    expect(matchId, isNotNull);
    expect((await ask(ben, getOnlineArena)).matchId, matchId);
    expect((await ask(ada, getOnlineArena)).matchId, isNull);

    // In the end, anybody will do.
    final dan = await enter('Dan', wins: 6);
    for (var waited = 31; waited < 180; waited += 60) {
      expect((await ask(dan, findArenaOpponent)).matchId, isNull);
      await ask(dan, stopFindingArenaOpponent);
      pass(const Duration(seconds: 60));
      await ask(ada, findArenaOpponent);
    }
    expect((await ask(dan, findArenaOpponent)).matchId, isNotNull);
  });

  test('nobody meets somebody who has stopped or closed the app', () async {
    final ada = await enter('Ada');
    final ben = await enter('Ben');
    await ask(ada, findArenaOpponent);
    expect((await ask(ada, stopFindingArenaOpponent)).waitedMs, isNull);
    expect((await ask(ben, findArenaOpponent)).matchId, isNull);

    pass(const Duration(seconds: 90));
    // A page that loads again soon enough goes on.
    expect((await ask(ben, getOnlineArena)).waitedMs, 90000);
    pass(const Duration(seconds: 30));
    expect((await ask(ben, getOnlineArena)).waitedMs, isNull);
    expect((await ask(ada, findArenaOpponent)).matchId, isNull);
    // Who comes back begins to wait anew.
    expect((await ask(ben, findArenaOpponent)).matchId, isNotNull);
  });

  test('stopping wins over a search that is still on its way', () async {
    final ada = await enter('Ada');
    Future<int> waitingForLock() async =>
        (await pool.execute(
              "SELECT count(*)::int FROM pg_locks WHERE locktype = 'advisory' "
              'AND NOT granted',
            )).single[0]!
            as int;
    late final Future<OnlineArenaDto> search;
    late final Future<OnlineArenaDto> stop;
    await pool.runTx((tx) async {
      await MatchRepository.lockStarts(tx);
      search = ask(ada, findArenaOpponent);
      for (var i = 0; i < 100 && await waitingForLock() < 1; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      stop = ask(ada, stopFindingArenaOpponent);
      for (var i = 0; i < 25 && await waitingForLock() < 2; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    });
    expect((await search).waitedMs, isNotNull);
    expect((await stop).waitedMs, isNull);
    expect((await ask(ada, getOnlineArena)).waitedMs, isNull);
  });

  test('each step and each result gives the run a new seed', () async {
    Future<int> seedOf(String name) async =>
        (await pool.execute(
              Sql.named("""
SELECT (run_jsonb->>'seed')::int FROM arena_runs
WHERE account_id = (SELECT id FROM accounts WHERE email = @email)"""),
              parameters: {'email': '${name.toLowerCase()}@example.com'},
            )).single[0]!
            as int;

    final cleo = await join('Cleo');
    var run = (await ask(cleo, startOnlineArena)).run!;
    final seeds = {await seedOf('Cleo')};
    run = await take(cleo, run, ChooseArenaLeader(run.leaderIds.first));
    seeds.add(await seedOf('Cleo'));
    final next = await take(cleo, run, PickArenaCard(run.cardIds.first));
    seeds.add(await seedOf('Cleo'));
    // Looking again, or a step from before, is no way to another offer.
    await take(cleo, run, PickArenaCard(run.cardIds.first));
    expect((await ask(cleo, getOnlineArena)).run!.cardIds, next.cardIds);
    seeds.add(await seedOf('Cleo'));
    expect(seeds, hasLength(3));

    final ada = await enter('Ada');
    final ben = await enter('Ben');
    await ask(ada, findArenaOpponent);
    final matchId = (await ask(ben, findArenaOpponent)).matchId!;
    final before = await seedOf('Ada');
    await server.database.matches.forfeitDisconnected(matchId, .p2);
    await ask(ada, getOnlineArena);
    expect(await seedOf('Ada'), isNot(before));
  });

  test('a removed player is not matched', () async {
    final ada = await enter('Ada');
    final ben = await enter('Ben');
    await ask(ada, findArenaOpponent);
    await server.database.access.remove('Ada');
    expect((await ask(ben, findArenaOpponent)).matchId, isNull);
  });

  test('a match found elsewhere ends the search, and the other way', () async {
    final ada = await enter('Ada');
    final ben = await enter('Ben');
    Future<MatchmakingStatusDto> queue(TestBrowser player) async =>
        (await player.call(
          enqueueMatchmaking,
          const EnqueueMatchmakingRequest(mode: .casual, deckId: 'starter-red'),
        )).valueOrNull!;

    await ask(ada, findArenaOpponent);
    await queue(ada);
    final casual = (await queue(ben)).matchedMatchId!;
    expect((await ask(ada, getOnlineArena)).waitedMs, isNull);
    final busy = await ada.call(findArenaOpponent, const EmptyPayload());
    expect(busy.errorOrNull?.code, ApiErrorCode.conflict);
    await server.database.matches.forfeitDisconnected(casual, .p1);
    expect((await ask(ada, getOnlineArena)).run!.run.losses, 0);

    final cleo = await join('Cleo');
    await queue(ada);
    await ask(ada, findArenaOpponent);
    expect((await ask(ben, findArenaOpponent)).matchId, isNotNull);
    expect((await queue(cleo)).matchedMatchId, isNull);
  });

  test('both who search at the same moment get one match', () async {
    final players = [
      for (final name in ['Ada', 'Ben', 'Cleo', 'Dan']) await enter(name),
    ];
    await Future.wait([
      for (final player in players) ask(player, findArenaOpponent),
    ]);
    final matches = [
      for (final player in players) (await ask(player, getOnlineArena)).matchId,
    ];
    expect(matches, everyElement(isNotNull));
    expect(matches.toSet(), hasLength(2));
  });

  test('a match without a winner counts for nobody', () async {
    final ada = await enter('Ada');
    final ben = await enter('Ben');
    await ask(ada, findArenaOpponent);
    final matchId = (await ask(ben, findArenaOpponent)).matchId!;
    await server.database.matchRepository.abandonMatch(matchId, endedAt: now);
    final after = await ask(ada, getOnlineArena);
    expect(
      (after.matchId, after.run!.run.wins + after.run!.run.losses),
      (null, 0),
    );
    expect((await ask(ada, findArenaOpponent)).waitedMs, 0);
  });

  test('the best result stays when the next run begins', () async {
    final ada = await enter('Ada', wins: 6);
    final ben = await enter('Ben', wins: 6);
    await ask(ada, findArenaOpponent);
    final matchId = (await ask(ben, findArenaOpponent)).matchId!;
    await server.database.matches.forfeitDisconnected(matchId, .p2);
    final won = await ask(ada, getOnlineArena);
    expect((won.run!.run.isOver, won.best), (true, maxArenaWins));
    final next = await ask(ada, startOnlineArena);
    expect(next.run!.id, isNot(won.run!.id));
    expect((next.run!.run.wins, next.best), (0, maxArenaWins));
    // A step in the run before this one changes nothing.
    await send(ada, won.run!, const RetireFromArena());
    expect((await ask(ada, getOnlineArena)).run!.run.isOver, isFalse);

    final lost = await ask(ben, getOnlineArena);
    expect(lost.best, isNull);
    final ended = await send(ben, lost.run!, const RetireFromArena());
    expect(
      (ended.valueOrNull!.run!.run.isOver, ended.valueOrNull!.best),
      (true, 6),
    );
  });

  test('a run whose Leader is gone makes room for a new one', () async {
    final ada = await enter('Ada', wins: 3);
    await pool.execute(
      "UPDATE arena_runs SET run_jsonb = run_jsonb || '{\"leaderId\": \"X\"}'",
    );
    final lost = await ask(ada, getOnlineArena);
    expect((lost.isLost, lost.run), (true, null));
    expect((await ask(ada, findArenaOpponent)).waitedMs, isNull);
    final next = await ask(ada, startOnlineArena);
    expect((next.isLost, next.run!.leaderIds.length), (false, arenaOffers));
    // What it had won still counts.
    expect(next.best, 3);
  });
}
